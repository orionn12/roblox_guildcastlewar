--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
rt.requireInstance(rep.Shared.Net).setup()
rt.requireInstance(rep.Shared.Config).Match.SoldierTeamSize = 1
local map = rt.requireInstance(rep.Shared.MapGen).generate(42)
local built = rt.requireInstance(rt.game.ServerScriptService.Battle.MapBuilder).build(map)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local owner = "OWNER"
match.getOwner = function()
	return owner
end
match.getPhase = function()
	return "running"
end
match.getMap = function()
	return map, built
end
match.humanTeams = function()
	return {}
end
match.soldierTeams = function()
	return { { id = "ATTACKER", name = "Attacker", color = R.Color3.fromRGB(200, 60, 60), humans = 0 } }
end
match.ensureGuild = function()
	return 1
end
match.decorate = function() end
match.spawnCFrameFor = function()
	return R.CFrame.new(built.symbolPosition + R.Vector3.new(0, 0, 10))
end
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
combat.start({
	canFight = function()
		return false
	end,
	symbolAttackable = function()
		return false
	end,
	symbolPosition = function()
		return nil
	end,
	onSymbolHit = function() end,
	onDeath = function() end,
	guildIndex = function()
		return 1
	end,
})
local enemies = {}
for index, id in { "OWNER", "OTHER_ATTACKER" } do
	local player = rt:addPlayer(id)
	player:LoadCharacterAsync()
	player.Character:PivotTo(R.CFrame.new(built.symbolPosition + R.Vector3.new(index * 4, 0, 10)))
	enemies[id] = combat.register(player.Character, { player = player, name = id, job = "warrior", guildId = id, actives = {}, passives = {} })
end
local seen = {}
combat.canSee = function(_, other)
	seen[other.guildId] = true
	return true
end
rt.requireInstance(rt.game.ServerScriptService.Battle.BotService).start()
rt:run(0.8)
assert(seen.OWNER and not seen.OTHER_ATTACKER, "攻め手は城主を探し、ほかの攻め手を狙わない")
local soldier
for _, e in combat.allEntities() do
	if not e.player then
		soldier = e
	end
end
assert(soldier, "攻める兵士が存在する")
soldier.lastAttacker, soldier.lastAttackedAt = enemies.OTHER_ATTACKER, rt.workspace:GetServerTimeNow()
table.clear(seen)
rt:run(0.4)
assert(seen.OTHER_ATTACKER, "ほかの攻め手に攻撃されたら反撃する")
soldier.lastAttackedAt = rt.workspace:GetServerTimeNow() - 11
table.clear(seen)
rt:run(0.4)
assert(not seen.OTHER_ATTACKER, "反撃の期限後は城を目指す行動に戻る")
owner = "ATTACKER"
table.clear(seen)
rt:run(0.4)
assert(seen.OWNER and seen.OTHER_ATTACKER, "城主側の兵士はすべての攻め手を索敵する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 攻め手の対象制限・反撃と期限・守る側の全陣営索敵")
