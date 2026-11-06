-- 出撃と部屋の選び方（設計書 4.11・#103）
--   lune run tests/sim_sortie.luau lobby  … 主ギルドがいる戦場へ出撃する／無所属は部屋と参加先（臨時ギルドA〜E・受け入れのギルド）を選ぶ
--   lune run tests/sim_sortie.luau battle … 参加先を選んだ野良は、戦場でもその参加先（臨時ギルド）に入る
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")

local phase = process.args[1] or "lobby"
local LOBBY_PLACE, BATTLE_PLACE = 111, 222

local function setPlaces(rt)
	local Config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
	Config.LobbyPlaceId = LOBBY_PLACE
	Config.BattlePlaceId = BATTLE_PLACE
	return Config
end

if phase == "lobby" then
	local rt = Runtime.new({ live = true, jobId = "lobby-sortie" })
	rt:mountProject("lobby.project.json")
	setPlaces(rt)
	rt:runServerScript("Lobby")
	rt:run(1)
	local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
	local MatchBridge = rt.requireInstance(common:FindFirstChild("MatchBridge"))
	local member, solo, other = rt:addPlayer("Member"), rt:addPlayer("Solo"), rt:addPlayer("Other")
	local solo2 = rt:addPlayer("Solo2")
	rt:run(2)
	local function req(p, action, payload)
		rt:run(2.1)
		return rt:invokeServer("LobbyRequest", p, action, payload) or { ok = false }
	end
	local function keyOf(r)
		local m = r and r.message
		return if type(m) == "table" then m.key else m
	end
	for _, p in { member, solo, other, solo2 } do
		assert(req(p, "chooseStarter", "warrior").ok, "starter")
	end
	assert(req(member, "createGuild", { name = "出撃検証団", color = 1 }).ok, "guild")
	local gid = req(member, "getState").profile.guildId
	assert(req(other, "createGuild", { name = "身内だけ団", color = 2 }).ok, "members-only guild")
	local otherId = req(other, "getState").profile.guildId

	-- 進行中の戦場：主ギルド（出撃検証団）が 3 人、身内だけ団（野良を受け入れない）が 2 人、臨時ギルドA が 10 人（満員）
	local function publish(total)
		MatchBridge.publishBattle({
			privateServerId = "psid-sortie",
			matchId = "m-sortie",
			accessCode = "code-sortie",
			remainingSeconds = 900,
			totalPlayers = total,
			flags = { [gid] = 3, [otherId] = 2, tmp_A = 10 },
			names = { [gid] = "出撃検証団", [otherId] = "身内だけ団", tmp_A = "A" },
			open = { [gid] = true, [otherId] = false, tmp_A = true },
			updatedAt = os.time(),
		})
	end
	publish(15)
	rt:run(4) -- ロビーが戦場の一覧を読み直す

	-- 主ギルドがいる戦場へ出撃
	local before = #rt.teleports
	local r = req(member, "sortie")
	assert(r.ok and keyOf(r) == "sortie.joining", `a guild member sorties into the battle with the main guild ({keyOf(r)})`)
	assert(#rt.teleports == before + 1 and rt.teleports[#rt.teleports].accessCode == "code-sortie", "the member is sent to that battle")

	-- 無所属は部屋と参加先を選ぶ
	assert(keyOf(req(solo, "sortie")) == "sortie.chooseRoom", "a solo player is asked to choose a room and a side")
	local board = req(solo, "getState").board
	local targets = board.battles[1].targets
	local seen = {}
	for _, t in targets do
		seen[t.id] = t
	end
	assert(seen[gid] and seen[gid].canJoin, "a guild that accepts solo players is a choice")
	assert(seen[otherId] == nil, "a guild that does not accept solo players is not listed")
	assert(seen.tmp_A and not seen.tmp_A.canJoin, "a full temporary guild cannot be joined")
	assert(seen.tmp_B and seen.tmp_B.canJoin, "an empty temporary guild can be started")
	assert(
		keyOf(req(solo, "joinBattleAs", { id = "psid-sortie", target = otherId })) == "join.membersOnly",
		"a guild that does not accept solo players refuses"
	)
	assert(keyOf(req(solo, "joinBattleAs", { id = "psid-sortie", target = "tmp_A" })) == "join.flagFull", "a full temporary guild is refused")
	before = #rt.teleports
	assert(req(solo, "joinBattleAs", { id = "psid-sortie", target = "tmp_B" }).ok, "a solo player joins Temporary Guild B")
	assert(#rt.teleports == before + 1, "the solo player is sent to the battle")
	local ticket = MatchBridge.takeTicket(solo.UserId)
	assert(ticket and ticket.guildId == "tmp_B" and ticket.chosen and ticket.mercenary, "the ticket carries the chosen side")

	-- 40人を超えた部屋では、新しい臨時ギルドは作れない（すでにある臨時ギルドには入れる）
	publish(41)
	rt:run(4)
	local overKey = keyOf(req(solo2, "joinBattleAs", { id = "psid-sortie", target = "tmp_C" }))
	assert(overKey == "join.newTeamClosed", `no new temporary guild over 40 players ({overKey})`)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("✓ 出撃と部屋の選び方：ロビー OK")
elseif phase == "battle" then
	local rt = Runtime.new({ live = true, jobId = "battle-sortie", privateServerId = "psid-sortie-b" })
	rt:mountProject("battle.project.json")
	setPlaces(rt)
	local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
	local MatchBridge = rt.requireInstance(common:FindFirstChild("MatchBridge"))
	MatchBridge.setMatch("psid-sortie-b", {
		matchId = "m-b",
		accessCode = "code-b",
		seed = 7,
		createdAt = os.time(),
		flags = { G1 = { name = "先行団", color = { 200, 60, 60 }, open = true } },
		members = {},
		mercenaries = {},
	})
	rt:runServerScript("Battle")
	rt:run(1)
	-- 正規ギルドメンバー（MemberA）と、そのギルドを受け入れ先に選んだ傭兵（MercB）、臨時ギルドCを選んだ野良（SoloC）
	local memberA = rt:addPlayer("MemberA", function(p)
		MatchBridge.setTicket(p.UserId, {
			privateServerId = "psid-sortie-b",
			guildId = "G1",
			guildName = "先行団",
			color = { 200, 60, 60 },
			mercenary = false,
			chosen = true,
			temporary = false,
			open = true,
		})
	end)
	local mercB = rt:addPlayer("MercB", function(p)
		MatchBridge.setTicket(p.UserId, {
			privateServerId = "psid-sortie-b",
			guildId = "G1",
			guildName = "先行団",
			color = { 200, 60, 60 },
			mercenary = true,
			chosen = true,
			temporary = false,
			open = true,
		})
	end)
	local soloId = 0
	local solo = rt:addPlayer("SoloC", function(p)
		soloId = p.UserId
		MatchBridge.setTicket(p.UserId, {
			privateServerId = "psid-sortie-b",
			guildId = "tmp_C",
			guildName = "C",
			color = { 90, 200, 120 },
			mercenary = true,
			chosen = true,
			temporary = true,
			open = true,
		})
	end)
	rt:run(5)
	assert(soloId > 0, "player joined")
	assert(memberA:GetAttribute("GuildId") == "G1", "正規メンバーは主ギルドG1に入る")
	assert(mercB:GetAttribute("GuildId") == "G1", "受け入れギルドG1を選んだ傭兵も同じG1チームに入る（#363⑦）")
	assert(memberA.Team == mercB.Team and memberA.Team ~= solo.Team, "正規メンバーと傭兵は同じTeamになり、臨時ギルドとは別Team")
	assert(solo:GetAttribute("GuildId") == "tmp_C", `the solo player is in the chosen Temporary Guild C ({solo:GetAttribute("GuildId")})`)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("✓ 出撃と部屋の選び方：戦場（正規メンバー・傭兵合流・臨時ギルド） OK")
end
