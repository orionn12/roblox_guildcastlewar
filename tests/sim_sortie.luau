--!strict
-- #370 replaces the former manual battlefield/temporary-C selection tests.
local Runtime = require("./sim/Runtime")
local process = require("@lune/process")
local phase = process.args[1] or "lobby"
if phase == "lobby" then
	local rt = Runtime.new({ live = true, jobId = "auto-lobby" })
	rt:mountProject("lobby.project.json")
	local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
	config.LobbyPlaceId, config.BattlePlaceId = 111, 222
	rt:runServerScript("Lobby")
	local solo, member = rt:addPlayer("Solo"), rt:addPlayer("Member")
	rt:run(1)
	local common = rt.game.ServerScriptService.Common
	local store, guilds, bridge = rt.requireInstance(common.PlayerStore), rt.requireInstance(common.GuildStore), rt.requireInstance(common.MatchBridge)
	local function req(p, action, payload)
		local result = rt:invokeServer("LobbyRequest", p, action, payload)
		rt:run(2.1)
		return result
	end
	assert(req(solo, "chooseStarter", "warrior").ok, "solo starter")
	assert(req(member, "chooseStarter", "warrior").ok, "member starter")
	local ok, guild = guilds.create(member.UserId, member.Name, "自動割振り検査", 1)
	assert(ok, "create guild")
	store.update(member, function(d)
		d.guildId, d.guildIds = guild.id, { guild.id }
	end)
	local function publish(id, age, flags, open, total, seconds)
		bridge.publishBattle({
			privateServerId = id,
			accessCode = "code-" .. id,
			matchId = id,
			flags = flags,
			open = open,
			names = {},
			totalPlayers = total,
			remainingSeconds = seconds,
			createdAt = if id == "oldest" then nil else rt.baseTime - age,
			updatedAt = rt.baseTime + math.floor(rt.now),
		})
	end
	publish("newer", 100, { tmp_A = 15, tmp_B = 14 }, {}, 29, 900)
	publish("oldest", 400, { tmp_A = 1, tmp_B = 1 }, {}, 2, 900)
	bridge.setMatch(
		"oldest",
		{ matchId = "oldest", accessCode = "code-oldest", seed = 7, createdAt = rt.baseTime - 400, flags = {}, members = {}, mercenaries = {} }
	)
	local result = req(solo, "sortie")
	assert(result.ok, "solo deploys without a selection screen")
	assert(
		rt.teleports[#rt.teleports].accessCode == "code-oldest",
		"oldest eligible battle wins, including an older server that only stores its creation time in the roster"
	)
	local ticket = bridge.takeTicket(solo.UserId)
	assert(ticket and ticket.automatic and ticket.mercenary, "server issues an automatic mercenary ticket")
	rt.services.TeleportService.TeleportInitFailed:Fire(solo, require("@lune/roblox").Enum.TeleportResult.Unauthorized, "test failure", 222, nil)
	rt:run(0.2)
	for _, battle in bridge.listBattles() do
		if battle.privateServerId == "oldest" then
			assert(
				battle.totalPlayers == 2 and not battle.pending[tostring(solo.UserId)],
				"terminal asynchronous failure immediately releases the reserved slot"
			)
		end
	end
	assert(not req(solo, "joinBattleAs", { id = "newer", target = "tmp_A" }).ok, "old manual selection remote cannot bypass routing")
	publish("my-guild", 1, { [guild.id] = 1, tmp_A = 19, tmp_B = 19 }, {}, 49, 20)
	result = req(member, "sortie")
	assert(result.ok and rt.teleports[#rt.teleports].accessCode == "code-my-guild", "existing guild may join a late battle beyond forty")
	ticket = bridge.takeTicket(member.UserId)
	assert(ticket and ticket.guildId == guild.id and not ticket.mercenary, "guild ticket preserves membership role")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("PASS lobby: direct automatic sortie, oldest first, no manual bypass, late own-guild join")
elseif phase == "battle" then
	local rt = Runtime.new({ live = true, jobId = "auto-battle", privateServerId = "auto-battle" })
	rt:mountProject("battle.project.json")
	local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
	config.LobbyPlaceId, config.BattlePlaceId = 111, 222
	config.Match.ArrivalWaitSeconds, config.Match.CountdownSeconds = 0.1, 0.1
	config.Symbol.SiegePerSecond = 0
	local common = rt.game.ServerScriptService.Common
	local bridge = rt.requireInstance(common.MatchBridge)
	local first = rt:addPlayer("FirstSolo")
	bridge.setMatch("auto-battle", {
		matchId = "auto",
		accessCode = "code",
		seed = 7,
		createdAt = rt.baseTime,
		flags = { tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true } },
		members = { [tostring(first.UserId)] = "tmp_A" },
		mercenaries = { [tostring(first.UserId)] = true },
	})
	rt:runServerScript("Battle")
	rt:run(2)
	local store = rt.requireInstance(common.PlayerStore)
	local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
	local combat = rt.requireInstance(common.CombatService)
	local function add(name, guildId, open)
		local p = rt:addPlayer(name, function(player)
			bridge.setTicket(player.UserId, {
				privateServerId = "auto-battle",
				guildId = guildId or "tmp_A",
				guildName = name,
				color = { 100, 120, 180 },
				mercenary = guildId == nil,
				automatic = true,
				open = open ~= false,
			})
		end)
		rt:run(0.4)
		assert(p:GetAttribute("GuildId"), name .. " admitted")
		return p
	end
	assert(first:GetAttribute("GuildId") == "tmp_A", "initial solo is A")
	local second = add("SecondSolo")
	assert(second:GetAttribute("GuildId") == "tmp_B" and first.Team ~= second.Team, "second solo creates B")
	local closed = add("Closed", "Closed", false)
	assert(first:GetAttribute("GuildId") == "tmp_A" and second:GetAttribute("GuildId") == "tmp_B", "closed guild leaves both temporary teams intact")
	local guild1 = add("OpenOne", "G1", true)
	assert(first:GetAttribute("GuildId") == "G1" and first.Team == guild1.Team, "first open guild takes over A")
	assert(
		combat.entityOf(first).guildId == "G1" and first:GetAttribute("AllyChatId") == guild1:GetAttribute("AllyChatId"),
		"combat and ally communication switch together"
	)
	assert(store.get(first).guildId == "", "absorbed mercenary does not become a guild member")
	add("ClosedAgain", "Closed2", false)
	local guild2 = add("OpenTwo", "G2", true)
	assert(second:GetAttribute("GuildId") == "G2" and second.Team == guild2.Team, "second open guild takes B even with closed guilds between")
	assert(closed:GetAttribute("GuildId") == "Closed" and closed.Team ~= guild1.Team, "closed guild remains separate")
	local ids = match.guildIds()
	assert(not table.find(ids, "tmp_A") and not table.find(ids, "tmp_B"), "both temporary teams disappear")
	local metadata = bridge.getMatch("auto-battle")
	assert(
		metadata.members[tostring(first.UserId)] == "G1" and metadata.mercenaries[tostring(first.UserId)],
		"return roster and mercenary identity follow the takeover"
	)
	assert(not metadata.flags.tmp_A and not metadata.flags.tmp_B and metadata.flags.G2, "friend joining metadata follows dynamic teams")
	-- The obsolete configuration cannot end a match early after continuous control.
	config.Match.HoldToWinSeconds = 0.1
	rt:run(1)
	assert(match.getPhase() == "running", "hold duration does not terminate a running match")
	assert(match.setRemaining(1), "set a short test deadline")
	rt:run(2)
	assert(match.getPhase() == "ended" or match.getPhase() == "rooms", "time expiration ends the match")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("PASS battle: A/B, closed/open/closed/open takeover, teams/combat/chat/roster, membership preservation and time-only finish")
else
	error("unknown sortie test mode")
end
