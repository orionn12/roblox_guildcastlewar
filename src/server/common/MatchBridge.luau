--!strict
-- ロビー間・ロビーと戦場の情報の受け渡し（MemoryStoreService）。設計書 7。
--  Flags     : 募集中のフラッグ（ギルドID → 参加者）。すべてのロビーで共有
--  Control   : 開始のカウントダウンと、開始を決めるロック
--  MatchInfo : 戦場サーバー（PrivateServerId）→ 対戦情報。テレポートデータでは渡さない
--  Battles   : 進行中の大戦の状況（戦場サーバーが定期的に書く）
--  Tickets   : 途中参加の参加券（ユーザーID → 戦場）
-- Studio で使えないときはメモリ上の代わりで動く。

local MemoryStoreService = game:GetService("MemoryStoreService")
local RunService = game:GetService("RunService")

local Config = require(game.ReplicatedStorage.Shared.Config)
local AutoMatch = require(game.ReplicatedStorage.Shared.AutoMatch)
local Corps = require(game.ReplicatedStorage.Shared.CorpsRules)
local MatchBridge = {}

export type Member = { lobby: string, name: string, at: number, merc: boolean? }

export type Flag = {
	guildId: string,
	name: string,
	color: { number },
	members: { [string]: Member },
	createdAt: number,
	boost: number, -- 使っていない（旧版の重ねがけの名残）
	boostUntil: number, -- 募集効果が出ている期限
	recruitCdUntil: number?, -- ギルドの募集クールタイム（設計書 4.12）
	recruitQueue: { [string]: number }?, -- 募集クールタイム中に使われた募集（userId → 効果の期限）
	level: number?, -- ギルドレベル（掲示板に称号とレベルを出す）
	temporary: boolean?, -- ギルド未所属の臨時フラッグ（name は持ち主の表示名）
	scope: string?, -- 参加範囲 "open"（傭兵も可）| "members"
	status: "recruiting" | "allocating" | "launching",
	allocateUntil: number?,
	accessCode: string?,
	privateServerId: string?,
	updatedAt: number,
	readyAt: number?, -- 次試合の仲間の到着を短時間待つ。
	partyKeys: { [string]: boolean }?,
}

export type MatchInfo = {
	initialOwner: string?,
	debugOwner: number?,
	debugServerId: string?,
	debugBots: number?,
	matchId: string,
	accessCode: string,
	seed: number,
	createdAt: number,
	flags: { [string]: { name: string, color: { number }, temporary: boolean?, open: boolean? } },
	members: { [string]: string }, -- userId → guildId
	mercenaries: { [string]: boolean },
}

export type Battle = {
	privateServerId: string,
	matchId: string,
	accessCode: string,
	remainingSeconds: number,
	totalPlayers: number,
	flags: { [string]: number },
	names: { [string]: string },
	open: { [string]: boolean }?, -- 傭兵を受け入れるフラッグ
	owner: string?,
	updatedAt: number,
	createdAt: number?,
	autoClosed: boolean?,
	present: { [string]: boolean }?,
	pending: { [string]: { guildId: string, at: number, replaces: string?, open: boolean? } }?,
}

export type Ticket = {
	privateServerId: string,
	guildId: string,
	guildName: string,
	color: { number },
	mercenary: boolean,
	automatic: boolean?, -- Re-evaluate allocation against actual battle occupants on arrival.
	chosen: boolean?, -- 傭兵が参加先を選んだ（設計書 4.11）。戦場側で、その参加先に入れる
	temporary: boolean?,
	open: boolean?,
	requeue: boolean?, -- 前のチームの名簿を検証済み。元の傭兵扱いは保持。
	inviterId: number?, -- サーバーで検証した友達の招待。合流先でも本人の在席を確認。
}

-- メモリ上の代わり（SortedMap と同じ使い方の一部だけ）
local FakeMap = {}
FakeMap.__index = FakeMap
function FakeMap.new()
	return setmetatable({ data = {} :: { [string]: { value: any, expires: number } } }, FakeMap)
end
function FakeMap:GetAsync(k: string)
	local e = self.data[k]
	if e and e.expires > os.clock() then
		return e.value
	end
	return nil
end
function FakeMap:SetAsync(k: string, v: any, ttl: number)
	self.data[k] = { value = v, expires = os.clock() + ttl }
	return true
