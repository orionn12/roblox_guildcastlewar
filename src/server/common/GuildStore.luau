--!strict
-- ギルドの永続データ（設計書 4.7）。
-- ギルドID（6文字のコード）で加入を申請し、「加入を認める人」が承認する。名前は重複不可。
-- 役職（設計書 4.7）：マスター（全権・譲渡できる）／サブリーダー（全権）／メンバー
--   メンバーには個別の権限を渡せる：open（フラッグを立てる）・approve（加入を認める）・report（通報する）
-- フラッグの参加範囲：open（傭兵も可）／members（ギルドのメンバーだけ）
-- エラーは翻訳表のキーで返す（guild.*）

local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Progression = require(Shared.Progression)

export type GuildMark = {
	symbol: number, -- 図柄 (1..Config.Guild.MarkSymbols)
	bg: number, -- 背景パターン (1..Config.Guild.MarkBgs)
	color: number, -- 枠色 (1..Config.Guild.MarkColors)
	image: number?, -- マスターが入れた画像（デカール）の番号。読み込めないときは図柄を出す（設計書 4.7・#108）
}

export type Guild = {
	id: string,
	name: string,
	nameToken: string?, -- 名前予約を作った操作ID。旧データは nil
	colorIndex: number,
	ownerId: number, -- マスター
	ownerActiveAt: number?, -- マスターの最終活動時刻（os.time。設計書 11.1b D-1〜D-3）
	mark: GuildMark?, -- ギルドマーク（設計書 11.1b B-11）
	members: { [string]: string }, -- userId → 表示名
	memberCount: number,
	roles: { [string]: string }?, -- userId → "sub"（サブマスター）。マスターは ownerId、ない人はメンバー
	perms: { [string]: { [string]: boolean } }?, -- 旧仕様（廃止。後方互換）
	pending: { [string]: { name: string, at: number, message: string? } }?, -- 加入の申請
	scope: string?, -- フラッグの参加範囲 "open" | "members"（ない＝ "open"）
	xp: number,
	stats: { matches: number, wins: number, captures: number, points: number },
	dissolved: boolean?, -- 解散した（メンバーは空。名前は解放済み）
	renamedAt: number?, -- 最後に改名した時刻（os.time）
	notice: string?, -- ギルドのお知らせ（フィルタ済み。設計書 11.5 D-5）
	noticeAt: number?,
	recruitPublished: boolean?,
	recruitMessage: string?,
	discussion: { { userId: number, name: string, text: string, at: number } }?,
	profileMessages: { [string]: string }?, -- userId → メンバーの公開メッセージ（書いたときにフィルター済み。#374・D-19）
	weekly: { week: number, points: number }?, -- 今週の戦功（週間ランキング。設計書 11.5 D-6）
	recentMatches: { string }?, -- 反映済みの試合ID（新しい順・最大 RECENT_MATCHES 件）。同じ結果を二重に足さない
	createdAt: number,
	legacyTrimAt: number?, -- Q-8：旧テストギルドの30人上限への整理時刻
	-- 同盟（設計書 4.7・#92）。同盟は1つの組織で最大3ギルド。各ギルドが同盟のIDと相手のギルドIDを持つ
	allianceId: string?,
	allies: { string }?, -- 同盟の相手のギルドID（自分を除く。最大2）
	allianceInvites: { [string]: { name: string, at: number, message: string? } }?, -- 受け取った同盟の依頼（相手のギルドID → 名前・時刻）
}

local GuildStore = {}
local GuildPresence = require(script.Parent.GuildPresence)
local function cleanName(name: string): string
	return string.match(name, "^%s*(.-)%s*$") or ""
end
local function nameKey(name: string): string
	return string.lower(cleanName(name))
end

local CACHE_SECONDS = 30
local RECENT_MATCHES = 20
local RESULT_RETRIES = 4
local CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

local guilds: DataStore? = nil
local names: DataStore? = nil
local ranking: OrderedDataStore? = nil -- ギルドID → 戦功の合計
local memoryOnly = false
local studioAccessChecked = false
local memory: { [string]: Guild } = {}
local memoryNames: { [string]: string } = {}
local memoryNameTokens: { [string]: string } = {}
local memoryRanking: { [string]: number } = {}
local memoryWeekly: { [number]: { [string]: number } } = {}

-- 週ごとの並び替えストア（週が変わると別のストアになる）
local function weeklyStore(week: number): OrderedDataStore?
	if memoryOnly then
		return nil
	end
	local ok, store = pcall(function()
		return DataStoreService:GetOrderedDataStore("GuildRankingWeek_" .. week)
	end)
	return if ok then store else nil
end
local cache: { [string]: { guild: Guild, at: number } } = {}

local function useMemory(err: any): boolean
	if RunService:IsStudio() then
		if not memoryOnly then
			warn("[GuildStore] DataStore が使えないため、メモリ上だけで動きます:", err)
		end
		memoryOnly = true
		return true
	end
	return false
end

-- 本番で初期取得に失敗しても、メモリ保存を永続保存の成功として返さない。
-- 次の操作で未取得のハンドルだけを取り直す。
local function ensureStores(): boolean
	if memoryOnly then
		return true
	end
	local ok, err = pcall(function()
		guilds = guilds or DataStoreService:GetDataStore("Guilds_v1")
		names = names or DataStoreService:GetDataStore("GuildNames_v1")
		ranking = ranking or DataStoreService:GetOrderedDataStore("GuildRanking_v1")
	end)
	if not ok then
		return useMemory(err)
	end
	-- 公開済みStudioではハンドル取得だけ成功し、API無効の403が後から返る。
	-- 読み取りだけ確認する。一時的な通信障害で練習用へ切り替えない。
	if RunService:IsStudio() and not studioAccessChecked then
		local accessible, accessErr = pcall(function()
			(guilds :: DataStore):GetAsync("__studio_access_probe")
		end)
		if not accessible then
			local message = string.lower(tostring(accessErr))
			local denied = string.find(message, "studio", 1, true)
				and string.find(message, "api", 1, true)
				and (
					string.find(message, "not allowed", 1, true)
					or string.find(message, "not enabled", 1, true)
					or string.find(message, "studioaccesstoapisnotallowed", 1, true)
				)
			if denied then
				return useMemory(accessErr)
			end
			warn("[GuildStore] Studio API の確認に失敗。次の操作で再試行:", accessErr)
			return false
		end
		studioAccessChecked = true
	end
	return true
end

ensureStores()

-- 募集の候補は戦功とは別に索引化する。試合未経験の団も別サーバーから探せる。
local recruitmentIndex: OrderedDataStore? = nil
local recruitmentRevision = 0
local recruitmentPublished: { [string]: { at: number, dissolved: boolean } } = {}
local function recruitmentStore(): OrderedDataStore
	if not recruitmentIndex then
		recruitmentIndex = DataStoreService:GetOrderedDataStore("GuildRecruiting_v1")
	end
	return recruitmentIndex :: OrderedDataStore
end

local function publishRecruitment(g: Guild)
	if memoryOnly then
		return
	end
	local t = os.clock()
	local dissolved = g.dissolved == true or g.recruitPublished ~= true
	local last = recruitmentPublished[g.id]
	if last and t - last.at < 60 and last.dissolved == dissolved then
		return
	end
	recruitmentPublished[g.id] = { at = t, dissolved = dissolved }
	local ok, err = pcall(function()
		local store = recruitmentStore()
		if dissolved then
			store:RemoveAsync(g.id)
		else
			local stamp = os.time()
			store:UpdateAsync(g.id, function(old: any)
				return math.max(old or 0, stamp)
			end)
		end
	end)
	if not ok then
		warn("[GuildStore] 募集索引の更新を保留。次の取得・変更で再試行:", err)
	end
end

