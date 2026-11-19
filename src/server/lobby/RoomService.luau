--!strict
-- ルーム（設計書 4.13・#122）：ギルドルームとプライベートルーム。戦闘はできない。定員はロビーと同じ50人。
-- 仕組み【仮決定】：ロビーのプレイスの予約サーバーを「ルーム」として使う（ロビーの画面・ギルドの窓・チャット・出撃がそのまま使える）。
--  ・ギルドルーム：ギルドのメンバーだけ。ギルドごとに予約サーバーの番号を1つ持ち、誰かがいる間は開いている
--  ・プライベートルーム：4桁のキーを知っている人。同じキーの部屋が開いていればそこに入り、なければ作る（作った人が追い出せる）
--  ・キーの入力は1人1分に5回まで（当て推量で知らない人の部屋に入りにくくする）
-- ルームのサーバーは起動時に MatchBridge.roomInfo で自分がどのルームかを知り、広場の代わりにルームの建物を建てる。

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)

local Common = game:GetService("ServerScriptService"):WaitForChild("Common")
local MatchBridge = require(Common.MatchBridge)
local PlayerStore = require(Common.PlayerStore)
local GuildStore = require(Common.GuildStore)
local Travel = require(Common.Travel)

local RoomService = {}

export type Result = { ok: boolean, message: any? }

local current: MatchBridge.Room? = nil -- このサーバーがルームなら、その情報
local attempts: { [number]: { number } } = {} -- キーの入力の時刻（1分に5回まで）
local MAX_TRIES, TRY_WINDOW = 5, 60
local recordCache: { guildId: string, at: number, value: { [string]: any } }? = nil

local bouncing: { [Player]: boolean } = {}
local function disconnectDenied(player: Player)
	if player.Parent and bouncing[player] then
		local data = PlayerStore.get(player)
		player:Kick(Locale.t("room.returnFailed", nil, Locale.preferredLanguage(data and data.settings and data.settings.language, player.LocaleId)))
	end
end
local function bounce(player: Player)
	bouncing[player] = true
	if not Travel.toLobby({ player }) then
		disconnectDenied(player)
	end
end

-- ルーム単位で1分に一度集計し、人数分のランキング取得を避ける。
function RoomService.guildRecord(): { [string]: any }?
	local room = current
	if not room or room.kind ~= "guild" or not room.guildId then
		return nil
	end
	if recordCache and recordCache.guildId == room.guildId and os.clock() - recordCache.at < 60 then
		return table.clone(recordCache.value)
	end
	local g = GuildStore.get(room.guildId, true)
	if not g or g.dissolved then
		return nil
	end
	local rank = GuildStore.rankOf(room.guildId)
	local value = { wins = g.stats.wins, captures = g.stats.captures, rank = rank }
	recordCache = { guildId = room.guildId, at = os.clock(), value = value }
	return table.clone(value)
end

local function fail(key: string, args: { [string]: any }?): Result
	return { ok = false, message = { key = key, args = args } }
end

-- このサーバーがルームか（ロビーの予約サーバーで、ルームの情報がある）。起動時に1回
function RoomService.detect(): MatchBridge.Room?
	if game.PrivateServerId == "" or RunService:IsStudio() then
		return nil
	end
	for _ = 1, 10 do
		local info = MatchBridge.roomInfo(game.PrivateServerId)
		if info then
			current = info
			return info
		end
		task.wait(1)
	end
	return nil
end

function RoomService.current(): MatchBridge.Room?
	return current
end

-- テスト用：このサーバーをルームにする
function RoomService.setCurrentForTest(room: MatchBridge.Room?)
	current = room
end

local function ttlOf(room: MatchBridge.Room): number
	return if room.kind == "guild" then MatchBridge.GUILD_ROOM_TTL else MatchBridge.PRIVATE_ROOM_TTL
end

local function reserve(): (string?, string?)
	local ok, code, psid = pcall(function()
		return TeleportService:ReserveServer(Config.LobbyPlaceId)
	end)
	if not ok then
		warn("[RoomService] ReserveServer 失敗:", code)
		return nil, nil
	end
	return code, psid
end

