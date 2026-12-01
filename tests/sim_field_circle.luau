--!strict
-- 12/1ユーザー（#456）：光と闇のフィールドは自分を中心にした円（半径40）。当たり判定も円に合わせる。
--   lune run tests/sim_field_circle.luau
-- 術者から35の敵はかかり、45の敵はかからない（前は65まで）。高さが違っても水平の距離で決まる。
local Runtime = require("./sim/Runtime")
local r = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local weapons = rt.requireInstance(shared.Data.Weapons)
local rules = rt.requireInstance(shared.SkillRules)
local combatRules = rt.requireInstance(shared.Combat)
local V, C = r.Vector3, r.CFrame
local base = V.new(0, 4, -100)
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
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local function entity(name, guild, pos)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	p.Character:PivotTo(C.new(pos))
	return combat.register(p.Character, { player = p, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true })
end
assert(rules.FieldRadius == 40, "フィールドの半径40")
local user = entity("User", "A", base)
local near = entity("Near", "B", base + V.new(35, 0, 0))
local far = entity("Far", "B", base + V.new(45, 0, 0))
local high = entity("High", "B", base + V.new(0, 12, 36)) -- 段差の上でも水平の距離36なら入る
local function reset()
	combat.clearAll()
	for _, e in { user, near, far, high } do
		e.statuses = {}
		e.cooldowns = {}
		e.gcdUntil = 0
		e.protected = false
		e.alive = true
		e.humanoid.MaxHealth, e.humanoid.Health = 5000, 5000
		e.moveGraceUntil = rt.workspace:GetServerTimeNow() + 1000
	end
	user.root.CFrame = C.new(base)
	near.root.CFrame = C.new(base + V.new(35, 0, 0))
	far.root.CFrame = C.new(base + V.new(45, 0, 0))
	high.root.CFrame = C.new(base + V.new(0, 12, 36))
end
local function cast(id: string, kind: string)
	reset()
	user.actives = { id }
	local ok, why = combat.useSkill(user, 1, V.new(0, 0, -1))
	assert(ok, id .. ":" .. tostring(why))
	rt:run(weapons.byId[id].castTime + 0.4)
	local t = rt.workspace:GetServerTimeNow()
	local n, f, h = combatRules.hasStatus(near.statuses, kind, t), combatRules.hasStatus(far.statuses, kind, t), combatRules.hasStatus(high.statuses, kind, t)
	print(`{id}：35の敵 {n}・45の敵 {f}・段差の上の敵 {h}`)
	assert(n and h, id .. " 円の中の敵にかかる")
	assert(not f, id .. " 円の外（45）の敵にはかからない")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end
cast("scripture_light", "blind")
cast("stealth_world", "darkness")
-- 闇のフィールドは5秒続く：あとから円に入った敵にもかかり、外の敵にはかからない
reset()
user.actives = { "stealth_world" }
assert(combat.useSkill(user, 1, V.new(0, 0, -1)))
rt:run(weapons.byId.stealth_world.castTime + 0.2)
far.statuses = {}
far.root.CFrame = C.new(base + V.new(30, 0, 0))
rt:run(0.6)
assert(combatRules.hasStatus(far.statuses, "darkness", rt.workspace:GetServerTimeNow()), "あとから円に入った敵にもかかる")
print("PASS 光と闇のフィールドは半径40の円")
