-- A stale initial roster is never authority to exceed twenty or join a finished match.
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "initial-admission", privateServerId = "initial-admission" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.ArrivalWaitSeconds, config.Match.CountdownSeconds = 0.1, 0.1
local bridge = rt.requireInstance(common.MatchBridge)
local roster, players = {}, {}
for i = 1, 21 do
	local p = rt:addPlayer("Initial" .. i)
	players[i], roster[tostring(p.UserId)] = p, "G"
end
bridge.setMatch("initial-admission", {
	matchId = "initial",
	accessCode = "code",
	seed = 7,
	createdAt = rt.baseTime,
	flags = { G = { name = "G", color = { 80, 100, 180 }, open = true } },
	members = roster,
	mercenaries = {},
})
rt:runServerScript("Battle")
rt:run(4)
local count, rejected = 0, nil
for _, p in players do
	if p:GetAttribute("GuildId") == "G" then
		count += 1
	else
		rejected = p
	end
end
assert(count == 20 and rejected, "initial roster still enforces twenty members per team")
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
assert(match.setRemaining(1), "advance the match deadline")
rt:run(2)
-- Retry admission of an already listed identity after the match finishes.
local accepted = players[1]
rt:removePlayer(accepted)
local back = rt:addPlayer(accepted.Name, function(p)
	p.UserId = accepted.UserId
end)
rt:run(3)
assert(back:GetAttribute("GuildId") == nil, "the initial roster cannot bypass the ended-phase gate")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS initial admission: twenty-person cap and no roster-based admission after the time limit")