local function newCode(): string
	local s = ""
	for _ = 1, 6 do
		local i = math.random(1, #CODE_CHARS)
		s ..= string.sub(CODE_CHARS, i, i)
	end
	return s
end

-- 読み込み・更新の共通部分。fn が nil を返したら書き込まない
local function updateGuild(id: string, fn: (Guild?) -> Guild?): (boolean, Guild?)
	if not ensureStores() then
		return false, nil
	end
	if not memoryOnly and guilds then
		local ds = guilds :: DataStore
		local ok, result = pcall(function()
			return ds:UpdateAsync("g_" .. id, function(old: any)
				return fn(old)
			end)
		end)
		if ok then
			if result then
				cache[id] = { guild = result, at = os.clock() }
				recruitmentRevision += 1
				publishRecruitment(result)
			end
			return true, result
		end
		if not useMemory(result) then
			warn("[GuildStore] 更新失敗:", result)
			return false, nil
		end
	end
	local g = fn(memory[id])
	if g then
		memory[id] = g
		recruitmentRevision += 1
	end
	return true, g or memory[id]
end

-- 2つ目の戻り値で「存在しない」と「読み込み失敗」を区別する。
local function trimLegacy(g: Guild?): Guild?
	if not g then
		return nil
	end
	local ids = {}
	for uid in g.members do
		table.insert(ids, uid)
	end
	if #ids <= Config.Guild.MaxMemberCap then
		-- Another server may have completed the cleanup after our initial read.
		-- Return the current value so this reader does not cache the stale oversized guild.
		return g
	end
	local function priority(uid: string): number
		if uid == tostring(g.ownerId) then
			return 0
		end
		return if g.roles and g.roles[uid] == "sub" then 1 else 2
	end
	table.sort(ids, function(a, b)
		local pa, pb = priority(a), priority(b)
		if pa ~= pb then
			return pa < pb
		end
		local na, nb = tonumber(a) or math.huge, tonumber(b) or math.huge
		return if na ~= nb then na < nb else a < b
	end)
	for i = Config.Guild.MaxMemberCap + 1, #ids do
		local uid = ids[i]
		g.members[uid] = nil
		if g.roles then
			g.roles[uid] = nil
		end
		if g.perms then
			g.perms[uid] = nil
		end
	end
	g.memberCount, g.legacyTrimAt = Config.Guild.MaxMemberCap, os.time()
	return g
end

function GuildStore.read(id: string, fresh: boolean?): (Guild?, boolean)
	if id == "" then
		return nil, true
	end
	local c = cache[id]
	if c and not fresh and os.clock() - c.at < CACHE_SECONDS then
		publishRecruitment(c.guild)
		return c.guild, true
	end
	if not ensureStores() then
		return nil, false
	end
	if not memoryOnly and guilds then
		local ds = guilds :: DataStore
		local ok, result = pcall(function()
			return ds:GetAsync("g_" .. id)
		end)
		if ok then
			if fresh then
				recruitmentRevision += 1
			end
			if result then
				local actual = 0
				for _ in result.members do
					actual += 1
				end
				if actual > Config.Guild.MaxMemberCap then
					local saved, trimmed = updateGuild(id, trimLegacy)
					if not saved then
						return nil, false
					end
					result = trimmed or result
				end
				cache[id] = { guild = result, at = os.clock() }
				publishRecruitment(result)
			else
				cache[id] = nil
			end
			return result, true
		end
		if not useMemory(result) then
			return (if c then c.guild else nil), false
		end
	end
	return memory[id], true
end

function GuildStore.get(id: string, fresh: boolean?): Guild?
	local guild = GuildStore.read(id, fresh)
	return guild
end

-- 名前の予約の値：{ id, at }（古いデータは id の文字列だけ）
local NAME_STALE_SECONDS = 600

local function nameOwner(v: any): string?
	if typeof(v) == "table" then
		return if v.released then nil else v.id
	elseif typeof(v) == "string" then
		return v
	end
	return nil
end

local function nameToken(v: any): string?
	return if typeof(v) == "table" then v.token else nil
end

local function sameReservation(a: any, b: any): boolean
	if typeof(a) ~= typeof(b) then
		return false
	end
	if typeof(a) == "table" then
		return a.id == b.id and a.at == b.at and a.token == b.token and a.released == b.released
	end
	return a == b
end

-- 持ち主のいない予約か。読めなかったら false（奪わない）。次のどれか（10 分以上前の予約だけ。作成・改名の途中かもしれないため）：
--  ・ギルドが無い（作成の途中でサーバーが落ちた）／解散済み
--  ・ギルドはあるが、いまの名前が予約した名前と違う（改名の途中で落ちた・前の名前を解放する前に落ちた。14.2 #38）
local function danglingReservation(v: any, key: string): boolean
	local at = if typeof(v) == "table" and typeof(v.at) == "number" then v.at else 0
	if os.time() - at < NAME_STALE_SECONDS then
		return false -- 作成中かもしれない
	end
	local owner = nameOwner(v)
	if not owner or not guilds then
		return owner == nil
	end
	local ds = guilds :: DataStore
	local ok, g = pcall(function()
		return ds:GetAsync("g_" .. owner)
	end)
	if not ok then
		return false
	end
	return g == nil or g.dissolved == true or typeof(g.name) ~= "string" or nameKey(g.name) ~= key
end

local function reserveName(name: string, id: string): (boolean, string?)
	if not ensureStores() then
		return false, nil
	end
	local k = nameKey(name)
	local token = HttpService:GenerateGUID(false)
	if not memoryOnly and names then
		local ds = names :: DataStore
		local function try(allowTakeover: any?): (boolean, any, any)
			local takenBy: any = nil
			local ok, err = pcall(function()
				ds:UpdateAsync(k, function(old: any)
					takenBy = nil -- UpdateAsync が再評価したら、前回の判定を持ち越さない。
					local released = typeof(old) == "table" and old.released == true
					if old ~= nil and not released and not (allowTakeover ~= nil and sameReservation(old, allowTakeover)) then
						takenBy = old
						return nil
					end
					return { id = id, at = os.time(), token = token }
				end)
			end)
			return ok, err, takenBy
		end
		local ok, err, takenBy = try(nil)
		if ok and takenBy ~= nil and danglingReservation(takenBy, k) then
			-- 調べた予約そのものが残っている場合だけ引き取る。
			ok, err, takenBy = try(takenBy)
		end
		if ok then
			return takenBy == nil, if takenBy == nil then token else nil
		end
		if not useMemory(err) then
			return false, nil
		end
	end
	if memoryNames[k] then
		return false, nil
	end
	memoryNames[k] = id
	memoryNameTokens[k] = token
	return true, token
end

-- 名前の予約を外す（その名前が id のものであるときだけ）
local function releaseName(name: string, id: string, token: string?)
	if not ensureStores() then
		return
	end
	local k = nameKey(name)
	if not memoryOnly and names then
		local ds = names :: DataStore
		local ok, err = pcall(function()
			ds:UpdateAsync(k, function(current: any)
				if nameOwner(current) ~= id or nameToken(current) ~= token then
					return nil
				end
				-- nil は更新取消になるため、解放済みの印を原子的に保存する。
				return { released = true, at = os.time() }
			end)
		end)
		if ok or not useMemory(err) then
			return
		end
	end
	if memoryNames[k] == id and memoryNameTokens[k] == token then
		memoryNames[k] = nil
		memoryNameTokens[k] = nil
	end
end

-- name は呼び出し側でフィルタ済みであること
function GuildStore.create(ownerId: number, ownerName: string, name: string, colorIndex: number): (boolean, Guild | string)
	name = cleanName(name)
	if not ensureStores() then
		return false, "guild.createFailed"
	end
	local len = utf8.len(name) or 0
	if len < Config.Guild.NameMin or len > Config.Guild.NameMax then
		return false, "guild.nameLength"
	end
	local color = Progression.FlagColors[colorIndex]
	if not color or color.level > 1 then
		colorIndex = 1
	end
	local id = newCode()
	for _ = 1, 5 do
		if GuildStore.get(id) == nil then
			break
		end
		id = newCode()
	end
	local reserved, token = reserveName(name, id)
	if not reserved then
		return false, "guild.nameTaken"
	end
	local guild: Guild = {
		id = id,
		name = name,
		nameToken = token,
		colorIndex = colorIndex,
		ownerId = ownerId,
		members = { [tostring(ownerId)] = ownerName },
		memberCount = 1,
		xp = 0,
		stats = { matches = 0, wins = 0, captures = 0, points = 0 },
		createdAt = os.time(),
		ownerActiveAt = os.time(),
		mark = { symbol = (ownerId % Config.Guild.MarkSymbols) + 1, bg = 1, color = colorIndex },
		roles = {},
		perms = {},
		pending = {},
		scope = "open",
	}
	local ok, saved = updateGuild(id, function(old)
		if old then
			return nil
		end
		return guild
	end)
	if not ok or not saved then
		-- 書き込み応答の喪失もあり得るため、作成失敗時の予約は従来どおり保持する。
		return false, "guild.createFailed"
	end
	return true, saved
end

export type Perm = "open" | "approve" | "report"

-- 加入担当は既存のperms.approveで保存し、旧版でも加入以外の権限が増えない。
function GuildStore.role(g: Guild, userId: number): string?
	local uid = tostring(userId)
	if not g.members[uid] then
		return nil
	end
	if g.ownerId == userId then
		return "master"
	end
	if g.roles and g.roles[uid] == "sub" then
		return "sub"
	end
	if g.perms and g.perms[uid] and g.perms[uid].approve == true then
		return "recruiter"
	end
	return "member"
end

-- 権限があるか（設計書 11.1b D-1〜D-3, O-1）。
-- 部屋（open）は全メンバーが開ける。
-- 加入承認はマスター・サブマスター・加入担当だけ。
function GuildStore.can(g: Guild, userId: number, perm: Perm): boolean
	local role = GuildStore.role(g, userId)
	if role == nil then
		return false
	end
	if perm == "open" then
		return true
	end
	if perm == "approve" then
		return role == "master" or role == "sub" or (g.perms ~= nil and g.perms[tostring(userId)] ~= nil and g.perms[tostring(userId)].approve == true)
	end
	return false
end

local function isLeader(g: Guild, userId: number): boolean
	local role = GuildStore.role(g, userId)
	return role == "master" or role == "sub"
end

local function fill(g: Guild): Guild
	g.roles = g.roles or {}
	g.perms = g.perms or {}
	g.pending = g.pending or {}
	g.scope = g.scope or "open"
	g.ownerActiveAt = g.ownerActiveAt or g.createdAt
	if not g.mark then
		g.mark = {
			symbol = 1,
			bg = 1,
			color = g.colorIndex or 1,
		}
	end
	return g
end

-- 変更の共通部分。fn がエラーのキーを返したら書き込まない
local function mutate(id: string, fn: (Guild) -> string?): (boolean, string?)
	local err: string? = nil
	local ok = updateGuild(id, function(old)
		if not old then
			err = "guild.notFound"
			return nil
		end
		local g = fill(old)
		err = fn(g)
		if err then
			return nil
		end
		return g
	end)
	if not ok then
		return false, "common.network"
	end
	return err == nil, err
end

-- 加入の申請
function GuildStore.requestJoin(id: string, userId: number, userName: string, message: string?): (boolean, string?)
	return mutate(id, function(g)
		if g.dissolved then
			return "guild.notFound"
		end
		local uid = tostring(userId)
		if g.members[uid] then
			return "guild.alreadyMember"
		end
		local pending = g.pending :: { [string]: { name: string, at: number, message: string? } }
		local count = 0
		for _ in pending do
			count += 1
		end
		if count >= 50 then
			return "guild.tooManyRequests"
		end
		pending[uid] = { name = userName, at = os.time(), message = message }
		return nil
	end)
end

-- 取消と承認が競合した場合、承認済みの所属を黙って取り消さない。
function GuildStore.cancelRequest(id: string, userId: number): (boolean, string?)
	return mutate(id, function(g)
		local uid = tostring(userId)
		if g.members[uid] then
			return "guild.alreadyMember"
		end
		local pending = g.pending :: { [string]: { name: string, at: number, message: string? } }
		pending[uid] = nil
		return nil
	end)
end

-- 申請の承認・却下（加入を認める権限が要る）
function GuildStore.decide(id: string, actorId: number, targetId: number, accept: boolean): (boolean, string?)
	return mutate(id, function(g)
		if not GuildStore.can(g, actorId, "approve") then
			return "guild.noPermission"
		end
		local uid = tostring(targetId)
		local pending = g.pending :: { [string]: { name: string, at: number, message: string? } }
		local req = pending[uid]
		if not req then
			return "guild.noRequest"
		end
		if accept then
			local level = Progression.levelFromXp(g.xp)
			if g.memberCount >= Progression.memberCap(level) then
				return "guild.full"
			end
			g.members[uid] = req.name
			g.memberCount += 1
		end
		pending[uid] = nil
		return nil
	end)
end

-- 本人が勧誘に同意した場合。権限と定員を同じ更新内で確認する。
function GuildStore.acceptInvite(id: string, actorId: number, targetId: number, name: string): (boolean, string?, boolean)
	local joined = false
	local ok, why = mutate(id, function(g)
		joined = false
		if g.dissolved or not GuildStore.role(g, actorId) then
			return "guild.noPermission"
		end
		local uid = tostring(targetId)
		local pending = g.pending :: { [string]: { name: string, at: number, message: string? } }
		if g.members[uid] then
			return "guild.alreadyMember"
		end
		if GuildStore.can(g, actorId, "approve") then
			local level = Progression.levelFromXp(g.xp)
			if g.memberCount >= Progression.memberCap(level) then
				return "guild.full"
			end
			g.members[uid] = name
			g.memberCount += 1
			pending[uid] = nil
			joined = true
		else
			local count = 0
			for _ in pending do
				count += 1
			end
			if count >= 50 then
				return "guild.tooManyRequests"
			end
			pending[uid] = { name = name, at = os.time() }
		end
		return nil
	end)
	return ok, why, joined
end

-- 申請なしで加える（テストや移行用）。通常は requestJoin → decide を使う
function GuildStore.join(id: string, userId: number, userName: string): (boolean, string?)
	return mutate(id, function(g)
		local uid = tostring(userId)
		if g.members[uid] then
			return nil
		end
		local level = Progression.levelFromXp(g.xp)
		if g.memberCount >= Progression.memberCap(level) then
			return "guild.full"
		end
		g.members[uid] = userName
		g.memberCount += 1
		return nil
	end)
end

local function removeMember(g: Guild, userId: number)
	local uid = tostring(userId)
	g.members[uid] = nil
	if g.profileMessages then
		g.profileMessages[uid] = nil
	end
	g.memberCount = math.max(0, g.memberCount - 1)
	if g.roles then
		g.roles[uid] = nil
	end
	if g.perms then
		g.perms[uid] = nil
	end
	if g.ownerId == userId then
		-- サブリーダーの中で一番若いID、いなければメンバーの中で一番若いIDに引き継ぐ
		local nextOwner: number? = nil
		local nextIsSub = false
		for id in g.members do
			local n = tonumber(id) :: number
			local sub = g.roles ~= nil and g.roles[id] == "sub"
			if nextOwner == nil or (sub and not nextIsSub) or (sub == nextIsSub and n < (nextOwner :: number)) then
				nextOwner, nextIsSub = n, sub
			end
		end
		g.ownerId = nextOwner or 0
		if nextOwner and g.roles then
			g.roles[tostring(nextOwner)] = nil
		end
	end
end

-- データ消去（設計書 7）：その人をギルドの記録（メンバー・申請・役職）から消す。最後の1人ならギルドを解散する
function GuildStore.eraseUser(id: string, userId: number): (boolean, string?)
	local last = false
	local ok, err = mutate(id, function(g)
		local uid = tostring(userId)
		if g.dissolved and g.ownerId == userId then
			g.ownerId = 0
		end
		if g.pending then
			g.pending[uid] = nil
		end
		if g.roles then
			g.roles[uid] = nil
		end
		if g.perms then
			g.perms[uid] = nil
		end
		if g.profileMessages then
			g.profileMessages[uid] = nil
		end
		if g.discussion then
			for i = #g.discussion, 1, -1 do
				if g.discussion[i].userId == userId then
					table.remove(g.discussion, i)
				end
			end
		end
		if g.members[uid] then
			if g.memberCount <= 1 then
				last = true
				return nil
			end
			removeMember(g, userId)
		end
		return nil
	end)
	if ok and last then
		local dissolved, why = GuildStore.dissolve(id, userId)
		if not dissolved then
			return false, why
		end
		return mutate(id, function(g)
			if g.dissolved and g.ownerId == userId then
				g.ownerId = 0
			end
			return nil
		end)
	end
	return ok or err == "guild.notFound", err
end

-- 脱退済みのギルドにも交流板の投稿が残るため、現在の所属一覧だけに限定しない。
function GuildStore.eraseUserEverywhere(userId: number): boolean
	if not ensureStores() then
		return false
	end
	local ids: { string } = {}
	if memoryOnly then
		for id in memory do
			table.insert(ids, id)
		end
	else
		local ok = pcall(function()
			local pages = (guilds :: DataStore):ListKeysAsync("g_", 50)
			while true do
				for _, row in pages:GetCurrentPage() do
					table.insert(ids, row.KeyName:sub(3))
				end
				if pages.IsFinished then
					break
				end
				pages:AdvanceToNextPageAsync()
			end
		end)
		if not ok then
			return false
		end
	end
	local uid = tostring(userId)
	local dissolvedIds: { [string]: boolean } = {}
	for _, id in ids do
		local g, readOk = GuildStore.read(id, true)
		if not readOk then
			return false
		end
		-- 在席と最後のログイン（GuildSeen_v1_<id>）は、抜けたギルドにも残りうるので全ギルドで消す
		if not GuildPresence.erase(id, userId) then
			return false
		end
		if g then
			local found = g.ownerId == userId
				or g.members[uid] ~= nil
				or (g.pending and g.pending[uid] ~= nil)
				or (g.roles and g.roles[uid] ~= nil)
				or (g.perms and g.perms[uid] ~= nil)
				or (g.profileMessages and g.profileMessages[uid] ~= nil)
			for _, post in ipairs(g.discussion or {}) do
				if post.userId == userId then
					found = true
					break
				end
			end
			if found then
				if not GuildStore.eraseUser(id, userId) then
					return false
				end
				g, readOk = GuildStore.read(id, true)
				if not readOk then
					return false
				end
			end
			-- Erasure clears the owner's ID before this cleanup. Recover these
			-- tombstones on retries; a pre-erasure member count may be stale.
			if g and g.dissolved and g.ownerId == 0 then
				dissolvedIds[id] = true
			end
		end
	end
	if next(dissolvedIds) ~= nil then
		for _, id in ids do
			local g, readOk = GuildStore.read(id, true)
			if not readOk then
				return false
			end
			if g and type(g.allianceInvites) == "table" then
				local hasStale = false
				for fromId in dissolvedIds do
					if g.allianceInvites[fromId] ~= nil then
						hasStale = true
						break
					end
				end
				if hasStale then
					local cleaned = mutate(id, function(target)
						if type(target.allianceInvites) == "table" then
							for fromId in dissolvedIds do
								target.allianceInvites[fromId] = nil
							end
						end
						return nil
					end)
					if not cleaned then
						return false
					end
				end
			end
		end
	end
	return true
end

function GuildStore.leave(id: string, userId: number): (boolean, string?)
	local ok, err = mutate(id, function(g)
		if not g.members[tostring(userId)] then
			return "guild.notMember"
		end
		local role = GuildStore.role(g, userId)
		if role == "master" or role == "sub" then
			local others = 0
			for memberId in g.members do
				local id = tonumber(memberId)
				if id and id ~= userId then
					local otherRole = GuildStore.role(g, id)
					if otherRole == "master" or otherRole == "sub" then
						others += 1
					end
				end
			end
			if others == 0 then
				return if g.memberCount <= 1 then "guild.cannotLeaveOnlyOwner" else "guild.cannotLeaveLastLeader"
			end
		end
		removeMember(g, userId)
		return nil
	end)
	if ok then
		GuildPresence.forget(id, userId)
	end
	return ok, err
end

-- 追放（D-3 の仮決定：マスターは誰でも、サブリーダーはメンバーだけ）
function GuildStore.kick(id: string, actorId: number, targetId: number): (boolean, string?)
	local ok, err = mutate(id, function(g)
		local actor = GuildStore.role(g, actorId)
		local target = GuildStore.role(g, targetId)
		if target == nil then
			return "guild.notMember"
		end
		if actorId == targetId or target == "master" then
			return "guild.noPermission"
		end
		if actor == "master" or (actor == "sub" and (target == "member" or target == "recruiter")) then
			removeMember(g, targetId)
			return nil
		end
		return "guild.noPermission"
	end)
	if ok then
		GuildPresence.forget(id, targetId)
	end
	return ok, err
end

-- メンバーの公開メッセージ（PlayerStoreが、書いた直後と作者のログインで違うときだけ呼ぶ）。text はフィルター済み
function GuildStore.setProfileMessage(id: string, userId: number, text: string): (boolean, string?)
	return mutate(id, function(g)
		local uid = tostring(userId)
		if not g.members[uid] then
			return "guild.notMember"
		end
		local messages: { [string]: string } = g.profileMessages or {}
		if text ~= "" then
			messages[uid] = text
		else
			messages[uid] = nil
		end
		g.profileMessages = messages
		return nil
	end)
end

-- マスターの譲渡（マスターだけ）。元のマスターはサブリーダーになる
function GuildStore.transfer(id: string, actorId: number, targetId: number): (boolean, string?)
	return mutate(id, function(g)
		if GuildStore.role(g, actorId) ~= "master" then
			return "guild.noPermission"
		end
		if GuildStore.role(g, targetId) == nil or actorId == targetId then
			return "guild.notMember"
		end
		local roles = g.roles :: { [string]: string }
		g.ownerId = targetId
		roles[tostring(targetId)] = nil
		roles[tostring(actorId)] = "sub"
		-- 11/10：加入担当の印（perms.approve）を残すと、あとでサブマスターから外れたときに加入担当へ静かに戻る
		if g.perms then
			g.perms[tostring(targetId)] = nil
			g.perms[tostring(actorId)] = nil
		end
		return nil
	end)
end

-- サブマスターにする・外す（マスターだけ。設計書 11.1b D-1〜D-3）
function GuildStore.setSub(id: string, actorId: number, targetId: number, sub: boolean): (boolean, string?)
	return mutate(id, function(g)
		if GuildStore.role(g, actorId) ~= "master" then
			return "guild.noPermission"
		end
		local target = GuildStore.role(g, targetId)
		if target == nil or target == "master" then
			return "guild.notMember"
		end
		local roles: any = g.roles
		roles[tostring(targetId)] = if sub then "sub" else nil
		-- 11/10：サブマスターの任免で加入担当の印も外す（外したあとは一般メンバー。加入担当へ静かに戻さない）
		if g.perms then
			g.perms[tostring(targetId)] = nil
		end
		return nil
	end)
end

-- マスター不在時のサブマスター昇格（設計書 11.1b D-1〜D-3）
-- マスターが約1か月（Config.Guild.MasterInactivityDays日）不在の場合、サブマスターが昇格し旧マスターと入れ替わる。
function GuildStore.promoteToMaster(id: string, actorId: number, now: number): (boolean, string?)
	return mutate(id, function(g)
		local role = GuildStore.role(g, actorId)
		if role ~= "sub" then
			return "guild.notSubMaster"
		end
		local lastActive = g.ownerActiveAt or g.createdAt
		local limitSeconds = Config.Guild.MasterInactivityDays * 86400
		if (now - lastActive) < limitSeconds then
			return "guild.masterStillActive"
		end
		local oldOwner = g.ownerId
		g.ownerId = actorId
		local roles = g.roles :: { [string]: string }
		roles[tostring(actorId)] = nil
		if oldOwner > 0 and g.members[tostring(oldOwner)] then
			roles[tostring(oldOwner)] = "sub"
		end
		g.ownerActiveAt = now
		return nil
	end)
end

-- マスターの最終活動時刻を更新（設計書 11.1b D-1〜D-3）
function GuildStore.touchMaster(id: string, userId: number, now: number): (boolean, string?)
	return mutate(id, function(g)
		if g.ownerId == userId then
			g.ownerActiveAt = now
		end
		return nil
	end)
end

-- テスト用：マスター最終活動時刻を強制設定
function GuildStore.setOwnerActiveAtForTest(id: string, at: number): (boolean, string?)
	return mutate(id, function(g)
		g.ownerActiveAt = at
		return nil
	end)
end

-- ギルドマークの変更（マスターだけ。設計書 11.1b B-11）
function GuildStore.setMark(id: string, actorId: number, mark: GuildMark): (boolean, string?)
	return mutate(id, function(g)
		if GuildStore.role(g, actorId) ~= "master" then
			return "guild.noPermission"
		end
		-- 1〜max の整数だけ（NaN・小数・無限大は比較をすり抜けるので、整数かどうかも見る）
		local function valid(v: any, max: number): boolean
			return type(v) == "number" and v == v and v == math.floor(v) and v >= 1 and v <= max
		end
		if
			type(mark) ~= "table"
			or not valid(mark.symbol, Config.Guild.MarkSymbols)
			or not valid(mark.bg, Config.Guild.MarkBgs)
			or not valid(mark.color, Config.Guild.MarkColors)
		then
			return "common.invalid"
		end
		local level = Progression.levelFromXp(g.xp)
		local unlocked = Progression.symbolUnlocked(math.floor(mark.symbol), level)
		if not unlocked then
			return "guild.markLocked"
		end
		-- 画像の番号：正の整数だけ（Roblox のアセット ID）。空なら画像なし（図柄だけ）
		local image = mark.image
		if image ~= nil then
			if type(image) ~= "number" or image ~= image or image ~= math.floor(image) or image < 1 or image > 2 ^ 53 then
				return "guild.markImageInvalid"
			end
		end
		g.mark = {
			symbol = math.floor(mark.symbol),
			bg = math.floor(mark.bg),
			color = math.floor(mark.color),
			image = image,
		}
		return nil
	end)
end

-- 運営用：不適切な画像のマークを図柄に戻す（設計書 4.7・#108）。図柄・背景・枠色はそのまま
function GuildStore.clearMarkImage(id: string): (boolean, string?)
	return mutate(id, function(g)
		if not g.mark or g.mark.image == nil then
			return "guild.markNoImage"
		end
		g.mark.image = nil
		return nil
	end)
end

-- 加入担当の任免（11/9ユーザー決定）。保存形式は従来の加入承認権限を維持。
function GuildStore.setPerm(id: string, actorId: number, targetId: number, perm: string, value: boolean): (boolean, string?)
	return mutate(id, function(g)
		local targetRole = GuildStore.role(g, targetId)
		if not isLeader(g, actorId) or (targetRole ~= "member" and targetRole ~= "recruiter") or perm ~= "approve" then
			return "guild.noPermission"
		end
		local perms = g.perms or {}
		local uid = tostring(targetId)
		local memberPerms: { [string]: boolean } = perms[uid] or {}
		memberPerms.approve = value
		perms[uid] = memberPerms
		g.perms = perms
		return nil
	end)
end

-- Text is filtered by LobbyService before persistence. Keep a bounded history.
function GuildStore.postDiscussion(id: string, actorId: number, text: string, now: number): (boolean, string?)
	if text == "" or (utf8.len(text) or math.huge) > 100 then
		return false, "common.invalid"
	end
	return mutate(id, function(g)
		local name = g.members[tostring(actorId)]
		if not name then
			return "guild.noPermission"
		end
		local discussion = g.discussion or {}
		table.insert(discussion, { userId = actorId, name = name, text = text, at = now })
		while #discussion > 30 do
			table.remove(discussion, 1)
		end
		g.discussion = discussion
		return nil
	end)
end

function GuildStore.setRecruitment(id: string, actorId: number, published: boolean, text: string): (boolean, string?)
	if (utf8.len(text) or math.huge) > 100 then
		return false, "common.invalid"
	end
	return mutate(id, function(g)
		if not isLeader(g, actorId) then
			return "guild.noPermission"
		end
		g.recruitPublished, g.recruitMessage = published, text
		return nil
	end)
end

-- フラッグの参加範囲（マスター・サブリーダー）
function GuildStore.setScope(id: string, actorId: number, scope: string): (boolean, string?)
	return mutate(id, function(g)
		if not isLeader(g, actorId) then
			return "guild.noPermission"
		end
		if scope ~= "open" and scope ~= "members" then
			return "common.invalid"
		end
		g.scope = scope
		return nil
	end)
end

-- お知らせ（マスター・サブリーダー）。text は呼び出し側でフィルタ済みであること。"" で消す
function GuildStore.setNotice(id: string, actorId: number, text: string, now: number): (boolean, string?)
	if (utf8.len(text) or math.huge) > Config.Guild.NoticeMax then
		return false, "guild.noticeLength"
	end
	return mutate(id, function(g)
		if not isLeader(g, actorId) then
			return "guild.noPermission"
		end
		g.notice = if text == "" then nil else text
		g.noticeAt = now
		return nil
	end)
end

function GuildStore.setColor(id: string, userId: number, colorIndex: number): (boolean, string?)
	return mutate(id, function(g)
		if not isLeader(g, userId) then
			return "guild.noPermission"
		end
		if g.mark and g.mark.image then
			return "guild.noPermission"
		end
		local color = Progression.FlagColors[colorIndex]
		local level = Progression.levelFromXp(g.xp)
		if not color or color.level > level then
			return "guild.colorLocked"
		end
		g.colorIndex = colorIndex
		return nil
	end)
end

export type MatchResult = {
	xp: number,
	won: boolean,
	captures: number,
	points: number,
}

-- 並行した別サーバーの新しい合計を、遅れた保存で巻き戻さない。
local function saveRanking(store: OrderedDataStore?, id: string, points: number): boolean
	if not store then
		return false
	end
	for attempt = 1, RESULT_RETRIES do
		local ok = pcall(function()
			store:UpdateAsync(id, function(old: any)
				return math.max(old or 0, points)
			end)
		end)
		if ok then
			return true
		end
		if attempt < RESULT_RETRIES then
			task.wait(2 ^ attempt)
		end
	end
	return false
end

-- 試合結果を足す。matchId が同じ結果は一度しか反映しない（直近20件）。
-- 保存に失敗したら間隔をあけて数回やり直す。反映できた（または反映済みだった）ら true
-- 戻り値：反映できたか、できなかった理由（"dissolved"＝解散済みで捨ててよい／"failed"＝保存の障害でやり直しが要る）
function GuildStore.addResult(id: string, r: MatchResult, matchId: string?): (boolean, string?)
	local saved: Guild? = nil
	local dissolved = false
	for attempt = 1, RESULT_RETRIES do
		local ok, result = updateGuild(id, function(g)
			if not g or g.dissolved then
				dissolved = true
				return nil
			end
			dissolved = false
			local recent = g.recentMatches or {}
			if matchId and table.find(recent, matchId) then
				return g -- 反映済み（書き込みは同じ内容）
			end
			g.xp += r.xp
			g.stats.matches += 1
			g.stats.wins += if r.won then 1 else 0
			g.stats.captures += r.captures
			g.stats.points += r.points
			local week = Progression.weekNumber(os.time())
			if not g.weekly or g.weekly.week ~= week then
				g.weekly = { week = week, points = 0 }
			end
			local weekly = g.weekly :: { week: number, points: number }
			weekly.points += r.points
			if matchId then
				table.insert(recent, 1, matchId)
				while #recent > RECENT_MATCHES do
					table.remove(recent)
				end
				g.recentMatches = recent
			end
			return g
		end)
		if ok then
			saved = result
			break
		end
		if attempt < RESULT_RETRIES then
			task.wait(2 ^ attempt)
		end
	end
	if dissolved or (saved and saved.dissolved) then
		return false, "dissolved"
	end
	if not saved then
		warn(`[GuildStore] 試合結果を反映できませんでした: {id} {matchId or ""}`)
		return false, "failed"
	end
	local points = math.floor(saved.stats.points)
	local ranked = true
	if not memoryOnly then
		ranked = saveRanking(ranking, id, points)
	else
		memoryRanking[id] = math.max(memoryRanking[id] or 0, points)
	end
	-- 週間：その週の合計をそのまま書く（やり直しても値はずれない）
	local weekly = saved.weekly
	if weekly then
		local weekPoints = math.floor(weekly.points)
		if not memoryOnly then
			local weeklyRanked = saveRanking(weeklyStore(weekly.week), id, weekPoints)
			ranked = ranked and weeklyRanked
		else
			memoryWeekly[weekly.week] = memoryWeekly[weekly.week] or {}
			memoryWeekly[weekly.week][id] = math.max(memoryWeekly[weekly.week][id] or 0, weekPoints)
		end
	end
	if not ranked then
		warn(`[GuildStore] ランキング未反映（同じ試合IDで再送可能）: {id} {matchId or ""}`)
		return false, "failed"
	end
	return true, nil
end

-- 試合結果の順番待ち（12.6・16.4「試合結果と順位の回復」）：
-- 戦場で何度やり直しても反映できなかった結果を保存しておき、ロビーのサーバーが古い順に取り出して反映する。
-- 同じ試合の二重反映は addResult の試合ID（直近 RECENT_MATCHES 件）で防ぐ。遅れて反映した結果は、反映した時点の週に入る
local QUEUE_STORE, QUEUE_INDEX = "GuildResultQueue_v1", "GuildResultQueueIndex_v1"

local function queueKey(id: string, matchId: string): string
	return matchId .. "|" .. id
end

function GuildStore.queueResult(id: string, r: MatchResult, matchId: string): boolean
	if memoryOnly then
		return false
	end
	local key = queueKey(id, matchId)
	local ok = pcall(function()
		DataStoreService:GetDataStore(QUEUE_STORE):SetAsync(key, { id = id, result = r, matchId = matchId, at = os.time() })
		DataStoreService:GetOrderedDataStore(QUEUE_INDEX):SetAsync(key, os.time())
	end)
	if not ok then
		warn(`[GuildStore] 試合結果を順番待ちにも入れられませんでした: {key}`)
	end
	return ok
end

-- 順番待ちの様子（見張り用。14.2 #39）：残りの件数（最大 sample 件まで数える）と、一番古いものの経過秒
function GuildStore.queueStatus(sample: number): (number, number)
	if memoryOnly then
		return 0, 0
	end
	local count, oldest = 0, 0
	pcall(function()
		local page = DataStoreService:GetOrderedDataStore(QUEUE_INDEX):GetSortedAsync(true, sample):GetCurrentPage()
		count = #page
		if page[1] then
			oldest = math.max(0, os.time() - page[1].value)
		end
	end)
	return count, oldest
end

-- 順番待ちを古い順に最大 limit 件反映する。反映できた（または解散済みで捨てた）件数を返す
function GuildStore.drainQueue(limit: number): number
	if memoryOnly then
		return 0
	end
	local done = 0
	local ok, err = pcall(function()
		local index = DataStoreService:GetOrderedDataStore(QUEUE_INDEX)
		local store = DataStoreService:GetDataStore(QUEUE_STORE)
		local page = index:GetSortedAsync(true, limit):GetCurrentPage()
		for _, row in page do
			local entry = store:GetAsync(row.key)
			local finished = entry == nil
			if entry then
				local applied, why = GuildStore.addResult(entry.id, entry.result, entry.matchId)
				finished = applied or why == "dissolved"
			end
			if finished then
				store:RemoveAsync(row.key)
				index:RemoveAsync(row.key)
				done += 1
			end
		end
	end)
	if not ok then
		warn("[GuildStore] 順番待ちの反映に失敗:", err)
	end
	return done
end

-- 解散（設計書 11.5 D-3 の仮決定）：マスターだけ。ほかのメンバーがいないときだけできる。
-- 名前は解放し、ランキングから外す。記録（戦績）は残すが、どこからも見えなくなる
function GuildStore.dissolve(id: string, actorId: number): (boolean, string?)
	local existing, readOk = GuildStore.read(id, true)
	if not readOk then
		return false, "common.network"
	end
	if not existing or existing.dissolved then
		return false, "guild.notFound"
	end
	if existing.ownerId ~= actorId then
		return false, "guild.noPermission"
	end
	if existing.memberCount > 1 then
		return false, "guild.dissolveMembersLeft"
	end
	if existing.allianceId then
		local detached, detachErr = GuildStore.detachAlliance(id)
		if not detached and detachErr ~= "alliance.none" then
			return false, detachErr
		end
	end
	local name = ""
	local token: string? = nil
	local ok, err = mutate(id, function(g)
		if g.dissolved then
			return "guild.notFound"
		end
		if g.ownerId ~= actorId then
			return "guild.noPermission"
		end
		if g.memberCount > 1 then
			return "guild.dissolveMembersLeft"
		end
		name = g.name
		token = g.nameToken
		g.dissolved = true
		g.members = {}
		g.memberCount = 0
		g.pending = {}
		g.roles = {}
		g.perms = {}
		g.discussion = nil
		g.profileMessages = nil
		g.notice = nil
		g.noticeAt = nil
		g.recruitPublished = nil
		g.recruitMessage = nil
		g.allianceId = nil
		g.allies = nil
		g.allianceInvites = nil
		return nil
	end)
	if not ok then
		return false, err
	end
	releaseName(name, id, token)
	if ranking and not memoryOnly then
		local store = ranking :: OrderedDataStore
		pcall(function()
			store:RemoveAsync(id)
		end)
	end
	memoryRanking[id] = nil
	local week = Progression.weekNumber(os.time())
	local ws = weeklyStore(week)
	if ws then
		pcall(function()
			(ws :: OrderedDataStore):RemoveAsync(id)
		end)
	end
	if memoryWeekly[week] then
		memoryWeekly[week][id] = nil
	end
	return true, nil
end

-- 改名（設計書 11.5 D-3 の仮決定）：マスターだけ。前の改名から RenameCooldownDays 日たってから。
-- 新しい名前を先に予約し、変えられなかったら予約を戻す。name は呼び出し側でフィルタ済みであること
function GuildStore.rename(id: string, actorId: number, newName: string, now: number): (boolean, string?)
	newName = cleanName(newName)
	local len = utf8.len(newName) or 0
	if len < Config.Guild.NameMin or len > Config.Guild.NameMax then
		return false, "guild.nameLength"
	end
	local current = GuildStore.get(id, true)
	if not current or current.dissolved then
		return false, "guild.notFound"
	end
	if current.ownerId ~= actorId then
		return false, "guild.noPermission"
	end
	if nameKey(current.name) == nameKey(newName) then
		return false, "guild.nameSame"
	end
	local wait = (current.renamedAt or 0) + Config.Guild.RenameCooldownDays * 86400 - now
	if wait > 0 then
		return false, "guild.renameCooldown"
	end
	local reserved, token = reserveName(newName, id)
	if not reserved then
		return false, "guild.nameTaken"
	end
	local oldName = ""
	local oldToken: string? = nil
	local ok, err = mutate(id, function(g)
		if g.ownerId ~= actorId or g.dissolved then
			return "guild.noPermission"
		end
		-- 予約中に別サーバーが改名した場合も、最新レコードで制限する。
		if (g.renamedAt or 0) + Config.Guild.RenameCooldownDays * 86400 > now then
			return "guild.renameCooldown"
		end
		oldName = g.name
		oldToken = g.nameToken
		g.name = newName
		g.nameToken = token
		g.renamedAt = now
		return nil
	end)
	if not ok then
		-- 通信エラーは保存成功後の応答喪失も含むため予約を消さない。
		if err ~= "common.network" then
			releaseName(newName, id, token)
		end
		return false, err
	end
	releaseName(oldName, id, oldToken)
	return true, nil
end

-- 戦功の合計の上位（ロビーの掲示板に出す）
-- 同盟の相手のギルドの名前（ランキングで横に出す。設計書 4.7）
local function allyNames(g: Guild): { string }?
	local ids: { string } = g.allies or {}
	if #ids == 0 then
		return nil
	end
	local names = {}
	for _, a in ids do
		local other = GuildStore.get(a)
		table.insert(names, if other then other.name else a)
	end
	return names
end

export type RankEntry = { id: string, name: string, points: number, level: number, color: { number }, symbol: number?, image: number?, allies: { string }? }

-- 戦績掲示用：順位だけ読む。上位100ギルドのプロフィールを取得しない。
function GuildStore.rankOf(id: string): number?
	if not ensureStores() then
		return nil
	end
	if ranking and not memoryOnly then
		local ok, pages = pcall(function()
			return (ranking :: OrderedDataStore):GetSortedAsync(false, 100)
		end)
		if ok and pages then
			for i, row in (pages :: DataStorePages):GetCurrentPage() do
				if row.key == id then
					return i
				end
			end
		end
		return nil
	end
	local points = memoryRanking[id]
	if points == nil then
		return nil
	end
	local position = 1
	for otherId, otherPoints in memoryRanking do
		if otherPoints > points or (otherPoints == points and otherId < id) then
			position += 1
		end
	end
	return if position <= 100 then position else nil
end

-- weekly = true で今週の戦功（週間ランキング）
function GuildStore.topRanking(count: number, weekly: boolean?): { RankEntry }
	if not ensureStores() then
		return {}
	end
	local rows: { { key: string, value: number } } = {}
	local week = Progression.weekNumber(os.time())
	local source: OrderedDataStore? = if weekly then weeklyStore(week) else ranking
	local memorySource: { [string]: number } = if weekly then (memoryWeekly[week] or {}) else memoryRanking
	if source and not memoryOnly then
		local store = source :: OrderedDataStore
		local ok, pages = pcall(function()
			return store:GetSortedAsync(false, count)
		end)
		if ok and pages then
			for _, row in (pages :: DataStorePages):GetCurrentPage() do
				table.insert(rows, { key = row.key, value = row.value })
			end
		end
	else
		for id, pts in memorySource do
			table.insert(rows, { key = id, value = pts })
		end
		-- 同点はギルドID順（上位 count 件に入るギルドが、読み込むたびに変わらないように）
		table.sort(rows, function(a, b)
			if a.value ~= b.value then
				return a.value > b.value
			end
			return a.key < b.key
		end)
		while #rows > count do
			table.remove(rows)
		end
	end
	local list: { RankEntry } = {}
	for _, row in rows do
		local g = GuildStore.get(row.key)
		if g and not g.dissolved then
			local level = Progression.levelFromXp(g.xp)
			local color = Progression.FlagColors[g.colorIndex] or Progression.FlagColors[1]
			-- symbol はギルドマークの図柄（ロビーの上位ギルドの大旗に使う）
			table.insert(list, {
				id = g.id,
				name = g.name,
				points = row.value,
				level = level,
				color = color.rgb,
				symbol = if g.mark then g.mark.symbol else 1,
				image = if g.mark then g.mark.image else nil,
				allies = allyNames(g),
			})
		end
	end
	return list
end

export type RecruitEntry = {
	id: string,
	name: string,
	level: number,
	memberCount: number,
	memberCap: number,
	color: { number },
	mark: GuildMark,
	notice: string?,
}

local recruitmentCache: { at: number, revision: number, entries: { RecruitEntry } }? = nil
local function filterRecruits(entries: { RecruitEntry }, count: number, query: string?): { RecruitEntry }
	local result = {}
	local cleanQuery = if query and typeof(query) == "string" and query ~= "" then string.lower(string.match(query, "^%s*(.-)%s*$") or "") else nil
	for _, entry in entries do
		if cleanQuery == nil or cleanQuery == "" or string.find(string.lower(entry.name), cleanQuery, 1, true) ~= nil then
			table.insert(result, table.clone(entry))
			if #result >= count then
				break
			end
		end
	end
	return result
end

-- メンバー加入募集中のギルド一覧（設計書 11.1b ギルド募集掲示板・C-28 / ギルド名絞り込み C-34）
function GuildStore.recruiting(limit: number?, query: string?): { RecruitEntry }
	local count = math.clamp(math.floor(limit or 20), 1, 100)
	local cached = recruitmentCache
	if cached and cached.revision == recruitmentRevision and os.clock() - cached.at < 30 then
		return filterRecruits(cached.entries, count, query)
	end
	local entries: { RecruitEntry } = {}
	local candidates: { { id: string } } = {}
	local indexed: { [string]: boolean } = {}
	if not memoryOnly then
		local ok, pages = pcall(function()
			return recruitmentStore():GetSortedAsync(false, 100)
		end)
		if ok then
			for _, row in (pages :: DataStorePages):GetCurrentPage() do
				indexed[row.key] = true
				table.insert(candidates, { id = row.key })
			end
		end
	end
	-- 旧データは読み込んだ時点で索引へ移行する。既存ランキングも候補に残す。
	for _, rank in GuildStore.topRanking(50, false) do
		if not indexed[rank.id] then
			table.insert(candidates, { id = rank.id })
		end
	end
	local seen: { [string]: boolean } = {}
	for _, rank in candidates do
		seen[rank.id] = true
		local g = GuildStore.get(rank.id)
		if g and not g.dissolved then
			local level = Progression.levelFromXp(g.xp)
			local cap = Progression.memberCap(level)
			if g.memberCount < cap and g.recruitPublished == true then
				local color = Progression.FlagColors[g.colorIndex] or Progression.FlagColors[1]
				table.insert(entries, {
					id = g.id,
					name = g.name,
					level = level,
					memberCount = g.memberCount,
					memberCap = cap,
					color = color.rgb,
					mark = g.mark or { symbol = 1, bg = 1, color = g.colorIndex },
					notice = g.recruitMessage,
				})
			end
		end
	end
	for id, g in memory do
		if not seen[id] and not g.dissolved then
			local level = Progression.levelFromXp(g.xp)
			local cap = Progression.memberCap(level)
			if g.memberCount < cap and g.recruitPublished == true then
				local color = Progression.FlagColors[g.colorIndex] or Progression.FlagColors[1]
				table.insert(entries, {
					id = g.id,
					name = g.name,
					level = level,
					memberCount = g.memberCount,
					memberCap = cap,
					color = color.rgb,
					mark = g.mark or { symbol = 1, bg = 1, color = g.colorIndex },
					notice = g.recruitMessage,
				})
			end
		end
	end
	table.sort(entries, function(a, b)
		local aHasNotice = a.notice ~= nil and a.notice ~= ""
		local bHasNotice = b.notice ~= nil and b.notice ~= ""
		if aHasNotice ~= bHasNotice then
			return aHasNotice
		end
		if a.memberCount ~= b.memberCount then
			return a.memberCount > b.memberCount
		end
		return a.name < b.name
	end)
	recruitmentCache = { at = os.clock(), revision = recruitmentRevision, entries = entries }
	return filterRecruits(entries, count, query)
end

-- クライアントに見せる形
function GuildStore.summary(g: Guild): { [string]: any }
	local level, progress, need = Progression.levelFromXp(g.xp)
	local color = Progression.FlagColors[g.colorIndex] or Progression.FlagColors[1]
	local members = {}
	for uid, name in g.members do
		local userId = tonumber(uid) :: number
		local p: { [string]: boolean } = (g.perms and g.perms[uid]) or {}
		table.insert(members, {
			userId = userId,
			name = name,
			role = GuildStore.role(g, userId),
			publicProfile = require(script.Parent.PlayerStore).publicProfile(userId, g),
			open = p.open == true,
			approve = p.approve == true,
			report = p.report == true,
		})
	end
	local order = { master = 1, sub = 2, recruiter = 3, member = 4 }
	table.sort(members, function(a, b)
		if a.role ~= b.role then
			return order[a.role] < order[b.role]
		end
		return a.name < b.name
	end)
	local pending = {}
	local pendingMap: { [string]: { name: string, at: number, message: string? } } = g.pending or {}
	for uid, req in pendingMap do
		table.insert(pending, { userId = tonumber(uid), name = req.name, at = req.at, message = req.message })
	end
	table.sort(pending, function(a, b)
		return a.at < b.at
	end)
	return {
		id = g.id,
		name = g.name,
		colorIndex = g.colorIndex,
		color = color.rgb,
		ownerId = g.ownerId,
		memberCount = g.memberCount,
		renameReadyAt = (g.renamedAt or 0) + Config.Guild.RenameCooldownDays * 86400,
		notice = g.notice,
		recruitPublished = g.recruitPublished == true,
		recruitMessage = g.recruitMessage or "",
		discussion = g.discussion or {},
		noticeAt = g.noticeAt or 0,
		memberCap = Progression.memberCap(level),
		members = members,
		pending = pending,
		scope = g.scope or "open",
		mark = g.mark or { symbol = 1, bg = 1, color = g.colorIndex or 1 },
		ownerActiveAt = g.ownerActiveAt or g.createdAt,
		canPromote = (os.time() - (g.ownerActiveAt or g.createdAt)) >= Config.Guild.MasterInactivityDays * 86400,
		level = level,
		progress = progress,
		need = need,
		title = Progression.title(level),
		stats = g.stats,
		-- 同盟（設計書 4.7・#92）：相手のギルドの名前と、受け取った依頼
		allianceId = g.allianceId,
		allies = (function()
			local list = {}
			local allyIds: { string } = g.allies or {}
			for _, a in allyIds do
				local other = GuildStore.get(a)
				table.insert(list, { id = a, name = if other then other.name else a })
			end
			return list
		end)(),
		allianceInvites = (function()
			local list = {}
			local received: { [string]: { name: string, at: number, message: string? } } = g.allianceInvites or {}
			local currentAllies: { string } = g.allies or {}
			for fromId, inv in received do
				local fromGuild = GuildStore.get(fromId)
				if fromGuild and not fromGuild.dissolved and not table.find(currentAllies, fromId) then
					table.insert(list, { id = fromId, name = fromGuild.name, at = inv.at })
				end
			end
			table.sort(list, function(a, b)
				return a.at < b.at
			end)
			return list
		end)(),
	}
end

function GuildStore.newTempId(): string
	return "tmp_" .. string.sub(HttpService:GenerateGUID(false), 1, 8)
end

-- 同盟（設計書 4.7・#92） ----------------------------------------------------

local ALLIANCE_MAX = 3 -- 1つの同盟のギルドの数
local ALLIANCE_INVITES_MAX = 10 -- 1つのギルドが受け取っておける依頼の数

local function isLeaderRole(g: Guild, userId: number): boolean
	local r = GuildStore.role(g, userId)
	return r == "master" or r == "sub"
end

-- 同盟の全ギルドID（自分を含む）
function GuildStore.allianceMembers(g: Guild): { string }
	local list = { g.id }
	local allyIds: { string } = g.allies or {}
	for _, a in allyIds do
		if not table.find(list, a) then
			table.insert(list, a)
		end
	end
	return list
end

-- 同盟の依頼を出す：from の役職者が、to（加入するギルド）の役職者へ
function GuildStore.allianceInvite(fromId: string, actorId: number, toId: string): (boolean, string?)
	if fromId == toId or toId == "" then
		return false, "alliance.invalidTarget"
	end
	local from = GuildStore.get(fromId, true)
	if not from or from.dissolved then
		return false, "guild.notFound"
	end
	if not isLeaderRole(from, actorId) then
		return false, "guild.noPermission"
	end
	if #GuildStore.allianceMembers(from) >= ALLIANCE_MAX then
		return false, "alliance.full"
	end
	if table.find(from.allies or {}, toId) then
		return false, "alliance.already"
	end
	return mutate(toId, function(to)
		if to.dissolved then
			return "guild.notFound"
		end
		if to.allianceId then
			return "alliance.targetHasAlliance"
		end
		local invites: { [string]: { name: string, at: number, message: string? } } = to.allianceInvites or {}
		local count = 0
		for _ in invites do
			count += 1
		end
		if not invites[fromId] and count >= ALLIANCE_INVITES_MAX then
			return "alliance.tooManyInvites"
		end
		invites[fromId] = { name = from.name, at = os.time() }
		to.allianceInvites = invites
		return nil
	end)
end

-- 依頼を断る
function GuildStore.allianceDecline(toId: string, actorId: number, fromId: string): (boolean, string?)
	return mutate(toId, function(to)
		if not isLeaderRole(to, actorId) then
			return "guild.noPermission"
		end
		if not to.allianceInvites or not to.allianceInvites[fromId] then
			return "alliance.noInvite"
		end
		to.allianceInvites[fromId] = nil
		return nil
	end)
end

-- 依頼を受ける：to（受けるギルド）の役職者が、from の依頼を承認する。
-- 複数のギルドの記録を順に書き換える。途中で失敗したら、書き換えた分を戻す
function GuildStore.allianceAccept(toId: string, actorId: number, fromId: string): (boolean, string?)
	local to = GuildStore.get(toId, true)
	local from = GuildStore.get(fromId, true)
	if not to or to.dissolved or not from or from.dissolved then
		return false, "guild.notFound"
	end
	if not isLeaderRole(to, actorId) then
		return false, "guild.noPermission"
	end
	if not to.allianceInvites or not to.allianceInvites[fromId] then
		return false, "alliance.noInvite"
	end
	if to.allianceId then
		return false, "alliance.alreadyInAlliance"
	end
	local members = GuildStore.allianceMembers(from)
	if #members >= ALLIANCE_MAX then
		return false, "alliance.full"
	end
	local allianceId = from.allianceId or ("al_" .. string.sub(HttpService:GenerateGUID(false), 1, 8))
	-- 1) 受けるギルド：同盟に入る（依頼は消す）
	local others = table.clone(members)
	local okTo, whyTo = mutate(toId, function(g)
		if g.allianceId then
			return "alliance.alreadyInAlliance"
		end
		if not g.allianceInvites or not g.allianceInvites[fromId] then
			return "alliance.noInvite"
		end
		for _, mid in others do
			g.allianceInvites[mid] = nil
		end
		g.allianceId = allianceId
		g.allies = others
		return nil
	end)
	if not okTo then
		return false, whyTo
	end
	-- 2) すでに同盟にいるギルド（と依頼を出したギルド）に、新しい相手を足す
	local done: { string } = {}
	for _, mid in members do
		local ok, why = mutate(mid, function(g)
			if g.allianceId and g.allianceId ~= allianceId then
				return "alliance.changed"
			end
			local allies = g.allies or {}
			if #allies + 1 >= ALLIANCE_MAX then
				return "alliance.full"
			end
			g.allianceId = allianceId
			if not table.find(allies, toId) then
				table.insert(allies, toId)
			end
			g.allies = allies
			if g.allianceInvites then
				g.allianceInvites[toId] = nil
			end
			return nil
		end)
		if not ok then
			-- 戻す：受けたギルドと、足し終えたギルドから外す
			mutate(toId, function(g)
				if g.allianceId == allianceId then
					g.allianceId = nil
					g.allies = nil
				end
				return nil
			end)
			for _, d in done do
				mutate(d, function(g)
					local allies = g.allies or {}
					local i = table.find(allies, toId)
					if i then
						table.remove(allies, i)
					end
					g.allies = allies
					if #allies == 0 then
						g.allianceId = nil
						g.allies = nil
					end
					return nil
				end)
			end
			return false, why
		end
		table.insert(done, mid)
	end
	return true, nil