end
function FakeMap:UpdateAsync(k: string, fn: (any) -> any, ttl: number)
	local v = fn(self:GetAsync(k))
	if v ~= nil then
		self:SetAsync(k, v, ttl)
	end
	return v
end
function FakeMap:RemoveAsync(k: string)
	self.data[k] = nil
end
function FakeMap:GetRangeAsync(direction: any, count: number, lower: any?, upper: any?)
	assert(not lower or lower.sortKey == nil, "FakeMap only stores entries without sort keys")
	assert(not upper or upper.sortKey == nil, "FakeMap only stores entries without sort keys")
	local list = {}
	for k, e in self.data do
		if e.expires > os.clock() and (not lower or not lower.key or k > lower.key) and (not upper or not upper.key or k < upper.key) then
			table.insert(list, { key = k, value = e.value })
		end
	end
	table.sort(list, function(a, b)
		return if direction == Enum.SortDirection.Descending then a.key > b.key else a.key < b.key
	end)
	while #list > count do
		table.remove(list)
	end
	return list
end

local maps: { [string]: any } = {}
local fake = false

local function map(name: string): any
	if maps[name] then
		return maps[name]
	end
	if not fake then
		local ok, m = pcall(function()
			return MemoryStoreService:GetSortedMap(name)
		end)
		if ok then
			maps[name] = m
			return m
		end
	end
	maps[name] = FakeMap.new()
	return maps[name]
end

-- 失敗したら Studio ではメモリ上の代わりに切り替える
local function call<T>(name: string, fn: (any) -> T): (boolean, T?)
	local ok, result = pcall(fn, map(name))
	if ok then
		return true, result
	end
	if RunService:IsStudio() and not fake then
		warn("[MatchBridge] MemoryStore が使えないため、メモリ上の代わりで動きます:", result)
		fake = true
		table.clear(maps)
		local ok2, result2 = pcall(fn, map(name))
		return ok2, if ok2 then result2 else nil
	end
	warn("[MatchBridge]", name, result)
	return false, nil
end

local FLAGS = "Flags_v1"
local CONTROL = "Control_v1"
local MATCHES = "MatchInfo_v1"
local BATTLES = "Battles_v1"
local TICKETS = "Tickets_v1"

-- Public invite launch data contains an opaque reference, never a reserved-server code.
function MatchBridge.createInviteLaunch(userId: number): string?
	local token = game:GetService("HttpService"):GenerateGUID(false)
	local ok = call("FriendInviteLaunch_v1", function(m)
		m:SetAsync(token, userId, 24 * 60 * 60)
		return true
	end)
	return if ok then "gcw1:" .. token else nil
end
function MatchBridge.inviteLaunchOwner(launch: any): number?
	if type(launch) ~= "string" or #launch > 100 then
		return nil
	end
	local token = launch:match("^gcw1:([%w%-]+)$")
	if not token then
		return nil
	end
	local _, owner = call("FriendInviteLaunch_v1", function(m)
		return m:GetAsync(token)
	end)
	return if type(owner) == "number" then owner else nil
end
function MatchBridge.setFriendPresence(userId: number, presence: any)
	return call("FriendPresence_v1", function(m)
		m:SetAsync(tostring(userId), presence, 60)
		return true
	end)
end
function MatchBridge.getFriendPresence(userId: number): any
	local _, result = call("FriendPresence_v1", function(m)
		return m:GetAsync(tostring(userId))
	end)
	return result
end
function MatchBridge.admitPostFriend(privateServerId: string, inviterId: number, userId: number): any
	local _, result = call("PostMatchLobbies_v1", function(m)
		return m:UpdateAsync(privateServerId, function(old)
			if not old or not old.members[tostring(inviterId)] then
				return old
			end
			old.members[tostring(userId)] = old.members[tostring(inviterId)]
			return old
		end, 24 * 60 * 60)
	end)
	return result
end

local FLAG_TTL = 90
local MATCH_TTL = 60 * 60
local BATTLE_TTL = 60
local TICKET_TTL = 120

-- フラッグ -----------------------------------------------------------

