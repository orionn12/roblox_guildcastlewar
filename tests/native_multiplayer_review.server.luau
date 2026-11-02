assert(game.PlaceId == 0 and game.GameId == 0, "local review only")
local Players = game:GetService("Players")
local test = game:GetService("StudioTestService")
local args = test:GetTestArgs() or {}
local function untilTrue(fn, seconds, message)
	local deadline = os.clock() + seconds
	repeat
		if fn() then
			return
		end
		task.wait(0.1)
	until os.clock() > deadline
	error(message)
end
local reports = {}
local remote = game.ReplicatedStorage:WaitForChild("NativeReviewReport")
remote.OnServerEvent:Connect(function(p, report)
	reports[p.UserId] = report
end)
local ok, result = xpcall(function()
	untilTrue(function()
		return #Players:GetPlayers() == 2
	end, 40, "two simulated players did not arrive")
	local ps = Players:GetPlayers()
	table.sort(ps, function(a, b)
		return a.Name < b.Name
	end)
	local common = game.ServerScriptService.Common
	local store = require(common.PlayerStore)
	assert(store.isMemoryOnly(), "must not use persistent data")
	untilTrue(function()
		return store.get(ps[1]) and store.get(ps[2])
	end, 30, "profiles not ready")
	untilTrue(function()
		return reports[ps[1].UserId] and reports[ps[2].UserId]
	end, 30, "client GUI reports missing")
	for _, p in ps do
		local report = reports[p.UserId]
		assert(report.count == 3 and report.names == "ChatTab_public,ChatTab_team,ChatTab_guild", "incorrect chat buttons")
	end
	local config = require(game.ReplicatedStorage.Shared.Config)
	config.Match.CountdownSeconds = 1
	config.Match.DurationSeconds = 600
	workspace:SetAttribute("PrivateDebugTeam", if args.sameTeam then "TEST_A" else nil)
	require(game.ServerScriptService.Lobby.StudioPreview).start()
	local match = require(game.ServerScriptService.BattlePreview.MatchService)
	untilTrue(function()
		return match.getPhase() == "running"
	end, 30, "battle did not start")
	local expected = if args.sameTeam then 2 else 1
	untilTrue(function()
		return workspace:GetAttribute("DefenderCount") == expected
	end, 20, "wrong initial defender count")
	local a, b = ps[1]:GetAttribute("GuildId"), ps[2]:GetAttribute("GuildId")
	assert((a == b) == (args.sameTeam == true), "simulated side allocation mismatch")
	if not args.sameTeam then
		assert(match.hitSymbolForTest(ps[1], 10000000), "direct capture test input rejected")
		untilTrue(function()
			return match.getOwner() == a
		end, 5, "direct capture did not set owner")
		untilTrue(function()
			return workspace:GetAttribute("DefenderCount") == 0
		end, 5, "defenders did not withdraw")
		ps[2]:Kick("Native local review: disconnect second simulated client")
		untilTrue(function()
			return #Players:GetPlayers() == 1
		end, 10, "simulated client did not leave")
		task.wait(8)
		assert(workspace:GetAttribute("DefenderCount") == 0, "defenders returned before ten seconds")
		untilTrue(function()
			return workspace:GetAttribute("DefenderCount") == 1
		end, 8, "defenders did not return after opponent left")
	end
	return { passed = true, sameTeam = args.sameTeam == true, initialDefenders = expected, chatClients = 2, usedRealAccounts = false, persistentWrites = false }
end, debug.traceback)
if not ok then
	warn("NATIVE_MULTIPLAYER_FAIL", result)
else
	print("NATIVE_MULTIPLAYER_PASS", game.HttpService:JSONEncode(result))
end
test:EndTest(if ok then result else { passed = false, reason = result })
