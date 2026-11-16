--!strict
local Runtime = require("./sim/Runtime")
local mode = require("@lune/process").args[1] or "lobby"
if mode == "lobby" then
	local rt = Runtime.new({ live = true, jobId = "private-debug-lobby", privateServerId = "" })
	rt:mountProject("lobby.project.json")
	local shared = rt.game.ReplicatedStorage.Shared
	local config = rt.requireInstance(shared.Config)
	local admin, stranger = rt:addPlayer("Owner"), rt:addPlayer("Stranger")
	config.AdminUserIds = { admin.UserId }
	rt:runServerScript("Lobby")
	rt:run(2)
	assert(admin:GetAttribute("PrivateDebugAccess") and not stranger:GetAttribute("PrivateDebugAccess"), "Only owner receives entrance access")
	assert(not rt:invokeServer("PrivateDebug", stranger, "TEST_A", 3), "Forged debug request is rejected on server")
	assert(rt:invokeServer("PrivateDebug", admin, "TEST_B", 4), "Owner can reserve a private test battle")
	assert(#rt.teleports == 1 and #rt.teleports[1].players == 1, "Only requesting owner is transferred")
	local bridge = rt.requireInstance(rt.game.ServerScriptService.Common.MatchBridge)
	local record = bridge.getMatch("psid-1")
	assert(
		record and record.debugOwner == admin.UserId and record.debugBots == 4 and record.members[tostring(admin.UserId)] == "TEST_B",
		"Reservation persists authoritative owner and setup"
	)
	local second = rt:addPlayer("SecondAdmin")
	table.insert(config.AdminUserIds, second.UserId)
	rt:run(1)
	assert(rt:invokeServer("PrivateDebug", second, "TEST_A", 2), "second admin joins shared test server")
	assert(#rt.teleports == 2 and rt.teleports[1].accessCode == rt.teleports[2].accessCode, "both admins use the same reservation")
	assert(bridge.getMatch("psid-1").members[tostring(second.UserId)] == "TEST_A", "second admin's selected team persists")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
else
	-- Admission is tested directly with an authoritative match record.
	local battle = Runtime.new({ live = true, jobId = "private-debug-battle", privateServerId = "test-debug" })
	battle:mountProject("battle.project.json")
	local battleShared = battle.game.ReplicatedStorage.Shared
	local battleConfig = battle.requireInstance(battleShared.Config)
	battleConfig.AdminUserIds = { 1001, 1003 }
	battle.requireInstance(battle.game.ServerScriptService.Common.MatchBridge).setMatch("test-debug", {
		matchId = "debug_test",
		accessCode = "code",
		seed = 42,
		createdAt = 0,
		flags = {},
		members = { ["1001"] = "TEST_B", ["1003"] = "TEST_A" },
		mercenaries = {},
		debugOwner = 1001,
		debugBots = 4,
	})
	battle:runServerScript("Battle")
	local owner = battle:addPlayer("Owner")
	local outsider = battle:addPlayer("Outsider")
	local second = battle:addPlayer("SecondAdmin")
	-- Count the initial roster before combat deaths enter the 15-second respawn queue.
	battle:run(6)
	assert(owner:GetAttribute("GuildId") == "TEST_B", "Requested player team is retained")
	assert(not outsider:GetAttribute("GuildId"), "Other users cannot join dedicated battle")
	assert(battle.game.ReplicatedStorage.Remotes:FindFirstChild("StudioDebug"), "Dedicated battle enables owner test controls")
	assert(not battle:invokeServer("StudioDebug", outsider, "finish", nil), "Outsider cannot use test controls")
	local counts = { TEST_A = 0, TEST_B = 0 }
	for _, model in battle.workspace:GetChildren() do
		if model:IsA("Model") and model ~= owner.Character and model ~= second.Character then
			local guild = model:GetAttribute("GuildId")
			if counts[guild] then
				counts[guild] += 1
			end
		end
	end
	assert(counts.TEST_A == 4 and counts.TEST_B == 4, "Bot counts exclude the player")
	local symbols, tags = {}, {}
	for _, model in battle.workspace:GetChildren() do
		if model:IsA("Model") then
			local tag = model:FindFirstChild("GuildTag", true)
			if tag then
				local guild = tag:GetAttribute("GuildId")
				local symbol = tag:GetAttribute("Symbol")
				assert(not symbols[guild] or symbols[guild] == symbol, "teammates share their guild emblem")
				symbols[guild] = symbol
				tags[guild] = tag
			end
		end
	end
	assert(symbols.TEST_A and symbols.TEST_B and symbols.TEST_A ~= symbols.TEST_B, "opposing test teams have different overhead flag emblems")
	local store = battle.requireInstance(battle.game.ServerScriptService.Common.GuildStore)
	local created, saved = store.create(9801, "Leader", "EmblemTest", 1)
	assert(created and saved, "custom guild fixture is created")
	assert(store.setMark(saved.id, 9801, { symbol = 13, bg = 2, color = 7 }), "custom guild emblem is saved")
	local match = battle.requireInstance(battle.game.ServerScriptService.Battle.MatchService)
	local roblox = require("@lune/roblox")
	match.ensureGuild(saved.id, saved.name, roblox.Color3.fromRGB(100, 100, 200))
	local custom = roblox.Instance.new("Model")
	custom.Name, custom.Parent = "CustomEmblem", battle.workspace
	local head = roblox.Instance.new("Part")
	head.Name, head.Parent = "Head", custom
	match.decorate(custom, saved.id, nil, "healer")
	local customTag = custom:FindFirstChild("GuildTag")
	assert(customTag.Plate.Job.AnchorPoint == roblox.Vector2.new(1, 1), "職業マークは右下を基準にする")
	assert(customTag.Plate.Job.Position == roblox.UDim2.fromScale(1, 1), "職業マークを旗の右下に表示する")
	assert(customTag.Plate.Job.Size == roblox.UDim2.fromScale(0.55, 0.55), "職業マークを少し拡大する")
	assert(
		customTag:GetAttribute("Symbol") == 13 and customTag:GetAttribute("MarkColor") == 7 and customTag:GetAttribute("BgPattern") == 2,
		"saved guild emblems are preserved"
	)
	local ctx = battle:createClient(owner)
	battle:require(ctx, battle.game.StarterPlayer.StarterPlayerScripts.BattleClient.GuildTags).start()
	for jobId in battle.requireInstance(battleShared.Data.Jobs).byId do
		customTag:SetAttribute("Job", jobId)
		battle:run(0.35)
		assert(customTag.Plate.Job.BackgroundTransparency == 1, "all job badges retain transparent backgrounds")
		assert(customTag.Plate.Job:GetAttribute("ShownJob") == jobId, "all job badges render their current job")
	end
	assert(tags.TEST_A.Plate.Mark.Text ~= tags.TEST_B.Plate.Mark.Text, "client renders distinct emblems for opposing test teams")
	assert(match.setTestJob(owner, "mage"), "owner can respawn as another test job")
	battle:run(1)
	local respawnTag = owner.Character:FindFirstChild("GuildTag", true)
	assert(respawnTag and respawnTag:GetAttribute("Symbol") == symbols.TEST_B, "emblem stays with the team after a job change and respawn")
	assert(second.Character and second:GetAttribute("GuildId") == "TEST_A", "second administrator is admitted to selected team")
	assert(#battle.errors == 0, table.concat(battle.errors, "\n"))
	print("PASS private debug: admission, exact bots, distinct team emblems, saved guild marks, client rendering and respawn")
end
