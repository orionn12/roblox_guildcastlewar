--!strict
-- 11/14 Claude（A/B実機v164）：試合が始まる前（到着待ち）に臨時ギルドAを受け入れギルドが引き継ぐと、
-- 城主（守備兵団）の点数に「時刻0からの経過」が足され、盤面に17億点以上が出た。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "merge-score", privateServerId = "merge-score" })
rt:mountProject("battle.project.json")
local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.ArrivalWaitSeconds, config.Match.CountdownSeconds = 20, 0.1
config.Symbol.SiegePerSecond = 0
local common = rt.game.ServerScriptService.Common
local bridge = rt.requireInstance(common.MatchBridge)
local first = rt:addPlayer("FirstSolo")
bridge.setMatch("merge-score", {
	matchId = "merge",
	accessCode = "code",
	seed = 7,
	createdAt = rt.baseTime,
	flags = { tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true } },
	members = { [tostring(first.UserId)] = "tmp_A", ["999999"] = "tmp_A" }, -- もう1人の到着を待つ
	mercenaries = { [tostring(first.UserId)] = true },
})
rt:runServerScript("Battle")
rt:run(2)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
assert(match.getPhase() ~= "running", "到着待ちのうちに次の人が来る")
rt:addPlayer("OpenGuild", function(player)
	bridge.setTicket(player.UserId, {
		privateServerId = "merge-score",
		guildId = "G1",
		guildName = "OpenGuild",
		color = { 100, 120, 180 },
		mercenary = false,
		automatic = true,
		open = true,
	})
end)
rt:run(0.5)
assert(first:GetAttribute("GuildId") == "G1", "受け入れギルドが臨時ギルドAを引き継ぐ")
rt:run(25)
assert(match.getPhase() == "running", "到着待ちのあと試合が始まる")
local fired = rt.remotes.BattleState and rt.remotes.BattleState.fired or {}
local state = fired[#fired] and fired[#fired].args[1]
assert(state and state.guilds, "盤面の状態が送られる")
local guard = 0
for _, g in state.guilds do
	if g.id == "CASTLE_GUARD" then
		guard = g.points
	end
end
assert(guard <= config.Match.DurationSeconds, ("守備兵団の点数は試合の経過ぶんだけ（%d）"):format(guard))
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS merge before start: the castle guard's points cover only the running match")