local function go(player: Player, room: MatchBridge.Room): Result
	if Config.LobbyPlaceId == 0 or RunService:IsStudio() then
		return fail("room.noTeleportInStudio")
	end
	local options = Instance.new("TeleportOptions")
	options.ReservedServerAccessCode = room.accessCode
	if not Travel.toPlace({ player }, Config.LobbyPlaceId, options) then
		return fail("room.failed")
	end
	return { ok = true, message = { key = "room.going" } }
end

-- そのギルドの現役メンバーなら、ギルドを返す。キャッシュ（最大30秒）にいなければ最新を読み直してから決める。
-- 別サーバーで承認された直後の人を、古いキャッシュで断らないため（11/7 Claude）。読めなかったときは loaded=false。
local function memberGuild(gid: string, userId: number): (any?, boolean)
	local function isMember(g: any): boolean
		return g ~= nil and not g.dissolved and g.members ~= nil and g.members[tostring(userId)] ~= nil
	end
	local g, loaded = GuildStore.read(gid)
	if loaded and isMember(g) then
		return g, true
	end
	g, loaded = GuildStore.read(gid, true)
	if not loaded then
		return nil, false
	end
	return if isMember(g) then g else nil, true
end

-- ギルドルームへ（選択中のギルドのメンバーだけ）
function RoomService.enterGuild(player: Player): Result
	local data = PlayerStore.get(player)
	local gid = data and data.guildId or ""
	if gid == "" or not data or not table.find(data.guildIds, gid) then
		return fail("room.needGuild")
	end
	local g, loaded = memberGuild(gid, player.UserId)
	if not loaded then
		return fail("common.network")
	end
	if not g then
		return fail("room.needGuild")
	end
	if current and current.kind == "guild" and current.guildId == gid then
		return fail("room.alreadyHere")
	end
	if Config.LobbyPlaceId == 0 or RunService:IsStudio() then
		return fail("room.noTeleportInStudio")
	end
	local key = "g_" .. gid
	local room = MatchBridge.getRoom(key)
	if not room then
		local code, psid = reserve()
		if not code or not psid then
			return fail("room.failed")
		end
		room = MatchBridge.claimRoom({
			kind = "guild",
			key = key,
			guildId = gid,
			accessCode = code,
			privateServerId = psid,
			createdAt = os.time(),
		}, MatchBridge.GUILD_ROOM_TTL)
	end
	if not room then
		return fail("room.failed")
	end
	return go(player, room)
end

-- キーの入力の回数の制限
local function allowTry(player: Player): boolean
	local now = os.clock()
	local list: { number } = attempts[player.UserId] or {}
	local kept: { number } = {}
	for _, t in list do
		if now - t < TRY_WINDOW then
			table.insert(kept, t)
		end
	end
	if #kept >= MAX_TRIES then
		attempts[player.UserId] = kept
		return false
	end
	table.insert(kept, now)
	attempts[player.UserId] = kept
	return true
end

function RoomService.validPin(pin: any): boolean
	return type(pin) == "string" and string.match(pin, "^%d%d%d%d$") ~= nil
end

-- プライベートルーム：同じキーの部屋が開いていれば入り、なければ作る
function RoomService.enterPrivate(player: Player, pin: any): Result
	-- 形の違うキーも1回と数える（当て推量の回数を減らす）
	if not allowTry(player) then
		return fail("room.tooManyTries")
	end
	if not RoomService.validPin(pin) then
		return fail("room.badPin")
	end
	if current and current.kind == "private" and current.pin == pin then
		return fail("room.alreadyHere")
	end
	if Config.LobbyPlaceId == 0 or RunService:IsStudio() then
		return fail("room.noTeleportInStudio")
	end
	local key = "p_" .. pin
	local room = MatchBridge.getRoom(key)
	if not room then
		local code, psid = reserve()
		if not code or not psid then
			return fail("room.failed")
		end
		room = MatchBridge.claimRoom({
			kind = "private",
			key = key,
			pin = pin,
			owner = player.UserId,
			accessCode = code,
			privateServerId = psid,
			createdAt = os.time(),
		}, MatchBridge.PRIVATE_ROOM_TTL)
	end
	if not room then
		return fail("room.failed")
	end
	if room.banned and room.banned[tostring(player.UserId)] then
		return fail("room.banned")
	end
	return go(player, room)
