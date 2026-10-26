--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local scripts = rt.game:GetService("ServerScriptService")
local shared = rt.game:GetService("ReplicatedStorage").Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(scripts.Common.CombatService)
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
		return if gid == "red" then 1 else 2
	end,
})
local a, b = rt:addPlayer("Attack"), rt:addPlayer("Target")
for _, p in { a, b } do
	p:LoadCharacterAsync()
end
combat.register(a.Character, { player = a, name = "A", guildId = "red", actives = { "sword_slash", "bow_repeat" }, passives = {} })
combat.register(b.Character, { player = b, name = "B", guildId = "blue", actives = {}, passives = {} })
local attacker, target = combat.entityOf(a), combat.entityOf(b)
local V, CF = roblox.Vector3.new, roblox.CFrame.new
local castle = roblox.Instance.new("Folder")
castle.Name, castle.Parent = "Castle", rt.workspace
for _, name in { "Railings", "WaterBarriers", "HighGrounds" } do
	local folder = roblox.Instance.new("Folder")
	folder.Name, folder.Parent = name, castle
end
combat.refreshWallParams()
local function attack(slot, ay, by)
	rt:run(1.5)
	combat.graceMovement(a.Character, 5)
	combat.graceMovement(b.Character, 5)
	attacker.root.CFrame, target.root.CFrame = CF(0, ay, 0), CF(0, by, -4)
	attacker.protected, target.protected = false, false
	target.humanoid.MaxHealth = 2000
	target.humanoid.Health = target.humanoid.MaxHealth
	attacker.cooldowns = {}
	local hp = target.humanoid.Health
	assert(combat.useSkill(attacker, slot, V(0, 0, -1)))
	rt:run(1.4)
	return target.humanoid.Health < hp
end
assert(not attack(1, 3, 9), "melee cannot hit the high ground from below")
assert(attack(1, 9, 9), "melee works when both characters climb")
for _, name in { "Railings", "WaterBarriers" } do
	local wall = roblox.Instance.new("Part")
	wall.Size, wall.CFrame, wall.Anchored = V(10, 2.2, 0.5), CF(0, 1.1, -2), true
	wall.Parent = castle[name]
	combat.refreshWallParams()
	-- 2026-10-20 会社決定：柵と水路の縁は、近接も遠距離も攻撃が通り抜ける（人だけが通れない）
	assert(attack(1, 3, 3), "melee attacks cross " .. name)
	assert(attack(2, 3, 3), "ranged attacks cross " .. name)
	do
		-- 突進で柵を越えることはできない
		local from = CF(0, 3, 0)
		attacker.root.CFrame = from
		combat.graceMovement(a.Character, 5)
		assert(not combat.moveForTest(attacker, V(0, 3, -6)), "people cannot move across " .. name)
	end
	wall:Destroy()
end
combat.refreshWallParams()
assert(attack(2, 3, 9), "ranged attacks reach an elevated target")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 高低差・柵（攻撃は通る・人は通れない）・水路の実戦判定 OK")
