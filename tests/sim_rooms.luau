-- ルーム（設計書 4.13・#122）：ギルドルーム・プライベートルーム
--  ① ロビー：ギルドルームは同じギルドの人が同じ予約サーバーへ。無所属は入れない
--  ② ロビー：プライベートルームは4桁のキー。同じキーなら同じ部屋。キーの入力は1分に5回まで
--  ③ ルームのサーバー：自分がどのルームかを知って建物を建てる。作った人だけが追い出せる。追い出された人は同じキーで入れない
--  ④ ギルドルームのサーバー：メンバーでない人はロビーへ戻される
--   lune run tests/sim_rooms.luau lobby|private|lobby2|guild（順に。中身は build/sim_rooms.json で受け渡す）
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")
local phase = process.args[1] or "lobby"
local FILE = "build/sim_rooms.json"
local function save(snap, extra)
	fs.writeDir("build")
	fs.writeFile(FILE, serde.encode("json", { snapshot = snap, extra = extra }))
end
local function load()
	return serde.decode("json", fs.readFile(FILE))
end

local LOBBY_PLACE, BATTLE_PLACE = 111, 222

local function setPlaces(rt)
	local Config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
	Config.LobbyPlaceId = LOBBY_PLACE
	Config.BattlePlaceId = BATTLE_PLACE
end

local function keyOf(r)
	local m = r and r.message
	return if type(m) == "table" then m.key else m
end

if phase == "lobby" then
	-- ① ② ロビー
	local rt = Runtime.new({ live = true, jobId = "lobby-rooms" })
	rt:mountProject("lobby.project.json")
	setPlaces(rt)
	rt:runServerScript("Lobby")
	rt:run(1)
	local a, b, c, d, e = rt:addPlayer("A"), rt:addPlayer("B"), rt:addPlayer("C"), rt:addPlayer("D"), rt:addPlayer("E")
	rt:run(2)
	local function req(p, action, payload)
		rt:run(2.1)
		return rt:invokeServer("LobbyRequest", p, action, payload) or { ok = false }
	end
	for _, p in { a, b, c, d, e } do
		assert(req(p, "chooseStarter", "warrior").ok, "職業を選ぶ")
	end
	assert(req(a, "createGuild", { name = "ルーム検証団", color = 2 }).ok, "ギルドを作る")
	local gid = req(a, "getState").profile.guildId
	assert(req(b, "joinGuild", gid).ok, "B が申請")
	assert(req(a, "decideRequest", { userId = b.UserId, accept = true, guildId = gid }).ok, "A が承認")

	local function lastTeleport(name)
		for i = #rt.teleports, 1, -1 do
			local t = rt.teleports[i]
			if table.find(t.players, name) then
				return t
			end
		end
		return nil
	end

	assert(keyOf(req(c, "guildRoom")) == "room.needGuild", "無所属はギルドルームに入れない")
	-- 別サーバー等でギルドが解散されたりメンバーから外れた直後（自身のプロフィール同期前）でも、ギルドルーム入室を拒否する（#363⑥）
	rt.stores.data.Guilds_v1["g_" .. gid].dissolved = true
	rt:require(rt.server, rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("GuildStore")).get(gid, true)
	assert(keyOf(req(a, "guildRoom")) == "room.needGuild", "解散済みギルドはプロフィール同期前でもギルドルームへ入れない")
	rt.stores.data.Guilds_v1["g_" .. gid].dissolved = nil
	rt:require(rt.server, rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("GuildStore")).get(gid, true)
	assert(req(a, "guildRoom").ok, "A がギルドルームへ")
	local ta = lastTeleport("A")
	assert(ta and ta.placeId == LOBBY_PLACE and ta.accessCode, "ロビーのプレイスの予約サーバーへ送る")
	rt:run(3)
	assert(req(b, "guildRoom").ok, "B もギルドルームへ")
	local tb = lastTeleport("B")
	assert(tb and tb.accessCode == ta.accessCode, "同じギルドは同じルーム")

	assert(keyOf(req(c, "privateRoom", { pin = "12a4" })) == "room.badPin", "キーは4桁の数字")
	assert(req(c, "privateRoom", { pin = "4321" }).ok, "C がプライベートルームを作る")
	local tc = lastTeleport("C")
	assert(tc and tc.accessCode and tc.accessCode ~= ta.accessCode, "プライベートルームは別の部屋")
	rt:run(3)
	assert(req(d, "privateRoom", { pin = "4321" }).ok, "D が同じキーで入る")
	assert(lastTeleport("D").accessCode == tc.accessCode, "同じキーなら同じ部屋")
	-- キーの入力は1分に5回まで（6回目は断る）
	local results = {}
	for i = 1, 6 do
		table.insert(results, keyOf(req(e, "privateRoom", { pin = "12" .. i })))
		rt:run(1)
	end
	assert(results[5] == "room.badPin" and results[6] == "room.tooManyTries", `キーの入力は1分に5回まで（{results[5]}, {results[6]}）`)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	local snap = rt.stores.snapshot()
	local function psidOf(key)
		local entry = snap.memory["Rooms_v1"] and snap.memory["Rooms_v1"][key]
		local v = entry and (entry.value or entry)
		return v and v.privateServerId
	end
	local privatePsid = psidOf("p_4321")
	local guildPsid = psidOf("g_" .. gid)
	assert(privatePsid and guildPsid, "ルームの情報が MemoryStore に残る")
	save(snap, { privatePsid = privatePsid, guildPsid = guildPsid })
	print("✓ ルーム：ロビー OK")
