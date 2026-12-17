--!strict
-- 12/4ユーザー：大魔法などの魔法陣は、自分が魔法を使っても自分の魔法陣が見える。
--   lune run tests/sim_cast_circle_self.luau
-- 狙う地面のない大魔法（エクスプロージョン・召雷・ウォーターキャノン）も、使う人の足元の位置を魔法陣として送る。
-- メテオ・アースクエイクは狙った地面に出す。エクスプロージョンは狙った相手の所には出さない（相手への予告印なし）。
local Runtime = require("./sim/Runtime")
local r = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local weapons = rt.requireInstance(shared.Data.Weapons)
-- エクスプロージョンの即死（30%）で目の前の敵が倒れると、次の技の相手がいなくなるので、この検査では即死を止める
rt.requireInstance(shared.Config).CompanyCombat.ExecuteChance = 0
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
local caster = entity("Caster", "A", base)
local foe = entity("Foe", "B", base + V.new(0, 0, -20))
for _, id in { "gstaff_meteor", "gstaff_quake", "gstaff_explosion", "gstaff_thunder", "gstaff_water" } do
	combat.clearAll()
	for _, e in { caster, foe } do
		e.statuses, e.cooldowns, e.gcdUntil, e.protected, e.alive = {}, {}, 0, false, true
		e.humanoid.MaxHealth, e.humanoid.Health = 5000, 5000
		e.moveGraceUntil = rt.workspace:GetServerTimeNow() + 1000
	end
	caster.casting = nil
	caster.root.CFrame = C.new(base)
	foe.root.CFrame = C.new(base + V.new(0, 0, -20))
	caster.actives = { id }
	local log = rt.remotes.Fx and rt.remotes.Fx.fired or {}
	local before = #log
	local ok, why = combat.useSkill(caster, 1, V.new(0, 0, -1), base + V.new(0, 0, -20))
	assert(ok, id .. ":" .. tostring(why))
	local cast = nil
	for i = before + 1, #rt.remotes.Fx.fired do
		local d = rt.remotes.Fx.fired[i].args[1]
		if typeof(d) == "table" and d.t == "cast" and d.model == caster.model then
			cast = d
		end
	end
	assert(cast and weapons.byId[id].castTime >= 1, id .. " 詠唱の知らせ")
	assert(typeof(cast.pos) == "Vector3", id .. " 魔法陣の位置を送る（自分にも見える）")
	local fromCaster = (cast.pos - base).Magnitude
	print(`{id}：魔法陣の位置 {tostring(cast.pos)}（使う人から{math.floor(fromCaster)}）`)
	if id == "gstaff_explosion" or id == "gstaff_thunder" or id == "gstaff_water" then
		assert(fromCaster < 1, id .. " 使う人の足元に出す（狙った相手には出さない）")
	end
	rt:run(weapons.byId[id].castTime + 1)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 大魔法の魔法陣は自分が使っても見える")
