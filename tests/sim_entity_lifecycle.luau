-- Character reuse must not retain old death handlers or delayed cleanup.
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage").Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.CombatService)
local deaths = 0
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
	onDeath = function()
		deaths += 1
	end,
	guildIndex = function()
		return 1
	end,
})
local p = rt:addPlayer("Reusable")
p:LoadCharacterAsync()
local options = { player = p, name = p.Name, guildId = "team", actives = {}, passives = {}, noProtection = true }
local first = combat.register(p.Character, options)
combat.unregister(p.Character)
p.Character.Humanoid.Died:Fire()
assert(deaths == 0 and first.contribution.deaths == 0, "Unregistered character cannot report a battle death")
local second = combat.register(p.Character, options)
local third = combat.register(p.Character, options)
p.Character.Humanoid.Died:Fire()
assert(deaths == 1 and second.contribution.deaths == 0 and third.contribution.deaths == 1, "Re-registering reports one death for only the active entity")
local replacement = combat.register(p.Character, options)
replacement.root.Anchored = false
rt:run(2.2)
assert(combat.entityOf(p) == replacement, "Old delayed death cleanup cannot remove a replacement entity")
combat.unregister(p.Character)
assert(not replacement.alive and combat.entityOf(p) == nil, "Unregister invalidates the entity")
-- 復活・破棄済みの発射者から遅れて届いた攻撃で、旧rootを参照しない。
local enemy = rt:addPlayer("ImpactTarget")
enemy:LoadCharacterAsync()
local target = combat.register(enemy.Character, { player = enemy, name = enemy.Name, guildId = "enemy", actives = {}, passives = {}, noProtection = true })
p.Character:Destroy()
local weapons = rt.requireInstance(shared.Data.Weapons)
local before = target.humanoid.Health
combat.damageEntity(replacement, target, weapons.byId.tool_trap, 30)
assert(target.humanoid.Health == before - 30, "Queued trap impact does not read the destroyed owner root")
replacement.passives = { "dagger_p1" }
combat.damageEntity(replacement, target, weapons.byId.dagger_throw, 10)
assert(target.humanoid.Health == before - 40, "Destroyed dagger owner cannot apply positional backstab or corrupt delayed damage")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS entity lifecycle: unregister, repeated registration, single death and delayed cleanup")