end

-- 同盟からそのギルドを外す（役職の確認はしない。解散したギルドにも使う）。残りが1ギルドになったら、その同盟はなくなる
type AllianceState = { id: string, allianceId: string?, allies: { string } }
local function sameAllianceState(g: Guild, state: AllianceState): boolean
	if g.allianceId ~= state.allianceId or #(g.allies or {}) ~= #state.allies then
		return false
	end
	for _, id in state.allies do
		if not table.find(g.allies or {}, id) then
			return false
		end
	end
	return true
end
function GuildStore.detachAlliance(gid: string): (boolean, string?)
	local g, readOk = GuildStore.read(gid, true)
	if not readOk then
		return false, "common.network"
	end
	if not g or not g.allianceId then
		return false, "alliance.none"
	end
	local allianceId = g.allianceId
	local ids: { string } = table.clone(g.allies or {})
	table.insert(ids, gid) -- Commit the departing guild last.
	local before: { [string]: AllianceState } = {}
	local after: { [string]: AllianceState } = {}
	local planned: { string } = {}
	for _, id in ids do
		local peer, fresh = GuildStore.read(id, true)
		if not fresh then
			return false, "common.network"
		end
		if peer and peer.allianceId == allianceId then
			before[id] = { id = id, allianceId = allianceId, allies = table.clone(peer.allies or {}) }
			local remaining: { string } = {}
			if id ~= gid then
				local currentAllies: { string } = peer.allies or {}
				for _, member in currentAllies do
					if member ~= gid then
						table.insert(remaining, member)
					end
				end
			end
			after[id] = { id = id, allianceId = if #remaining > 0 then allianceId else nil, allies = remaining }
			table.insert(planned, id)
		end
	end
	local done: { string } = {}
	for _, id in planned do
		local ok, why = mutate(id, function(peer)
			if not sameAllianceState(peer, before[id]) then
				return "alliance.changed"
			end
			peer.allianceId = after[id].allianceId
			peer.allies = if #after[id].allies > 0 then table.clone(after[id].allies) else nil
			return nil
		end)
		if not ok then
			-- Compensate only our own writes; never overwrite a concurrent alliance change.
			for i = #done, 1, -1 do
				local savedId = done[i]
				local restored = mutate(savedId, function(peer)
					if not sameAllianceState(peer, after[savedId]) then
						return "alliance.changed"
					end
					peer.allianceId = before[savedId].allianceId
					peer.allies = table.clone(before[savedId].allies)
					return nil
				end)
				if not restored then
					warn("[GuildStore] alliance compensation failed: " .. savedId)
				end
			end
			return false, why
		end
		table.insert(done, id)
	end
	return true, nil
end

-- 同盟から抜ける（自分のギルドだけ。マスターとサブマスター）
function GuildStore.allianceKick(gid: string, actorId: number, targetId: string): (boolean, string?)
	local g = GuildStore.get(gid, true)
	local target = GuildStore.get(targetId, true)
	if not g or g.dissolved or not target or target.dissolved then
		return false, "guild.notFound"
	end
	if not isLeaderRole(g, actorId) then
		return false, "guild.noPermission"
	end
	if targetId == gid or not g.allianceId or target.allianceId ~= g.allianceId or not table.find(g.allies or {}, targetId) then
		return false, "alliance.invalidTarget"
	end
	return GuildStore.detachAlliance(targetId)
end

function GuildStore.allianceLeave(gid: string, actorId: number): (boolean, string?)
	local g = GuildStore.get(gid, true)
	if not g or g.dissolved then
		return false, "guild.notFound"
	end
	if not isLeaderRole(g, actorId) then
		return false, "guild.noPermission"
	end
	return GuildStore.detachAlliance(gid)
end

-- 同盟を解消する（全ギルドが抜ける）
function GuildStore.allianceDissolve(gid: string, actorId: number): (boolean, string?)
	local g, readOk = GuildStore.read(gid, true)
	if not readOk then
		return false, "common.network"
	end
	if not g or g.dissolved then
		return false, "guild.notFound"
	end
	if not isLeaderRole(g, actorId) then
		return false, "guild.noPermission"
	end
	if not g.allianceId then
		return false, "alliance.none"
	end
	local allianceId = g.allianceId
	local ids: { string } = table.clone(g.allies or {})
	table.insert(ids, gid)
	local before: { [string]: AllianceState } = {}
	local planned: { string } = {}
	for _, id in ids do
		local peer, fresh = GuildStore.read(id, true)
		if not fresh then
			return false, "common.network"
		end
		if peer and peer.allianceId == allianceId then
			before[id] = { id = id, allianceId = allianceId, allies = table.clone(peer.allies or {}) }
			table.insert(planned, id)
		end
	end
	local done: { string } = {}
	for _, id in planned do
		local ok, why = mutate(id, function(peer)
			if not sameAllianceState(peer, before[id]) then
				return "alliance.changed"
			end
			peer.allianceId = nil
			peer.allies = nil
			return nil
		end)
		if not ok then
			for i = #done, 1, -1 do
				local savedId = done[i]
				mutate(savedId, function(peer)
					if peer.allianceId ~= nil or (peer.allies and #peer.allies > 0) then
						return "alliance.changed"
					end
					peer.allianceId = before[savedId].allianceId
					peer.allies = table.clone(before[savedId].allies)
					return nil
				end)
			end
			return false, why
		end
		table.insert(done, id)
	end
	return true, nil
end

return GuildStore