function MatchBridge.listFlags(): { Flag }
	local ok, items = call(FLAGS, function(m)
		local active: { Flag } = {}
		local lower: any = nil
		while #active < 200 do
			local page = m:GetRangeAsync(Enum.SortDirection.Ascending, 200, lower)
			for _, item in page do
				if next(item.value.members) ~= nil then
					table.insert(active, item.value)
					if #active == 200 then
						break
					end
				end
			end
			if #page < 200 then
				break
			end
			local last = page[#page]
			assert(not lower or last.key ~= lower.key or last.sortKey ~= lower.sortKey, "flag listing cursor did not advance")
			lower = { key = last.key, sortKey = last.sortKey }
		end
		return active
	end)
	return if ok and items then items else {}
end

function MatchBridge.getFlag(guildId: string): Flag?
	local _, v = call(FLAGS, function(m)
		return m:GetAsync(guildId)
	end)
	return if v and next(v.members) ~= nil then v else nil
end

-- fn が nil を返したら更新しない。空名簿は呼出元には見せず、90秒の期限で消す。
-- 更新後のRemoveAsyncは、その間に別サーバーで加わったメンバーまで消すため行わない。
function MatchBridge.updateFlag(guildId: string, fn: (Flag?) -> Flag?): Flag?
	local _, v = call(FLAGS, function(m)
		return m:UpdateAsync(guildId, function(old: Flag?)
			local new = fn(if old and next(old.members) == nil then nil else old)
			if new then
				new.updatedAt = os.time()
			end
			return new
		end, FLAG_TTL)
	end)
	return if v and next(v.members) ~= nil then v else nil
end

function MatchBridge.removeFlag(guildId: string)
	call(FLAGS, function(m)
		m:RemoveAsync(guildId)
		return nil
	end)
end

-- 開始の管理 ---------------------------------------------------------

-- カウントダウンの開始時刻（なければ now + seconds で作る）
function MatchBridge.ensureCountdown(seconds: number): number?
	local _, v = call(CONTROL, function(m)
		return m:UpdateAsync("countdown", function(old: any): any
			if old and old.startsAt then
				return nil
			end
			return { startsAt = os.time() + seconds }
		end, 120)
	end)
	if v then
		return (v :: any).startsAt
	end
	local _, cur = call(CONTROL, function(m)
		return m:GetAsync("countdown")
	end)
	return if cur then (cur :: any).startsAt else nil
end

function MatchBridge.getCountdown(): number?
	local _, cur = call(CONTROL, function(m)
		return m:GetAsync("countdown")
	end)
	return if cur then (cur :: any).startsAt else nil
end

function MatchBridge.clearCountdown()
	call(CONTROL, function(m)
		m:RemoveAsync("countdown")
		return nil
	end)
end

-- 試合の開始を決めるのは 1 か所だけ（UpdateAsync でロックを取れたロビー）
function MatchBridge.tryLock(owner: string, seconds: number): boolean
	local got = false
	call(CONTROL, function(m)
		return m:UpdateAsync("lock", function(old: any): any
			if old and old.owner ~= owner and old.expiresAt > os.time() then
				return nil
			end
			got = true
			return { owner = owner, expiresAt = os.time() + seconds }
		end, seconds + 5)
	end)
	return got
end

function MatchBridge.unlock()
	call(CONTROL, function(m)
		m:RemoveAsync("lock")
		return nil
	end)
end

-- 対戦情報 -----------------------------------------------------------

function MatchBridge.setMatch(privateServerId: string, info: MatchInfo)
	call(MATCHES, function(m)
		return m:SetAsync(privateServerId, info, MATCH_TTL)
	end)
end

function MatchBridge.getMatch(privateServerId: string): MatchInfo?
	local _, v = call(MATCHES, function(m)
		return m:GetAsync(privateServerId)
	end)
	return v
end

-- 大戦の状況 ---------------------------------------------------------

function MatchBridge.publishBattle(b: Battle)
	call(BATTLES, function(m)
		return m:UpdateAsync(b.privateServerId, function(old: any): any
			local nextBattle: any = table.clone(b)
			nextBattle.present = nil -- Acknowledgements are transient, not stored user records.
			nextBattle.flags = table.clone(b.flags)
			nextBattle.open = table.clone(b.open or {})
			nextBattle.pending = {}
			for uid, entry in (if old then old.pending or {} else b.pending or {}) :: any do
				if entry.replaces and not (b.present and b.present[uid]) and os.time() - entry.at < TICKET_TTL then
					local n = nextBattle.flags[entry.replaces]
					if n then
						nextBattle.flags[entry.guildId] = (nextBattle.flags[entry.guildId] or 0) + n
						nextBattle.flags[entry.replaces] = nil
					end
				end
			end
			for uid, entry in (if old then old.pending or {} else b.pending or {}) :: any do
				if not (b.present and b.present[uid]) and os.time() - entry.at < TICKET_TTL then
					nextBattle.pending[uid] = entry
					nextBattle.open[entry.guildId] = entry.open ~= false
					nextBattle.totalPlayers += 1
					nextBattle.flags[entry.guildId] = (nextBattle.flags[entry.guildId] or 0) + 1
				end
			end
			nextBattle.autoClosed = b.autoClosed == true
				or (old and old.autoClosed == true)
				or nextBattle.totalPlayers >= Config.Server.NewTeamJoinLimit
				or b.remainingSeconds <= Config.Match.JoinCutoffSeconds
			return nextBattle
		end, BATTLE_TTL)
	end)
end

-- Reserve capacity atomically across lobbies. Expired or failed teleports release their slot.
function MatchBridge.reserveBattle(privateServerId: string, userId: number, guildId: string?, open: boolean?): (Battle?, any)
	local choice: any = nil
	local ok, result = call(BATTLES, function(m)
		return m:UpdateAsync(privateServerId, function(old: any): any
			choice = nil
			if not old then
				return nil
			end
			local b: any = table.clone(old)
			b.flags = if next(old.flags) == nil then Corps.seed({}, {}) else table.clone(old.flags)
			b.pending = table.clone(old.pending or {})
			b.open = table.clone(old.open or {})
			for uid, entry in b.pending do
				if os.time() - entry.at >= TICKET_TTL or uid == tostring(userId) then
					b.pending[uid] = nil
					b.flags[entry.guildId] = math.max(0, (b.flags[entry.guildId] or 0) - 1)
					b.totalPlayers = math.max(0, b.totalPlayers - 1)
				end
			end
			b.remainingSeconds = old.remainingSeconds - math.max(0, os.time() - old.updatedAt)
			choice = AutoMatch.choose(
				{ remainingSeconds = b.remainingSeconds, totalPlayers = b.totalPlayers, flags = b.flags, open = b.open, autoClosed = b.autoClosed },
				guildId,
				open
			)
			if not choice then
				return nil
			end
			if choice.replaces then
				b.flags[choice.guildId] = (b.flags[choice.guildId] or 0) + (b.flags[choice.replaces] or 0)
				b.flags[choice.replaces] = nil
				for uid, entry in b.pending do
					if entry.guildId == choice.replaces then
						local moved = table.clone(entry)
						moved.guildId = choice.guildId
						b.pending[uid] = moved
					end
				end
			end
			b.flags[choice.guildId] = (b.flags[choice.guildId] or 0) + 1
			b.totalPlayers += 1
			b.autoClosed = b.autoClosed == true or b.totalPlayers >= Config.Server.NewTeamJoinLimit or b.remainingSeconds <= Config.Match.JoinCutoffSeconds
			b.open[choice.guildId] = if guildId then open ~= false else true
			b.pending[tostring(userId)] = { guildId = choice.guildId, at = os.time(), replaces = choice.replaces, open = b.open[choice.guildId] }
			b.updatedAt = os.time()
			return b
		end, BATTLE_TTL)
	end)
	return if ok then result else nil, choice
end

function MatchBridge.hasBattleReservation(privateServerId: string, userId: number): boolean
	local ok, entry = call(BATTLES, function(m)
		local battle = m:GetAsync(privateServerId)
		return battle and battle.pending and battle.pending[tostring(userId)]
	end)
	return ok and entry ~= nil and os.time() - entry.at < TICKET_TTL
end

function MatchBridge.releaseBattle(privateServerId: string, userId: number): boolean
	local ok = call(BATTLES, function(m)
		return m:UpdateAsync(privateServerId, function(old: any): any
			local entry = old and old.pending and old.pending[tostring(userId)]
			if not entry then
				return nil
			end
			local b: any = table.clone(old)
			b.flags, b.pending = table.clone(old.flags), table.clone(old.pending)
			b.pending[tostring(userId)] = nil
			b.flags[entry.guildId] = math.max(0, (b.flags[entry.guildId] or 0) - 1)
			b.totalPlayers = math.max(0, b.totalPlayers - 1)
			return b
		end, BATTLE_TTL)
	end)
	return ok
end

function MatchBridge.removeBattle(privateServerId: string)
	if privateServerId == "" then
		return
	end
	call(BATTLES, function(m)
		m:RemoveAsync(privateServerId)
		return nil
	end)
end

function MatchBridge.listBattles(): ({ Battle }, boolean)
	local ok, items = call(BATTLES, function(m)
		local rows = {}
		local lower: any = nil
		while true do
			local page = m:GetRangeAsync(Enum.SortDirection.Ascending, 200, lower)
			for _, row in page do
				table.insert(rows, row.value)
			end
			if #page < 200 then
				break
			end
			local last = page[#page]
			assert(not lower or lower.key ~= last.key, "battle listing cursor did not advance")
			lower = { key = last.key }
		end
		return rows
	end)
	return if ok and items then items else {}, ok
end

-- 途中参加の参加券 ---------------------------------------------------

export type PartyBattle = Ticket & { accessCode: string }

function MatchBridge.setPartyBattle(key: string, ticket: PartyBattle)
	call("PartyBattles_v1", function(m)
		return m:SetAsync(key, ticket, 60 * 60)
	end)
end

function MatchBridge.getPartyBattle(key: string): PartyBattle?
	local _, value = call("PartyBattles_v1", function(m)
		return m:GetAsync(key)
	end)
	return value
end

function MatchBridge.setTicket(userId: number, t: Ticket)
	call(TICKETS, function(m)
		return m:SetAsync(tostring(userId), t, TICKET_TTL)
	end)
end

function MatchBridge.takeTicket(userId: number): Ticket?
	local _, v = call(TICKETS, function(m)
		local t = m:GetAsync(tostring(userId))
		if t then
			m:RemoveAsync(tostring(userId))
		end
		return t
	end)
	return v
end

-- データ消去（Right to Erasure・#361⑦）：MemoryStore の期限付き名簿・途中参加券・プレゼンス・フラッグから対象者を即時抹消する
function MatchBridge.eraseUser(userId: number, guildIds: { string }?): boolean
	local uid = tostring(userId)
	local ok = true
	local battles, readOk = MatchBridge.listBattles()
	if not readOk then
		ok = false
	else
		for _, battle in battles do
			if battle.pending and battle.pending[uid] and not MatchBridge.releaseBattle(battle.privateServerId, userId) then
				ok = false
			end
		end
	end
	if not call(TICKETS, function(m)
		m:RemoveAsync(uid)
		return true
	end) then
		ok = false
	end
	if not call("FriendPresence_v1", function(m)
		m:RemoveAsync(uid)
		return true
	end) then
		ok = false
	end
	if not call(FLAGS, function(m)
		m:RemoveAsync("t_" .. uid)
		return true
	end) then
		ok = false
	end
	local flagKeys: { [string]: boolean } = {}
	local knownGuildIds: { string } = guildIds or {}
	for _, gid in knownGuildIds do
		if type(gid) == "string" and gid ~= "" then
			flagKeys[gid] = true
		end
	end
	-- 200件は1ページの上限。全ページの読取りが成功するまで、見つけた名簿は変更しない。
	local listed, found = call(FLAGS, function(m): { [string]: boolean }
		local matched: { [string]: boolean } = {}
		local lower: any = nil
		while true do
			local items = m:GetRangeAsync(Enum.SortDirection.Ascending, 200, lower)
			for _, item in items do
				local f = item.value
				if type(f) == "table" and ((f.members and f.members[uid] ~= nil) or (f.recruitQueue and f.recruitQueue[uid] ~= nil)) then
					matched[item.key] = true
				end
			end
			if #items < 200 then
				break
			end
			local last = items[#items]
			assert(not lower or last.key ~= lower.key or last.sortKey ~= lower.sortKey, "flag erasure cursor did not advance")
			lower = { key = last.key, sortKey = last.sortKey }
		end
		return matched
	end)
	if listed and found then
		for key in found do
			flagKeys[key] = true
		end
	else
		ok = false
	end
	for gid in flagKeys do
		local updated = call(FLAGS, function(m): Flag?
			return m:UpdateAsync(gid, function(old: Flag?): Flag?
				if not old then
					return nil
				end
				local changed = false
				if old.members and old.members[uid] ~= nil then
					old.members[uid] = nil
					changed = true
				end
				if old.recruitQueue and old.recruitQueue[uid] ~= nil then
					old.recruitQueue[uid] = nil
					changed = true
				end
				if not changed then
					return nil
				end
				old.updatedAt = os.time()
				return old
			end, FLAG_TTL)
		end)
		if not updated then
			ok = false
		end
	end
	return ok
end

-- ルーム（設計書 4.13・#122）--------------------------------------------
--  Rooms    : "g_<ギルドID>"（ギルドルーム）／"p_<4桁のキー>"（プライベートルーム）→ ルームの情報
--  RoomInfo : ルームのサーバー（PrivateServerId）→ ルームの情報（ルームのサーバーが起動時に読む）
-- 予約サーバーの番号（accessCode）は何度でも使えるので、閉じた後に同じ番号で入れば新しく開く。

export type Room = {
	kind: "guild" | "private" | "party",
	key: string, -- Rooms のキー
	guildId: string?,
	pin: string?, -- プライベートルームの4桁のキー
	owner: number?, -- プライベートルームを作った人
	accessCode: string,
	privateServerId: string,
	banned: { [string]: boolean }?, -- 追い出された人（userId）
	createdAt: number,
	allowed: { [string]: boolean }?,
	team: { guildId: string, name: string, color: { number }, temporary: boolean, open: boolean, mercenaries: { [string]: boolean } }?,
}

local ROOMS = "Rooms_v1"
local ROOM_INFO = "RoomInfo_v1"
MatchBridge.GUILD_ROOM_TTL = 24 * 60 * 60
MatchBridge.PRIVATE_ROOM_TTL = 5 * 60 -- 誰かがいる間はルームのサーバーが延ばす。いなくなって5分で、キーは別の部屋に使える

function MatchBridge.getRoom(key: string): Room?
	local _, v = call(ROOMS, function(m): any
		return m:GetAsync(key)
	end)
	return v
end

-- 無ければ room を登録する。すでにあれば今ある方を返す（同時に作られても1つにそろう）
function MatchBridge.claimRoom(room: Room, ttl: number): Room?
	local _, v = call(ROOMS, function(m): any
		return m:UpdateAsync(room.key, function(old: Room?): Room?
			return old or room
		end, ttl)
	end)
	if v then
		call(ROOM_INFO, function(m): any
			local info = m:GetAsync((v :: Room).privateServerId)
			if not info then
				m:SetAsync((v :: Room).privateServerId, v, MatchBridge.GUILD_ROOM_TTL)
			end
			return nil
		end)
	end
	return v
end

-- ルームのサーバーが、誰かいる間に定期的に呼ぶ（キーの期限を延ばす）
function MatchBridge.refreshRoom(room: Room, ttl: number)
	call(ROOMS, function(m): any
		m:UpdateAsync(room.key, function(old: Room?): Room?
			if old and old.privateServerId ~= room.privateServerId then
				return nil -- キーが別の部屋に使われている（期限切れの後に作り直された）
			end
			return old or room
		end, ttl)
		return nil
	end)
	call(ROOM_INFO, function(m): any
		m:SetAsync(room.privateServerId, room, MatchBridge.GUILD_ROOM_TTL)
		return nil
	end)
end

function MatchBridge.roomInfo(privateServerId: string): Room?
	local _, v = call(ROOM_INFO, function(m): any
		return m:GetAsync(privateServerId)
	end)
	return v
end

-- 追い出した人を記録する（同じキーで入り直せないように）
function MatchBridge.banFromRoom(room: Room, userId: number, ttl: number): Room?
	local _, v = call(ROOMS, function(m): any
		return m:UpdateAsync(room.key, function(old: Room?): Room?
			if not old or old.privateServerId ~= room.privateServerId then
				return nil
			end
			old.banned = old.banned or {}
			(old.banned :: any)[tostring(userId)] = true
			return old
		end, ttl)
	end)
	return v
end

-- 試合後ロビーはルーム/次試合の再利用キーとは独立し、参加名簿を固定する。
function MatchBridge.setPostLobby(privateServerId: string, info: any): boolean
	if privateServerId == "" then
		return false
	end
	local ok = call("PostMatchLobbies_v1", function(m)
		m:SetAsync(privateServerId, info, 24 * 60 * 60)
		m:SetAsync("match_" .. info.matchId, info, 24 * 60 * 60)
		return true
	end)
	return ok
end
function MatchBridge.getPostLobby(privateServerId: string): any
	if privateServerId == "" then
		return nil
	end
	local _, info = call("PostMatchLobbies_v1", function(m)
		return m:GetAsync(privateServerId)
	end)
	return info
end

return MatchBridge
