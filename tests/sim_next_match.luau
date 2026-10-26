--!strict
local Runtime = require("./sim/Runtime")
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local phase = require("@lune/process").args[1] or "depart"
local file = "build/sim_next_match.json"
if phase == "depart" then
	local rt = Runtime.new({ live = true, jobId = "post-match" })
	rt:mountProject("battle.project.json")
	local shared = rt.game:GetService("ReplicatedStorage").Shared
	local config = rt.requireInstance(shared.Config)
	config.LobbyPlaceId, config.BattlePlaceId = 111, 222
	rt.requireInstance(shared.Net).setup()
	local common = rt.game:GetService("ServerScriptService").Common
	local store = rt.requireInstance(common.PlayerStore)
	local nextMatch = rt.requireInstance(common.NextMatch)
	local a, b, outsider = rt:addPlayer("A"), rt:addPlayer("B"), rt:addPlayer("Outsider")
	local late = rt:addPlayer("Late")
	for _, p in { a, b, outsider, late } do
		store.load(p)
		store.update(p, function(d)
			d.job = "warrior"
			d.tutorialDone = true
		end)
	end
	local allowed = { [tostring(a.UserId)] = true, [tostring(b.UserId)] = true, [tostring(late.UserId)] = true }
	local team = { guildId = "tmp_A", name = "Teammates", color = { 80, 170, 255 }, temporary = true, open = true, mercenaries = {} }
	assert(not nextMatch.go(outsider, "n_original", team, allowed), "前のチーム以外は拒否")
	assert(nextMatch.go(a, "n_original", team, allowed), "本人Aが次の待合室へ")
	assert(nextMatch.go(b, "n_original", team, allowed), "本人Bも同じ待合室へ")
	assert(#rt.teleports == 2 and rt.teleports[1].accessCode == rt.teleports[2].accessCode, "同じ仲間は同じ予約ロビーへ送る")
	local room = rt.requireInstance(common.MatchBridge).getRoom("n_original")
	assert(room and room.kind == "party" and room.allowed[tostring(a.UserId)], "参加名簿をサーバーのMemoryStoreへ保存")
	assert(store.release(late), "遅れて移動する人の保存を模擬")
	fs.writeFile(file, serde.encode("json", { snapshot = rt.stores.snapshot(), psid = room.privateServerId }))
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("✓ 次試合の本人移動・同じ予約ロビー・名簿・部外者拒否 OK")
elseif phase == "party" then
	local saved = serde.decode("json", fs.readFile(file))
	local rt = Runtime.new({ live = true, jobId = "party-room", privateServerId = saved.psid, storeSnapshot = saved.snapshot })
	rt:mountProject("lobby.project.json")
	local shared = rt.game:GetService("ReplicatedStorage").Shared
	local config = rt.requireInstance(shared.Config)
	config.LobbyPlaceId, config.BattlePlaceId = 111, 222
	rt:runServerScript("Lobby")
	rt:run(1)
	local a, b, outsider = rt:addPlayer("A"), rt:addPlayer("B"), rt:addPlayer("Outsider")
	rt:run(3)
	local lobby = rt.workspace.Lobby
	assert(lobby:GetAttribute("RoomKind") == "party" and lobby:FindFirstChild("BarCounter"), "仲間の待合室を実際に生成")
	local service = rt.requireInstance(rt.game:GetService("ServerScriptService").Lobby.Matchmaker)
	local flag = service.flagOf(a)
	assert(flag and flag == service.flagOf(b) and string.sub(flag, 1, 4) == "tmp_", "前の臨時チームの仲間を同じ専用旗へ復元")
	assert(flag ~= "tmp_A", "他の試合の臨時Aとは混ぜない")
	assert(not service.flagOf(outsider), "部外者は同じ旗に参加させない")
	local kicked = false
	for _, t in rt.teleports do
		if table.find(t.players, "Outsider") and not t.accessCode then
			kicked = true
		end
	end
	assert(kicked, "部外者を通常ロビーへ戻す")
	local bridge = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.MatchBridge)
	local f = bridge.getFlag(flag)
	assert(f.readyAt and f.readyAt > rt.baseTime, "仲間の到着を30秒待つ")
	rt:run(32)
	assert(#rt.teleports == 1, "通常の試合開始条件を迂回しない")
	local profile = rt:invokeServer("LobbyRequest", a, "getState").profile
	assert(profile.room.kind == "party" and profile.room.teamName == "Teammates", "待合室名をプロフィールへ")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	bridge.updateFlag("OPPOSE", function()
		return {
			guildId = "OPPOSE",
			name = "Opponents",
			color = { 255, 155, 65 },
			members = { ["9901"] = { lobby = "elsewhere", name = "E1", at = rt.baseTime }, ["9902"] = { lobby = "elsewhere", name = "E2", at = rt.baseTime } },
			createdAt = rt.baseTime,
			boost = 0,
			boostUntil = 0,
			status = "recruiting",
			updatedAt = rt.baseTime,
			scope = "open",
		}
	end)
	rt:run(20)
	local departed = bridge.getPartyBattle("n_original")
	assert(departed and departed.guildId == flag, "本物のマッチ開始が待合室の次の戦場を記録")
	local destination = {
		privateServerId = departed.privateServerId,
		matchId = "next-match-check",
		accessCode = departed.accessCode,
		names = { [flag] = "Teammates" },
		updatedAt = rt.baseTime + rt.now,
		remainingSeconds = config.Match.DurationSeconds,
		totalPlayers = config.Server.MaxPlayers,
		flags = { [flag] = 2 },
		open = { [flag] = false },
	}
	bridge.publishBattle(destination)
	local teleportsBefore = #rt.teleports
	local late = rt:addPlayer("Late")
	rt:run(2)
	assert(#rt.teleports == teleportsBefore, "遅着も満員の戦場には転送しない")
	local matchmaker = rt.requireInstance(rt.game:GetService("ServerScriptService").Lobby.Matchmaker)
	local accepted, reason = matchmaker.resumeParty(late)
	assert(not accepted and reason == "join.full", "満員の理由を返す")
	destination.totalPlayers = 12
	destination.flags[flag] = 10
	bridge.publishBattle(destination)
	accepted, reason = matchmaker.resumeParty(late)
	assert(not accepted and reason == "join.flagFull", "元仲間でも臨時チーム定員は超えない")
	destination.flags[flag] = 2
	destination.remainingSeconds = config.Match.JoinCutoffSeconds - 1
	bridge.publishBattle(destination)
	accepted, reason = matchmaker.resumeParty(late)
	assert(not accepted and reason == "join.cutoff", "途中参加の締切を迂回しない")
	destination.remainingSeconds = config.Match.DurationSeconds
	bridge.publishBattle(destination)
	assert(matchmaker.resumeParty(late), "受入停止中の元チームにも許可済み仲間は復帰できる")
	local last = rt.teleports[#rt.teleports]
	assert(
		last and table.find(last.players, "Late") and last.placeId == 222 and last.accessCode == departed.accessCode,
		"出撃後の遅い到着でも同じ戦場へ追いつく"
	)
	fs.writeFile(file, serde.encode("json", { snapshot = rt.stores.snapshot(), psid = departed.privateServerId, gid = departed.guildId }))
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("✓ 仲間の待合室→同じ旗復元・到着待ち・部外者排除・通常開始条件 OK")
elseif phase == "follow" then
	local saved = serde.decode("json", fs.readFile(file))
	local rt = Runtime.new({ live = true, jobId = "next-battle", privateServerId = saved.psid, storeSnapshot = saved.snapshot })
	rt:mountProject("battle.project.json")
	local config = rt.requireInstance(rt.game:GetService("ReplicatedStorage").Shared.Config)
	config.LobbyPlaceId, config.BattlePlaceId = 111, 222
	rt:runServerScript("Battle")
	rt:run(1)
	rt:addPlayer("A")
	rt:addPlayer("B")
	rt:addPlayer("Outsider")
	local late = rt:addPlayer("Late")
	rt:run(2)
	assert(late:GetAttribute("GuildId") == saved.gid, "途中参加でも別の少人数チームに振り直さない")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("✓ 遅れて来た元の仲間が実戦場で同じチームへ復帰 OK")
elseif phase == "studio" then
	local rt = Runtime.new()
	rt:mountProject("battle.project.json")
	local shared = rt.game:GetService("ReplicatedStorage").Shared
	local config = rt.requireInstance(shared.Config)
	config.Match.CountdownSeconds, config.Match.DurationSeconds, config.Match.ResultSeconds, config.Match.RoomSecondsInTest = 0.2, 2, 0.1, 30
	rt:runServerScript("Battle")
	local a = rt:addPlayer("Practice")
	rt:run(1)
	assert(not rt:invokeServer("NextMatch", a).ok, "戦闘中は次試合へ進めない")
	rt:run(5)
	local guild = a:GetAttribute("GuildId")
	assert(not rt:invokeServer("NextMatch", a).ok, "廃止した戦場の次試合RPCは受け付けない")
	local match = rt.requireInstance(rt.game:GetService("ServerScriptService").Battle.MatchService)
	assert(match.restartFromLobby(), "統合ロビーの出撃経路からStudio再戦を開始")
	rt:run(0.5)
	assert(match.getPhase() ~= "rooms" and a:GetAttribute("GuildId") == guild, "Studio再戦を即開始しチームを保持")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("✓ Studioの次試合ボタン要求・戦闘中拒否・即再戦/チーム保持 OK")
else
	error("unknown phase")
end
