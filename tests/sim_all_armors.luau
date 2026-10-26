--!strict
-- 旧防具検査を現仕様の40パッシブ検査へ更新。装備系統・重複・実行を確認する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local passives = rt.requireInstance(shared.Data.Passives)
local weapons = rt.requireInstance(shared.Data.Weapons)
local loadout = rt.requireInstance(shared.Loadout)
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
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
assert(#passives.list == 40, "All forty adopted passives are covered")
for i, passive in passives.list do
	assert(loadout.bonus({ passive.id }, passive.system, passive.effect) == passive.value, "Own-system effect: " .. passive.id)
	assert(loadout.bonus({ passive.id, passive.id }, passive.system, passive.effect) == passive.value, "Duplicate cannot double effect: " .. passive.id)
	assert(loadout.bonus({ passive.id }, "invalid_system", passive.effect) == 0, "Other-system effect rejected: " .. passive.id)
	local skill
	for _, weapon in weapons.list do
		if weapon.system == passive.system then
			skill = weapon
			break
		end
	end
	assert(skill, "Every passive system has an actual skill")
	local wearer, enemy = rt:addPlayer("Wear" .. i), rt:addPlayer("Enemy" .. i)
	wearer:LoadCharacterAsync()
	enemy:LoadCharacterAsync()
	wearer.Character:PivotTo(roblox.CFrame.new(i * 100, 4, 0))
	enemy.Character:PivotTo(roblox.CFrame.new(i * 100, 4, -3))
	local w = combat.register(
		wearer.Character,
		{ player = wearer, name = "W", guildId = "red", actives = { skill.id }, passives = { passive.id }, noProtection = true }
	)
	local f =
		combat.register(enemy.Character, { player = enemy, name = "F", guildId = "blue", actives = { "sword_slash" }, passives = {}, noProtection = true })
	combat.graceMovement(wearer.Character, 20)
	combat.graceMovement(enemy.Character, 20)
	assert(w.humanoid.MaxHealth == loadout.computeStats({ passive.id }).maxHp, "Company self enhancement is the only passive HP bonus")
	assert(combat.useSkill(w, 1, roblox.Vector3.new(0, 0, -1)), "Matching skill can execute: " .. passive.id)
	rt:run(skill.castTime + 0.5)
	assert(w.humanoid.WalkSpeed >= 0 and w.humanoid.WalkSpeed < 60, "Finite movement: " .. passive.id)
	assert(w.alive and f.alive, "Single skill does not corrupt combat state")
	combat.unregister(wearer.Character)
	combat.unregister(enemy.Character)
	rt:removePlayer(wearer)
	rt:removePlayer(enemy)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS all 40 passives: matching systems, duplicate rejection, baseline HP and real skill execution")