end

-- ③ プライベートルームのサーバー（同じ順で入るので UserId がそろう）
if phase == "private" then
	local saved = load()
	local snap, privatePsid = saved.snapshot, saved.extra.privatePsid
	local room = Runtime.new({ live = true, jobId = "room-private", privateServerId = privatePsid, storeSnapshot = snap })
	room:mountProject("lobby.project.json")
	setPlaces(room)
	room:runServerScript("Lobby")
	room:run(2)
	assert(room.workspace.Lobby:GetAttribute("RoomKind") == "private", "プライベートルームの建物を建てる")
	assert(room.workspace.Lobby:FindFirstChild("ConversationSpace") and room.workspace.Lobby:FindFirstChild("Carpet"), "酒場のカウンターがある")
	assert(room.workspace.Lobby:FindFirstChild("Practice") == nil, "ルームに練習場はない")
	local ra, rb, rc, rd = room:addPlayer("A"), room:addPlayer("B"), room:addPlayer("C"), room:addPlayer("D")
	room:run(3)
	local function rreq(p, action, payload)
		room:run(2.1)
		return room:invokeServer("LobbyRequest", p, action, payload) or { ok = false }
	end
	local st = rreq(rc, "getState").profile.room
	assert(st and st.kind == "private" and st.pin == "4321" and st.isOwner, "作った人に、ルームの情報と追い出しの権限")
	assert(rreq(rd, "getState").profile.room.isOwner == false, "ほかの人は追い出せない")
	assert(keyOf(rreq(rd, "roomKick", { userId = rb.UserId })) == "room.notOwner", "作った人以外は追い出せない")
	assert(rreq(rc, "roomKick", { userId = rd.UserId }).ok, "作った人が D を追い出す")
	local afterKick = rreq(rc, "getState").profile.room
	assert(afterKick and #afterKick.members == 3, "追い出し直後（移動完了前）でもルーム在室者一覧から即座に除外される")
	local sent = false
	for _, t in room.teleports do
		if t.placeId == LOBBY_PLACE and table.find(t.players, "D") and not t.accessCode then
			sent = true
		end
	end
	assert(sent, "追い出された人はロビーへ戻る")
	room.services.TeleportService.TeleportInitFailed:Fire(rd, require("@lune/roblox").Enum.TeleportResult.Unauthorized, "test denied", LOBBY_PLACE, nil)
	room:run(2)
	assert(rd.Parent == nil, "private-room eviction must disconnect after failed return")
	assert(rc.Parent ~= nil, "room owner must stay connected")

	room:run(2)
	assert(#room.errors == 0, table.concat(room.errors, "\n"))
	-- 全員が抜けてから保存する（次の段で、同じ人のデータのロックが残らないように）
	-- The mock Kick only clears Parent; explicitly fire PlayerRemoving as Roblox does.
	for _, p in { ra, rb, rc, rd } do
		room:removePlayer(p)
	end
	room:run(5)
	save(room.stores.snapshot(), saved.extra)
	print("✓ ルーム：プライベートルーム OK")
end

-- 追い出された D は同じキーで入れないが、追い出されていない B は入れ、D も別のキーなら入れる
if phase == "lobby2" then
	local snap = load().snapshot
	local lobby2 = Runtime.new({ live = true, jobId = "lobby-rooms-2", storeSnapshot = snap })
	lobby2:mountProject("lobby.project.json")
	setPlaces(lobby2)
	lobby2:runServerScript("Lobby")
	lobby2:run(1)
	local _a2, b2, _c2, d2 = lobby2:addPlayer("A"), lobby2:addPlayer("B"), lobby2:addPlayer("C"), lobby2:addPlayer("D")
	lobby2:run(3)
	lobby2:run(2.1)
	local r = lobby2:invokeServer("LobbyRequest", d2, "privateRoom", { pin = "4321" })
	assert(keyOf(r) == "room.banned", `追い出された人は同じキーで入れない（{keyOf(r)}）`)
	lobby2:run(2.1)
	local rb = lobby2:invokeServer("LobbyRequest", b2, "privateRoom", { pin = "4321" })
	assert(rb and rb.ok, "追い出されていない人は同じキーのプライベートルームに入れる")
	lobby2:run(2.1)
	local rdOther = lobby2:invokeServer("LobbyRequest", d2, "privateRoom", { pin = "9876" })
	assert(rdOther and rdOther.ok, "追い出された人も別のキーのプライベートルームなら入れる")
	assert(#lobby2.errors == 0, table.concat(lobby2.errors, "\n"))
	print("✓ ルーム：追い出された人・別キー・未追放者の確認 OK")
end

-- ④ ギルドルームのサーバー：メンバーでない C はロビーへ戻され、在室中にギルドから追放された B もロビーへ戻される
if phase == "guild" then
	local saved = load()
	local snap, guildPsid = saved.snapshot, saved.extra.guildPsid
	local room = Runtime.new({ live = true, jobId = "room-guild", privateServerId = guildPsid, storeSnapshot = snap })
	room:mountProject("lobby.project.json")
	setPlaces(room)
	room:runServerScript("Lobby")
	room:run(2)
	assert(room.workspace.Lobby:GetAttribute("RoomKind") == "guild", "ギルドの大広間を建てる")
	assert(room.workspace.Lobby:FindFirstChild("CoffeeTable", true) or room.workspace.Lobby:FindFirstChild("Table", true), "長い食卓がある")
	local ra, rb, _rc = room:addPlayer("A"), room:addPlayer("B"), room:addPlayer("C")
	room:run(5)
	local bounced, keptA, keptB = false, true, true
	for _, t in room.teleports do
		if table.find(t.players, "C") then
			bounced = true
		end
		if table.find(t.players, "A") then
			keptA = false
		end
		if table.find(t.players, "B") then
			keptB = false
		end
	end
	assert(bounced, "メンバーでない人はロビーへ戻す")
	assert(keptA and keptB, "メンバーA・Bは残る")
	-- ギルドルーム在室中にマスターAがメンバーBをギルドから追放すると、Bもロビーへ戻される（#363⑥）
	room:run(2.1)
	local gid = room:invokeServer("LobbyRequest", ra, "getState").profile.guildId
	local kickRes = room:invokeServer("LobbyRequest", ra, "manageMember", { guildId = gid, action = "kick", userId = rb.UserId })
	assert(kickRes and kickRes.ok, "ギルドルーム内でマスターAがBをギルドから追放")
	room:run(2)
	local bouncedB = false
	for _, t in room.teleports do
		if table.find(t.players, "B") and t.placeId == LOBBY_PLACE and not t.accessCode then
			bouncedB = true
		end
	end
	assert(bouncedB, "ギルドルーム在室中にギルドを追放されたメンバーBは一般ロビーへ戻される")
	-- 移動開始後の失敗でも、部屋の権限を失った人を在室させ続けない。
	room.services.TeleportService.TeleportInitFailed:Fire(rb, require("@lune/roblox").Enum.TeleportResult.Unauthorized, "test denied", LOBBY_PLACE, nil)
	room:run(2)
	assert(rb.Parent == nil, "追放後の移動が失敗した人はルームから切断する")
	assert(ra.Parent ~= nil, "移動失敗で正規メンバーを切断しない")
	local travel = room.requireInstance(room.game.ServerScriptService.Common.Travel)
	travel.toLobby = function()
		return false
	end
	local outsider = room:addPlayer("DeniedArrival")
	room:run(5)
	assert(outsider.Parent == nil, "入室拒否直後の移動失敗でも部屋から切断する")
	assert(#room.errors == 0, table.concat(room.errors, "\n"))
	print("✓ ルーム（ギルドルーム・プライベートルーム）のテスト OK")
end
