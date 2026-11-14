--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
rt.requireInstance(rep.Shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
-- Model the live engine's effective queryability: CanCollide=true makes
-- CanQuery=false ineffective. Keep body collision and exclude the tagged core.
local castle = R.Instance.new("Folder")
castle.Name = "Castle"
castle.Parent = rt.game.Workspace
local props = R.Instance.new("Folder")
props.Name = "Props"
props.Parent = castle
local core = R.Instance.new("Part")
core.Name = "Keepheart"
core.Size = R.Vector3.new(4, 8, 4)
core.CFrame = R.CFrame.new(0, 4, -110)
core.CanCollide = true
core.CanQuery = true
core.Anchored = true
core.Parent = props
rt.services.CollectionService:AddTag(core, "Keepheart")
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
caster.root.CFrame = R.CFrame.new(0, 4, -104)
enemy.root.CFrame = R.CFrame.new(100, 4, -130)
combat.graceMovement(a.Character, 60)
combat.updateLoadout(caster, { "sword_bash" }, {})
assert(combat.useSkill(caster, 1, R.Vector3.new(0, 0, -1)))
rt:run(1)
assert(symbolDamage > 0, "Physical attack must reach the collidable core")
assert(core.CanCollide, "Body collision must remain enabled")
local before = symbolDamage
-- A new ordinary prop must still block after refresh: folder inclusion is live.
local blocker = R.Instance.new("Part")
blocker.Name = "OrdinaryProp"
blocker.Size = R.Vector3.new(4, 8, 1)
blocker.CFrame = R.CFrame.new(0, 4, -107)
blocker.CanQuery = true
blocker.Parent = props
combat.updateLoadout(caster, { "sword_bash" }, {})
caster.gcdUntil = 0
combat.useSkill(caster, 1, R.Vector3.new(0, 0, -1))
rt:run(1)
assert(symbolDamage == before, "Ordinary props must still block attacks")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS collidable symbol direct physical attack and ordinary prop obstruction")
