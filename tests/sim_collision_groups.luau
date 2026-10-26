-- 衝突グループの上限（Roblox は 1 つの場所で 32 個まで。Default を含む）：
-- 1 試合のギルド数に上限はない（設計書 11.1b）ので、ギルドが多くても上限を超えて登録しないこと
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
local roblox = require("@lune/roblox")
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local registered = { Default = true }
local count = 1
local overflow = false
rt.services.PhysicsService.RegisterCollisionGroup = function(_, name)
	if registered[name] then
		return
	end
	if count >= 32 then
		overflow = true
		error("collision group limit reached")
	end
	registered[name] = true
	count += 1
end
local collides = {}
rt.services.PhysicsService.CollisionGroupSetCollidable = function(_, a, b, value)
	collides[a .. ":" .. b] = value
	collides[b .. ":" .. a] = value
end
local Loadout = rt.requireInstance(shared:FindFirstChild("Loadout"))
local kit = Loadout.starterKit("warrior")
-- 廃止技は公開カタログに含めず、保持した設置物エンジンだけを独立検査する。
local retained = rt.requireInstance(shared.Data.Weapons)
assert(retained.byId.tool_barricade == nil, "Retired barricades are absent from public catalog")
for _, weapon in retained.legacyList do
	if weapon.id == "tool_barricade" or weapon.id == "tool_hammer" or weapon.id == "banner_rally" then
		retained.byId[weapon.id] = weapon -- このRuntimeだけの検査用注入。
		rt.requireInstance(shared.Config).ContentRelease.items[weapon.id] = "public" -- 隔離した旧エンジン検査でだけ許可。
	end
end
local combat = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("CombatService"))
local indexOf = {}
combat.start({
	canFight = function()
		return true
	end,
	symbolAttackable = function()
		return false
	end,
	symbolPosition = function()
		return nil
	end,
	onSymbolHit = function() end,
	onDeath = function() end,
	guildIndex = function(gid)
		return indexOf[gid]
	end,
})
local GUILDS = 50
local members = {}
for i = 1, GUILDS do
	local gid = "G" .. i
	indexOf[gid] = i
	local p = rt:addPlayer("P" .. i)
	p:LoadCharacterAsync()
	combat.register(p.Character, { player = p, name = "P" .. i, guildId = gid, actives = kit.actives, passives = kit.passives, noProtection = true })
	local e = combat.entityOf(p)
	members[i] = e
	local group = e.root.CollisionGroup
	assert(registered[group], `P{i} uses an unregistered collision group ({group})`)
end
assert(not overflow, "registered more collision groups than Roblox allows")
assert(count <= 30, "leave room for a couple of future collision groups")
assert(collides["Guild1:Barricade1"] == false, "通常枠の味方は柵を通る")
assert(collides["Guild14:Barricade14"] == true, "共用枠では敵の柵と衝突する")
local owner = members[25]
owner.root.CFrame = roblox.CFrame.new(100, 3, 0)
owner.actives = { "tool_barricade" }
assert(combat.useSkill(owner, 1, roblox.Vector3.new(0, 0, -1), roblox.Vector3.new(100, 0, -4)), "共用枠の柵設置")
rt:run(1)
local barrier = rt.workspace:FindFirstChild("Placeables"):FindFirstChild("Barricade")
assert(barrier and barrier.CollisionGroup == "Barricade14", "共用枠の実バリケード")
local passes = 0
for _, c in barrier:GetChildren() do
	if c:IsA("NoCollisionConstraint") then
		passes += 1
		assert(c.Part0 == barrier and c.Part1:IsDescendantOf(owner.model), "別ギルドの敵を通さない")
	end
end
assert(passes > 0, "共用枠でも本当の味方だけ個別に通す")
local respawn = rt:addPlayer("LateAlly")
respawn:LoadCharacterAsync()
combat.register(
	respawn.Character,
	{ player = respawn, name = "LateAlly", guildId = "G25", actives = kit.actives, passives = kit.passives, noProtection = true }
)
local hasLateAlly = false
for _, c in barrier:GetChildren() do
	if c:IsA("NoCollisionConstraint") and c.Part1:IsDescendantOf(respawn.Character) then
		hasLateAlly = true
	end
end
assert(hasLateAlly, "既存の柵へ途中参加/復活した味方も通る")
combat.register(
	respawn.Character,
	{ player = respawn, name = "ChangedTeam", guildId = "G15", actives = kit.actives, passives = kit.passives, noProtection = true }
)
for _, c in barrier:GetChildren() do
	if c:IsA("NoCollisionConstraint") then
		assert(not c.Part1:IsDescendantOf(respawn.Character), "再登録で別ギルドになった人の旧通行許可を撤去")
	end
end
print(`ギルド {GUILDS} 個で、衝突グループ {count} 個（上限 32）`)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 衝突グループの上限のテスト OK")
