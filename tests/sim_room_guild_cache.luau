--!strict
-- ギルドルームのサーバー（#363⑥）：ギルドのキャッシュ（最大30秒）と読み込み失敗で、正規メンバーを追い出さない。
--  ① ルームのサーバーがBのいないギルドをキャッシュしたあと、別サーバーでBが承認され、すぐ入ってきても戻さない
--  ② ギルドを読めない間は、正規メンバーを追い出さない（読めるようになったら確かめ直し、非メンバーだけ戻す）
--  （11/7 Claude。d3aeac2 で、ギルドルームでもギルドの名簿を見るようになったため）
--   lune run tests/sim_room_guild_cache.luau lobby|stale|outage（順に。中身は build/sim_room_guild_cache.json で受け渡す）
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")
local phase = process.args[1] or "lobby"
local FILE = "build/sim_room_guild_cache.json"
local LOBBY_PLACE, BATTLE_PLACE = 111, 222

local function setPlaces(rt)
	local Config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
	Config.LobbyPlaceId = LOBBY_PLACE
	Config.BattlePlaceId = BATTLE_PLACE
end

if phase == "lobby" then
	-- ロビー：Aがギルドを作り、Bを承認する。A・B・Cがルームへ向かう（保存を離す）
	local lobby = Runtime.new({ live = true, jobId = "lobby-room-cache" })
	lobby:mountProject("lobby.project.json")
	setPlaces(lobby)
	lobby:runServerScript("Lobby")
	lobby:run(1)
	local a, b, c = lobby:addPlayer("A"), lobby:addPlayer("B"), lobby:addPlayer("C")
	lobby:run(2)
	local function req(p, action, payload)
		lobby:run(2.1)
		return lobby:invokeServer("LobbyRequest", p, action, payload) or { ok = false }
	end
	for _, p in { a, b, c } do
		assert(req(p, "chooseStarter", "warrior").ok, "職業を選ぶ")
	end
	assert(req(a, "createGuild", { name = "キャッシュ検証団", color = 2 }).ok, "ギルドを作る")
	local gid = req(a, "getState").profile.guildId
	assert(req(b, "joinGuild", gid).ok, "B が申請")
	assert(req(a, "decideRequest", { userId = b.UserId, accept = true, guildId = gid }).ok, "A が承認")
	assert(req(a, "guildRoom").ok, "A がギルドルームへ")
	lobby:run(3)
	assert(req(b, "guildRoom").ok, "B もギルドルームへ")
	lobby:run(3)
	assert(req(c, "privateRoom", { pin = "5555" }).ok, "C は別の部屋へ（保存を離すため）")
	lobby:run(3)
	assert(#lobby.errors == 0, table.concat(lobby.errors, "\n"))
	local snap = lobby.stores.snapshot()
	local entry = snap.memory["Rooms_v1"] and snap.memory["Rooms_v1"]["g_" .. gid]
	local roomInfo = entry and (entry.value or entry)
	local psid = roomInfo and roomInfo.privateServerId
	assert(psid, "ギルドルームの予約サーバーがある")
	fs.writeDir("build")
	fs.writeFile(FILE, serde.encode("json", { snapshot = snap, psid = psid, gid = gid, a = a.UserId, b = b.UserId, c = c.UserId }))
	print("✓ ギルドルームのキャッシュ検査：準備 OK")
end

local function bouncedNames(rt): { [string]: boolean }
	local names = {}
	for _, t in rt.teleports do
		if t.placeId == LOBBY_PLACE and not t.accessCode then
			for _, n in t.players do
				names[n] = true
			end
		end
	end
	return names
end

local saved = if phase ~= "lobby" then serde.decode("json", fs.readFile(FILE)) else nil
local snap = saved and saved.snapshot
local psid = saved and saved.psid
local gid = saved and saved.gid
-- 模擬環境は追加した順にUserIdを振るので、ロビーと同じUserIdを明示する
local function join(rt, name: string)
	return rt:addPlayer(name, function(player)
		player.UserId = saved[string.lower(name)]
	end)
end

-- ① 古いキャッシュ
if phase == "stale" then
	local room = Runtime.new({ live = true, jobId = "room-cache-1", privateServerId = psid, storeSnapshot = snap })
	room:mountProject("lobby.project.json")
	setPlaces(room)
	local guildKey = "g_" .. gid
	local bKey = tostring(saved.b)
	-- ルームのサーバーが起動した時点では、Bはまだ承認されていない（承認は別サーバーで、このあと）
	local bMember = room.stores.data.Guilds_v1[guildKey].members[bKey]
	room.stores.data.Guilds_v1[guildKey].members[bKey] = nil
	room.stores.data.Guilds_v1[guildKey].memberCount -= 1
	room:runServerScript("Lobby")
	room:run(2)
	local ra = join(room, "A")
	room:run(5)
	assert(not bouncedNames(room).A, "A は正規メンバー")
	-- 別サーバーで承認された（保存先にはBがいる。ルームのサーバーのキャッシュは古いまま）
	room.stores.data.Guilds_v1[guildKey].members[bKey] = bMember
	room.stores.data.Guilds_v1[guildKey].memberCount += 1
	room:run(3)
	local rb = join(room, "B")
	room:run(5)
	assert(not bouncedNames(room).B, "承認直後に入ったBを、古いキャッシュで戻さない")
	assert(rb.Parent ~= nil and ra.Parent ~= nil, "A・Bとも部屋にいる")
	join(room, "C")
	room:run(5)
	assert(bouncedNames(room).C, "メンバーでないCは今までどおり戻す")
	assert(#room.errors == 0, table.concat(room.errors, "\n"))
	print("✓ ギルドルーム：承認直後の人を古いキャッシュで戻さない OK")
end

-- ② 読み込みの失敗
if phase == "outage" then
	local room = Runtime.new({ live = true, jobId = "room-cache-2", privateServerId = psid, storeSnapshot = snap })
	room:mountProject("lobby.project.json")
	setPlaces(room)
	local failing = false
	local getStore = room.services.DataStoreService.GetDataStore
	room.services.DataStoreService.GetDataStore = function(service, name)
		local handle = getStore(service, name)
		if name == "Guilds_v1" then
			local rawGet = handle.GetAsync
			function handle.GetAsync(self, ...)
				if failing then
					error("simulated DataStore outage")
				end
				return rawGet(self, ...)
			end
		end
		return handle
	end
	room:runServerScript("Lobby")
	room:run(2)
	assert(room.workspace.Lobby:GetAttribute("RoomKind") == "guild", "ギルドの大広間を建てる")
	-- 起動後、キャッシュ（30秒）が古くなってから読み込みが失敗し始める
	room:run(35)
	failing = true
	local ra = join(room, "A")
	join(room, "C")
	room:run(15)
	assert(not bouncedNames(room).A and ra.Parent ~= nil, "ギルドを読めない間も、正規メンバーAを追い出さない")
	assert(bouncedNames(room).C, "プロフィールにギルドがないCは、読めなくても戻す")
	failing = false
	local rb = join(room, "B")
	room:run(25)
	assert(not bouncedNames(room).A and ra.Parent ~= nil, "読めるようになって確かめ直しても、Aは残る")
	assert(not bouncedNames(room).B and rb.Parent ~= nil, "Bも残る")
	assert(#room.errors == 0, table.concat(room.errors, "\n"))
	print("✓ ギルドルーム：読み込み失敗で正規メンバーを追い出さない OK")
end
