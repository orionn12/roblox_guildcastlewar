--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new({ live = true, jobId = "guard-rewards", privateServerId = "guard-rewards" })
rt:mountProject("battle.project.json")
local rep, scripts = rt.game.ReplicatedStorage, rt.game.ServerScriptService
local config = rt.requireInstance(rep.Shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 100, 200
config.Match.CountdownSeconds, config.Match.DurationSeconds, config.Match.ResultSeconds = 0.1, 60, 0.1
config.Symbol.MaxHp = 1
rt.requireInstance(rep.Shared.Net).setup()
local store = rt.requireInstance(scripts.Common.PlayerStore)
store.start()
local player = rt:addPlayer("SoloGuild")
rt:run(0.2)
local guilds = rt.requireInstance(scripts.Common.GuildStore)
local created, guild = guilds.create(player.UserId, player.DisplayName, "単独守備兵検査", 1)
assert(created, "Create a real guild for ranking verification")
store.update(player, function(data)
	assert(store.chooseStarter(data, "warrior"))
	data.guildId, data.guildIds = guild.id, { guild.id }
end)
local bridge = rt.requireInstance(scripts.Common.MatchBridge)
bridge.setMatch("guard-rewards", {
	matchId = "guard-rewards",
	accessCode = "test-only",
	seed = 42,
	createdAt = rt.baseTime,
	flags = { [guild.id] = { name = guild.name, color = { 100, 120, 140 } } },
	members = { [tostring(player.UserId)] = guild.id },
	mercenaries = {},
})
rt:runServerScript("Battle")
rt:run(2)
local match = rt.requireInstance(scripts.Battle.MatchService)
local combat = rt.requireInstance(scripts.Common.CombatService)
assert(match.getPhase() == "running" and match.getOwner() == "CASTLE_GUARD", "Guards initially own a running match")
local _, built = match.getMap()
combat.graceMovement(player.Character, 20)
player.Character:PivotTo(R.CFrame.new(built.symbolPosition + R.Vector3.new(0, 0, 5)))
local entity = combat.entityOf(player)
entity.actives = { "sword_slash" }
assert(combat.useSkill(entity, 1, R.Vector3.new(0, 0, -1)), "Solo guild can attack the symbol normally")
rt:run(0.6)
assert(match.getOwner() == guild.id, "The real attack captures the castle")
for _ = 1, 5 do
	combat.entityOf(player).contribution.damage += 1000
	rt:run(1)
end
assert(match.setRemaining(1))
rt:run(2)
local data = store.get(player) or rt.stores.data.PlayerData_v1["u_" .. player.UserId]
assert(data.lastResult and data.lastResult.won and data.lastResult.money > 0, "Solo guard victory keeps ordinary money and quests")
local saved = rt.stores.data.Guilds_v1["g_" .. guild.id]
assert(saved.stats.matches == 1 and saved.stats.wins == 0, "The match is saved but solo guard victory is not a ranked guild win")
assert(saved.stats.captures == 0 and saved.stats.points == 0, "Solo victory cannot farm ranked captures or war points")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS real guild versus guards: money retained, victory/captures/war points excluded from rankings")
