--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
rt.requireInstance(rep.Shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local symbolDamage = 0
combat.start({
	canFight = function()
		return true
	end,
	symbolAttackable = function()
		return true
	end,
	symbolPosition = function()
		return R.Vector3.new(0, 4, -110)
	end,
	onSymbolHit = function(_, amount)
		symbolDamage += amount
	end,
	onDeath = function() end,
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local a, b = rt:addPlayer("Caster"), rt:addPlayer("HumanBeyondSymbol")
for _, player in { a, b } do
	player:LoadCharacterAsync()
end
local caster = combat.register(a.Character, { player = a, name = a.Name, guildId = "A", actives = {}, passives = {}, noProtection = true })
local enemy = combat.register(b.Character, { player = b, name = b.Name, guildId = "B", actives = {}, passives = {}, noProtection = true })
for _, id in { "bow_pierce", "staff_fireball", "gstaff_water" } do
	combat.clearAll()
	caster.root.CFrame, enemy.root.CFrame = R.CFrame.new(0, 4, -100), R.CFrame.new(0, 4, -130)
	combat.graceMovement(a.Character, 60)
	combat.graceMovement(b.Character, 60)
	enemy.humanoid.Health = enemy.humanoid.MaxHealth
	combat.updateLoadout(caster, { id }, {})
	caster.gcdUntil = 0
	local before = enemy.humanoid.Health
	assert(combat.useSkill(caster, 1, R.Vector3.new(0, 0, -1)), id .. "を発動")
	rt:run(5)
	assert(enemy.humanoid.Health < before, id .. "は手前の象徴にさえぎられず人に当たる")
	assert(symbolDamage == 0, "人を選択した攻撃で象徴へ吸われない")
end
combat.clearAll()
enemy.root.CFrame = R.CFrame.new(100, 4, -130)
combat.updateLoadout(caster, { "sword_bash" }, {})
caster.gcdUntil = 0
assert(combat.useSkill(caster, 1, R.Vector3.new(0, 0, -1)), "人がいないときは象徴を選べる")
rt:run(1)
assert(symbolDamage > 0, "象徴への直接攻撃は維持")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 人を象徴より優先・弾/前方範囲の通過・象徴への直接攻撃")