end

-- 作った人が、プライベートルームから人を追い出す（ロビーへ戻し、同じキーで入り直せないようにする）
function RoomService.kick(player: Player, targetUserId: any): Result
	local room = current
	if not room or room.kind ~= "private" or room.owner ~= player.UserId then
		return fail("room.notOwner")
	end
	if type(targetUserId) ~= "number" or targetUserId == player.UserId then
		return fail("common.failed")
	end
	local target = Players:GetPlayerByUserId(targetUserId)
	room.banned = room.banned or {}
	(room.banned :: any)[tostring(targetUserId)] = true
	task.spawn(MatchBridge.banFromRoom, room, targetUserId, ttlOf(room))
	if target then
		bounce(target)
	end
	return { ok = true, message = { key = "room.kicked" } }
end

-- ルームからロビー（ふつうのサーバー）へ戻る
function RoomService.leave(player: Player): Result
	if not current then
		return fail("room.notInRoom")
	end
	if not Travel.toLobby({ player }) then
		return fail("room.failed")
	end
	return { ok = true }
end

-- 画面に出すルームの情報（ルームにいないときは nil）
function RoomService.stateFor(player: Player): { [string]: any }?
	local room = current
	if not room then
		return nil
	end
	local members = {}
	for _, p in Players:GetPlayers() do
		if not bouncing[p] then
			table.insert(members, { userId = p.UserId, name = p.DisplayName })
		end
	end
	local name: string? = nil
	if room.kind == "guild" and room.guildId then
		local g = GuildStore.get(room.guildId)
		name = if g then g.name else nil
	end
	return {
		kind = room.kind,
		pin = if room.kind == "private" then room.pin else nil,
		guildName = name,
		teamName = if room.team then room.team.name else nil,
		guildRecord = RoomService.guildRecord(),
		isOwner = room.kind == "private" and room.owner == player.UserId,
		members = members,
	}
end

-- ルームのサーバーとして動く：入れない人を戻す・キーの期限を延ばす
function RoomService.start()
	local room = current
	if not room then
		return
	end
	Travel.Failed:Connect(function(player: Player, placeId: number)
		if placeId == Config.LobbyPlaceId then
			disconnectDenied(player)
		end
	end)
	local check: (Player) -> ()
	function check(player: Player)
		local r = current
		if not r or bouncing[player] then
			return
		end
		if r.kind == "party" and (not r.allowed or not r.allowed[tostring(player.UserId)]) then
			bounce(player)
			return
		end
		if r.banned and r.banned[tostring(player.UserId)] then
			bounce(player)
			return
		end
		if r.kind == "guild" then
			-- 読み込みを待ってから、メンバーでなければロビーへ戻す
			for _ = 1, 20 do
				if PlayerStore.get(player) or not player.Parent then
					break
				end
				task.wait(0.5)
			end
			local data = PlayerStore.get(player)
			local gid = r.guildId or ""
			if not player.Parent or bouncing[player] then
				return
			end
			if not data or not table.find(data.guildIds, gid) then
				bounce(player)
				return
			end
			local g, loaded = memberGuild(gid, player.UserId)
			if not loaded then
				-- ギルドを読めないだけで正規メンバーを追い出さない。少し待って確かめ直す。
				task.delay(Config.Lobby.GuildRoomRecheckSeconds, check, player)
				return
			end
			if not g and player.Parent and not bouncing[player] then
				bounce(player)
			end
		end
	end
	Players.PlayerAdded:Connect(check)
	PlayerStore.Changed:Connect(function(player: Player)
		task.spawn(check, player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		bouncing[player] = nil
	end)
	for _, p in Players:GetPlayers() do
		task.spawn(check, p)
	end
	task.spawn(function()
		while true do
			if #Players:GetPlayers() > 0 then
				MatchBridge.refreshRoom(room, ttlOf(room))
				local record = RoomService.guildRecord()
				if record then
					require(script.Parent.LobbyWorld).setRoomRecord(record)
				end
			end
			task.wait(60)
		end
	end)
end

return RoomService
