--!strict
-- フラッグの募集と試合の開始（設計書 3・4.7・4.8・4.11・4.12・7）。
-- ・フラッグ（募集）は MemoryStore で全ロビーが共有する
-- ・フラッグを立てられるのは「フラッグを立てる」権限のある人（マスター・サブリーダーは全権）
-- ・参加範囲：open（傭兵も可）／members（ギルドのメンバーだけ）
-- ・通常・臨時チームとも20人。サーバー上限50人。
-- ・開始条件がそろったらカウントダウン。開始の判断は UpdateAsync のロックを取れた 1 か所だけ
-- ・テレポートは各ロビーが自分のプレイヤーの分だけ行う
-- ・進行中の大戦は戦場サーバーが書く状況を読み、途中参加に使う
-- 画面に出す文言は翻訳表のキーで返す（{ key, args }）

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MatchRules = require(Shared.MatchRules)
local AutoMatch = require(Shared.AutoMatch)
local Progression = require(Shared.Progression)

local Common = game:GetService("ServerScriptService"):WaitForChild("Common")
local MatchBridge = require(Common.MatchBridge)
local PlayerStore = require(Common.PlayerStore)
local GuildStore = require(Common.GuildStore)
local Travel = require(Common.Travel)
local Metrics = require(Common.Metrics)

local LobbyWorld = require(script.Parent.LobbyWorld)
local RoomService = require(script.Parent.RoomService)

local Matchmaker = {}

export type Message = { key: string, args: { [string]: any }? }

local myFlag: { [Player]: string } = {} -- このロビーのプレイヤーが参加しているフラッグ
local teleported: { [number]: boolean } = {}
local outgoingBattle: { [Player]: string } = {}
local flagsCache: { MatchBridge.Flag } = {}
local battlesCache: { MatchBridge.Battle } = {}
local countdownAt: number? = nil
local rankingCache: { GuildStore.RankEntry } = {}
local rankingBusy = false
local lastQueueWarn = -math.huge -- 試合結果の順番待ちの警告を最後に出した時刻（os.clock）
local weeklyCache: { GuildStore.RankEntry } = {}
-- フレンド（設計書 11.6 L-2 の仮決定：フレンドのいるフラッグに印を付ける）。
-- IsFriendsWith は待ちが発生するので、裏で調べて覚えておく（player → userId → フレンドか）
local friendCache: { [Player]: { [number]: { value: boolean, at: number } } } = {}
local FRIEND_RECHECK_SECONDS = 300 -- 途中でフレンドになった人も、しばらくすれば印が付く

local function refreshFriends()
	local ids: { number } = {}
	for _, f in flagsCache do
		for uid in f.members do
			table.insert(ids, tonumber(uid) :: number)
		end
	end
	for _, p in Players:GetPlayers() do
		local known = friendCache[p] or {}
		friendCache[p] = known
		for _, uid in ids do
			local entry = known[uid]
			if uid ~= p.UserId and (entry == nil or os.clock() - entry.at > FRIEND_RECHECK_SECONDS) then
				local ok, isFriend = pcall(function()
					return p:IsFriendsWith(uid)
				end)
				if ok then
					known[uid] = { value = isFriend == true, at = os.clock() }
				end
			end
		end
	end
end
-- このロビーで最近出撃した人の待ち時間（秒）。待ち時間の目安に使う（設計書 11.6 L-1）
local recentWaits: { number } = {}
local RECENT_WAITS = 20

local function waitEstimate(): number?
	if #recentWaits < 3 then
		return nil -- 少なすぎると目安にならない
	end
	local sorted = table.clone(recentWaits)
	table.sort(sorted)
	return sorted[math.ceil(#sorted / 2)]
end
local isStudio = RunService:IsStudio()

local changedEvent = Instance.new("BindableEvent")
Matchmaker.Changed = changedEvent.Event -- 掲示板の内容が変わった
local notifyHook: (Player, Message, string?) -> () = function(_player, _msg, _kind) end

function Matchmaker.setNotify(fn: (Player, Message, string?) -> ())
	notifyHook = fn
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function isOpen(f: MatchBridge.Flag): boolean
	return (f.scope or "open") == "open"
end

-- 募集効果が出ているか（「ギルドのメンバーだけ」のフラッグは優先表示しない）
local function boosted(f: MatchBridge.Flag): boolean
	return isOpen(f) and f.boostUntil > os.time()
end

local function flagInfo(f: MatchBridge.Flag): MatchRules.FlagInfo
	return {
		guildId = f.guildId,
		players = if f.readyAt and os.time() < f.readyAt then 0 else count(f.members),
		boost = if boosted(f) then 1 else 0,
		createdAt = f.createdAt,
	}
end

type Identity = { id: string, name: string, color: { number }, level: number?, temporary: boolean, scope: string }

-- プレイヤーが名乗るフラッグ（ギルドのフラッグ、または臨時フラッグ）
local function ownIdentity(player: Player): (Identity, GuildStore.Guild?)
	local data = PlayerStore.get(player)
	if data and data.guildId ~= "" then
		local g = GuildStore.get(data.guildId)
		if g then
			local color = Progression.FlagColors[g.colorIndex] or Progression.FlagColors[1]
			local level = Progression.levelFromXp(g.xp)
			-- 同盟に入っているギルドは、同盟として1つのチームで出撃する（設計書 4.7・#92）。名前は同盟のギルド名を並べる
			if g.allianceId then
				local ids = GuildStore.allianceMembers(g)
				table.sort(ids)
				local names = {}
				local firstColor = color.rgb
				for i, id in ids do
					local other = if id == g.id then g else GuildStore.get(id)
					table.insert(names, if other then other.name else id)
					if i == 1 and other then
						firstColor = (Progression.FlagColors[other.colorIndex] or Progression.FlagColors[1]).rgb
					end
				end
				return {
					id = g.allianceId,
					name = table.concat(names, " / "),
					color = firstColor,
					level = nil,
					temporary = false,
					scope = g.scope or "open",
				},
					g
			end
			return { id = g.id, name = g.name, color = color.rgb, level = level, temporary = false, scope = g.scope or "open" }, g
		end
	end
	-- ギルド未所属：臨時フラッグ。名前はRobloxの表示名（フィルタ済み）。表示は各言語で「〜の臨時旗」にする
	local palette = Progression.FlagColors
	local c = palette[(player.UserId % 4) + 1]
	return { id = "tmp_" .. player.UserId, name = player.DisplayName, color = c.rgb, level = nil, temporary = true, scope = "open" }, nil
end

function Matchmaker.flagOf(player: Player): string?
	return myFlag[player]
end

-- いま入っている部屋と、傭兵として入っているか（メンバーとして入っているなら false）
function Matchmaker.roomOf(player: Player): (string?, boolean)
	local gid = myFlag[player]
	if not gid then
		return nil, false
	end
	for _, f in flagsCache do
		if f.guildId == gid then
			local m = f.members[tostring(player.UserId)]
			return gid, m ~= nil and m.merc == true
		end
	end
	return gid, false
end

function Matchmaker.leaveFlag(player: Player)
	local gid = myFlag[player]
	if not gid then
		return
	end
	myFlag[player] = nil
	player:SetAttribute("Flag", nil)
	task.spawn(function()
		MatchBridge.updateFlag(gid, function(old: MatchBridge.Flag?): MatchBridge.Flag?
			if not old or old.status ~= "recruiting" then
				return nil
			end
			old.members[tostring(player.UserId)] = nil
			return old
		end)
		changedEvent:Fire()
	end)
end

-- フラッグに参加する。guildId が nil なら自分のフラッグ（なければ立てる）
-- ・選択中のギルド選択中は選択中のギルドだけ、無所属を選んだ人は傭兵・臨時チームとして参加
function Matchmaker.joinFlag(player: Player, guildId: string?): (boolean, string?, { [string]: any }?)
	local own, guild = ownIdentity(player)
	local data = PlayerStore.get(player)
	local inGuild = data ~= nil and data.guildId ~= ""
	local target = guildId or own.id
	if inGuild and target ~= own.id then
		return false, "flag.ownGuildOnly", nil
	end

	if myFlag[player] == target then
		if isStudio and Config.Lobby.StudioBattlePreview then
			task.spawn(function()
				require(script.Parent.StudioPreview).start()
			end)
		end
		return true, nil, nil
	end
	local canOpen = not inGuild or (guild ~= nil and GuildStore.can(guild, player.UserId, "open"))
	local cap = MatchRules.maxPerFlag(target)
	local reason: string? = nil
	local result = MatchBridge.updateFlag(target, function(old: MatchBridge.Flag?): MatchBridge.Flag?
		if old and old.status ~= "recruiting" then
			reason = "flag.launching"
			return nil
		end
		if old == nil then
			if target ~= own.id then
				reason = "flag.closed"
				return nil
			end
			if not canOpen then
				reason = "flag.noOpenPermission"
				return nil
			end
		end
		local f: MatchBridge.Flag = old
			or {
				guildId = target,
				name = own.name,
				color = own.color,
				level = own.level,
				temporary = own.temporary,
				scope = own.scope,
				members = {},
				createdAt = workspace:GetServerTimeNow(), -- 同じ秒に開いた部屋も、先に開いた順に扱う。
				boost = 0,
				boostUntil = 0,
				recruitCdUntil = 0,
				recruitQueue = {},
				status = "recruiting",
				accessCode = nil,
				privateServerId = nil,
				updatedAt = os.time(),
			}
		if not inGuild and not isOpen(f) then
			reason = "flag.membersOnly"
			return nil
		end
		if count(f.members) >= cap then
			reason = "flag.full"
			return nil
		end
		f.members[tostring(player.UserId)] = { lobby = game.JobId, name = player.DisplayName, at = os.time(), merc = not inGuild }
		return f
	end)
	if not result then
		return false, reason or "common.failed", nil
	end
	if myFlag[player] and myFlag[player] ~= target then
		Matchmaker.leaveFlag(player)
	end
	myFlag[player] = target
	player:SetAttribute("Flag", target)
	changedEvent:Fire()
	if isStudio and Config.Lobby.StudioBattlePreview then
		task.spawn(function()
			require(script.Parent.StudioPreview).start()
		end)
	end
	return true, nil, nil
end

-- 前の試合で同じチームだった本人だけを、同じ待合室/フラッグへ戻す。
function Matchmaker.resumeParty(player: Player): (boolean, string?)
	local room = RoomService.current()
	if not room or room.kind ~= "party" or not room.allowed or not room.allowed[tostring(player.UserId)] or not room.team then
		return false, nil
	end
	local team = room.team
	local target = if team.temporary then "tmp_" .. room.key else team.guildId
	local data = PlayerStore.get(player)
	if not data then
		return false, "common.loading"
	end
	local own = ownIdentity(player)
	local merc = team.temporary or team.mercenaries[tostring(player.UserId)] == true or own.id ~= team.guildId
	local departed = MatchBridge.getPartyBattle(room.key)
	if departed then
		local canFollow = false
		local why: string? = nil
		local seen = false
		for _, battle in MatchBridge.listBattles() do
			if battle.privateServerId == departed.privateServerId then
				seen = true
				local allowedFollow, _, reason = MatchRules.canJoin({
					remainingSeconds = battle.remainingSeconds,
					totalPlayers = battle.totalPlayers,
					flags = battle.flags,
					open = battle.open,
					autoClosed = battle.autoClosed,
				}, departed.guildId)
				canFollow, why = allowedFollow, reason
				break
			end
		end
		if not seen then
			local info = MatchBridge.getMatch(departed.privateServerId)
			canFollow = info ~= nil and os.time() - info.createdAt < Config.Match.ArrivalWaitSeconds + Config.Match.CountdownSeconds + 10
		end
		if canFollow then
			local ticket = table.clone(departed)
			ticket.mercenary, ticket.chosen, ticket.requeue = merc, true, true
			MatchBridge.setTicket(player.UserId, ticket)
			local sent = Travel.toBattle({ player }, ticket.accessCode)
			return sent, if sent then "rooms.nextJoining" else "room.failed"
		elseif seen then
			return false, why or "join.cutoff"
		end
	end
	local reason: string? = nil
	local updated = MatchBridge.updateFlag(target, function(old)
		if old and old.status ~= "recruiting" then
			reason = "flag.launching"
			return nil
		end
		local f: MatchBridge.Flag = old
			or {
				guildId = target,
				name = team.name,
				color = team.color,
				temporary = team.temporary,
				scope = if team.open then "open" else "members",
				members = {},
				createdAt = os.time(),
				boost = 0,
				boostUntil = 0,
				status = "recruiting",
				updatedAt = os.time(),
				readyAt = os.time() + 30,
			}
		if not f.members[tostring(player.UserId)] and count(f.members) >= MatchRules.maxPerFlag(target) then
			reason = "flag.full"
			return nil
		end
		f.partyKeys = f.partyKeys or {}
		(f.partyKeys :: { [string]: boolean })[room.key] = true
		f.members[tostring(player.UserId)] = { lobby = game.JobId, name = player.DisplayName, at = os.time(), merc = merc }
		return f
	end)
	if not updated then
		return false, reason or "common.network"
	end
	myFlag[player] = target
	player:SetAttribute("Flag", target)
	changedEvent:Fire()
	return true, "rooms.nextReady"
end

-- 自分のギルドの参加範囲が変わったら、募集中のフラッグにも反映する
function Matchmaker.refreshScope(guildId: string, scope: string)
	MatchBridge.updateFlag(guildId, function(old: MatchBridge.Flag?): MatchBridge.Flag?
		if not old or old.status ~= "recruiting" then
			return nil
		end
		old.scope = scope
		return old
	end)
	changedEvent:Fire()
end

-- 募集スキル（設計書 4.12）
--  ・使った人のクールタイム 3 分
--  ・ギルドの募集クールタイム中に使ったら、その人の効果は「順番待ち」になる（重ねがけはしない）
--  ・募集クールタイムが明けたとき、順番待ちの効果時間が残っていれば再び発動する（poll で行う）
-- 戻り値：成功したか、メッセージのキー
function Matchmaker.recruit(player: Player): (boolean, string?)
	local data = PlayerStore.get(player)
	if not data then
		return false, "common.loading"
	end
	if data.job ~= Config.Recruit.RequiredJob then
		return false, "recruit.bannermanOnly"
	end
	local gid = myFlag[player]
	if not gid then
		return false, "recruit.joinFirst"
	end
	local t = os.time()
	if data.recruitReadyAt > t then
		return false, "recruit.cooldown"
	end
	local outcome = "recruit.done"
	local updated = MatchBridge.updateFlag(gid, function(old: MatchBridge.Flag?): MatchBridge.Flag?
		if not old or old.status ~= "recruiting" then
			return nil
		end
		if not isOpen(old) then
			outcome = "recruit.membersOnly"
			return nil
		end
		old.recruitQueue = old.recruitQueue or {}
		if t < (old.recruitCdUntil or 0) then
			-- ギルドの募集クールタイム中：効果は順番待ち
			(old.recruitQueue :: { [string]: number })[tostring(player.UserId)] = t + Config.Recruit.DurationSeconds
			outcome = "recruit.queued"
		else
			old.boostUntil = t + Config.Recruit.DurationSeconds
			old.recruitCdUntil = t + Config.Recruit.GuildCooldownSeconds
		end
		return old
	end)
	if outcome == "recruit.membersOnly" then
		return false, outcome
	end
	if not updated then
		return false, "common.failed"
	end
	PlayerStore.update(player, function(d)
		d.recruitReadyAt = t + Config.Recruit.CooldownSeconds
	end)
	changedEvent:Fire()
	return true, outcome
end

-- 順番待ちの募集を、ギルドの募集クールタイムが明けたら発動する
local function processRecruitQueue(f: MatchBridge.Flag)
	local t = os.time()
	local queue = f.recruitQueue
	if f.status ~= "recruiting" or not queue or next(queue) == nil or t < (f.recruitCdUntil or 0) then
		return
	end
	task.spawn(MatchBridge.updateFlag, f.guildId, function(old: MatchBridge.Flag?): MatchBridge.Flag?
		if not old or old.status ~= "recruiting" or t < (old.recruitCdUntil or 0) then
			return nil
		end
		local q = (old.recruitQueue or {}) :: { [string]: number }
		local bestUid: string? = nil
		local bestUntil = t
		for uid, untilAt in q do
			if untilAt <= t then
				q[uid] = nil -- 効果時間が切れた順番待ちは消す
			elseif untilAt > bestUntil then
				bestUid, bestUntil = uid, untilAt
			end
		end
		if bestUid and isOpen(old) then
			-- 改めて発動する（効果は通常どおり 3 分）
			q[bestUid] = nil
			old.boostUntil = t + Config.Recruit.DurationSeconds
			old.recruitCdUntil = t + Config.Recruit.GuildCooldownSeconds
		end
		old.recruitQueue = q
		return old
	end)
end

-- 途中参加（設計書 4.11、11.1b）
function Matchmaker.joinBattle(player: Player, privateServerId: string): (boolean, string?, { [string]: any }?)
	local battle: MatchBridge.Battle? = nil
	for _, b in battlesCache do
		if b.privateServerId == privateServerId then
			battle = b
		end
	end
	if not battle then
		return false, "battle.notFound", nil
	end
	local b = battle :: MatchBridge.Battle
	local data = PlayerStore.get(player)
	local inGuild = data ~= nil and data.guildId ~= ""
	local own = ownIdentity(player)
	local want: string? = if inGuild then own.id else nil
	local ok, flag, reason = MatchRules.canJoin({ remainingSeconds = b.remainingSeconds, totalPlayers = b.totalPlayers, flags = b.flags, open = b.open }, want)
	if not ok or not flag then
		return false, reason, nil
	end

	local name, color = own.name, own.color
	if flag ~= own.id then
		name = b.names[flag] or "?"
		color = { 200, 200, 200 } -- 既存のフラッグなので戦場側の情報が使われる
	end
	Matchmaker.leaveFlag(player)
	MatchBridge.setTicket(player.UserId, {
		privateServerId = b.privateServerId,
		guildId = flag,
		guildName = name,
		color = color,
		mercenary = not inGuild,
		temporary = flag == own.id and own.temporary,
		open = own.scope == "open",
	})
	if not Travel.toBattle({ player }, b.accessCode) then
		return false, if isStudio then "notify.noTeleportInStudio" else "battle.teleportFailed", nil
	end
	return true, nil, nil
end

-- 出撃（設計書4.8）：既存の自陣営へ合流し、それ以外は最古の自動受付中の戦場へ。
-- 無所属の陣営もサーバーが決める。参加できる戦場がなければ新規出撃の名簿へ。
-- 戻り値：成功したか、メッセージのキー
function Matchmaker.sortie(player: Player): (boolean, string?)
	local data = PlayerStore.get(player)
	if not data then
		return false, "common.loading"
	end
	local own = ownIdentity(player)
	local inGuild = data.guildId ~= ""
	local battles = MatchBridge.listBattles()
	-- 更新前の戦場にも作成時刻は対戦名簿にある。定期通知の時刻で古さを並べない。
	for _, b in battles do
		if not b.createdAt then
			local metadata = MatchBridge.getMatch(b.privateServerId)
			if metadata then
				b.createdAt = metadata.createdAt
			end
		end
	end
	table.sort(battles, function(a, b)
		local ta, tb = a.createdAt or a.updatedAt, b.createdAt or b.updatedAt
		return if ta ~= tb then ta < tb else a.privateServerId < b.privateServerId
	end)
	local function enter(b: MatchBridge.Battle): (boolean, string?)
		local reserved, choice = MatchBridge.reserveBattle(b.privateServerId, player.UserId, if inGuild then own.id else nil, own.scope == "open")
		if not reserved or not choice then
			return false, "join.full"
		end
		Matchmaker.leaveFlag(player)
		local temp = choice.temporary
		MatchBridge.setTicket(player.UserId, {
			privateServerId = b.privateServerId,
			guildId = if inGuild then own.id else choice.guildId,
			guildName = if inGuild then own.name elseif temp then (MatchRules.tempLetterOf(choice.guildId) or "A") else (b.names[choice.guildId] or "?"),
			color = own.color,
			mercenary = not inGuild,
			automatic = true,
			temporary = temp,
			open = own.scope == "open",
		})
		outgoingBattle[player] = b.privateServerId
		if not Travel.toBattle({ player }, b.accessCode) then
			MatchBridge.releaseBattle(b.privateServerId, player.UserId)
			outgoingBattle[player] = nil
			return false, "battle.teleportFailed"
		end
		return true, "sortie.joining"
	end
	if inGuild then
		for _, b in battles do
			if b.flags[own.id] ~= nil then
				return enter(b)
			end
		end
	end
	for _, b in battles do
		local remaining = b.remainingSeconds - math.max(0, os.time() - b.updatedAt)
		if not b.autoClosed and remaining > Config.Match.JoinCutoffSeconds and b.totalPlayers < Config.Server.NewTeamJoinLimit then
			local ok, why = enter(b)
			if ok then
				return ok, why
			end
			if why == "battle.teleportFailed" then
				return false, why
			end
		end
	end
	local ok, why = Matchmaker.joinFlag(player, nil)
	return ok, if ok then "sortie.newRoom" else why
end

-- 無所属の人が、部屋（戦場）と参加先を選んで入る（設計書 4.11）。target は部屋の中のチームID（臨時は "tmp_A"〜"tmp_E"）
function Matchmaker.joinBattleAs(player: Player, privateServerId: string, target: string): (boolean, string?)
	local data = PlayerStore.get(player)
	if not data then
		return false, "common.loading"
	end
	if data.guildId ~= "" then
		return false, "flag.ownGuildOnly" -- 選択中のギルドを選んでいる人は、選択中のギルドのチームとしてだけ出撃する
	end
	local battle: MatchBridge.Battle? = nil
	for _, b in battlesCache do
		if b.privateServerId == privateServerId then
			battle = b
		end
	end
	if not battle then
		return false, "battle.notFound"
	end
	local b = battle :: MatchBridge.Battle
	local ok, reason = MatchRules.canJoinAs({ remainingSeconds = b.remainingSeconds, totalPlayers = b.totalPlayers, flags = b.flags, open = b.open }, target)
	if not ok then
		return false, reason
	end
	local letter = MatchRules.tempLetterOf(target)
	Matchmaker.leaveFlag(player)
	MatchBridge.setTicket(player.UserId, {
		privateServerId = b.privateServerId,
		guildId = target,
		guildName = if letter then letter else (b.names[target] or "?"),
		color = if letter then Progression.FlagColors[(table.find(MatchRules.TempLetters, letter) or 1) + 3].rgb else { 200, 200, 200 },
		mercenary = true,
		chosen = true, -- 参加先を選んだ（戦場側でもこの参加先に入れる）
		temporary = letter ~= nil,
		open = true,
	})
	if not Travel.toBattle({ player }, b.accessCode) then
		return false, if isStudio then "notify.noTeleportInStudio" else "battle.teleportFailed"
	end
	return true, nil
end

-- 試合を始める（ロックを取れたロビーだけが呼ぶ）
local function launch(flags: { MatchBridge.Flag })
	local infos = {}
	local byId: { [string]: MatchBridge.Flag } = {}
	for _, f in flags do
		if f.status == "recruiting" then
			table.insert(infos, flagInfo(f))
			byId[f.guildId] = f
		end
	end
	local selected = MatchRules.selectFlags(infos)
	if not MatchRules.canStart(selected) then
		return
	end
	if isStudio or Config.BattlePlaceId == 0 then
		for _, p in Players:GetPlayers() do
			if myFlag[p] and byId[myFlag[p]] then
				notifyHook(p, { key = "notify.readyInStudio" }, "info")
			end
		end
		MatchBridge.clearCountdown()
		return
	end
	local ok, accessCode, privateServerId = pcall(function()
		return TeleportService:ReserveServer(Config.BattlePlaceId)
	end)
	if not ok then
		warn("[Matchmaker] ReserveServer 失敗:", accessCode)
		return
	end
	-- Freeze each source roster atomically before planning capacity. UpdateAsync may retry;
	-- its callback must never append to the external match roster or increment counters.
	local frozen: { [string]: MatchBridge.Flag } = {}
	for _, sel in selected do
		local f = MatchBridge.updateFlag(sel.guildId, function(old)
			if not old or old.status ~= "recruiting" then
				return nil
			end
			old.status = "allocating"
			old.privateServerId = privateServerId :: string
			old.allocateUntil = os.time() + 60
			return old
		end)
		if f then
			frozen[sel.guildId] = f
		end
	end
	local function unfreeze(gid: string)
		MatchBridge.updateFlag(gid, function(old)
			if not old or old.status ~= "allocating" or old.privateServerId ~= privateServerId then
				return nil
			end
			old.status, old.privateServerId, old.allocateUntil = "recruiting", nil, nil
			return old
		end)
	end
	byId = frozen
	local info: MatchBridge.MatchInfo = {
		matchId = HttpService:GenerateGUID(false),
		accessCode = accessCode :: string,
		seed = math.random(1, 2 ^ 30),
		createdAt = os.time(),
		flags = {},
		members = {},
		mercenaries = {},
	}
	local sourceTargets: { [string]: string } = {}
	local corps = require(game.ReplicatedStorage.Shared.CorpsRules)
	local counts: { [string]: number } = corps.seed({}, {})
	local open: { [string]: boolean } = {}
	info.initialOwner = corps.Defender
	for _, id in corps.Order do
		local team = corps.definition(id)
		info.flags[id] = { name = team.name, color = team.rgb, temporary = true, open = true }
		open[id] = true
	end
	local total = 0
	local accepted = {}
	for _, sel in selected do
		local f = byId[sel.guildId]
		if not f then
			continue
		end
		local choice = AutoMatch.choose({
			remainingSeconds = Config.Match.DurationSeconds,
			totalPlayers = total,
			flags = counts,
			open = open,
		}, if f.temporary then nil else f.guildId, isOpen(f), nil, count(f.members))
		if choice then
			if choice.replaces then
				local old = choice.replaces
				if info.initialOwner == old then
					info.initialOwner = choice.guildId
				end
				counts[choice.guildId] = (counts[choice.guildId] or 0) + (counts[old] or 0)
				counts[old], open[old], info.flags[old] = nil, nil, nil
				for uid, gid in info.members do
					if gid == old then
						info.members[uid] = choice.guildId
					end
				end
				for source, gid in sourceTargets do
					if gid == old then
						sourceTargets[source] = choice.guildId
					end
				end
			end
			local gid = choice.guildId
			sourceTargets[f.guildId] = gid
			counts[gid] = (counts[gid] or 0) + count(f.members)
			if not f.temporary then
				open[gid] = isOpen(f)
			elseif open[gid] == nil then
				open[gid] = true
			end
			if not info.flags[gid] then
				info.flags[gid] = {
					name = if choice.temporary then (MatchRules.tempLetterOf(gid) or "A") else f.name,
					color = f.color,
					temporary = choice.temporary,
					open = open[gid],
				}
			end
			for uid, member in f.members do
				info.members[uid] = gid
				if member.merc or f.temporary then
					info.mercenaries[uid] = true
				end
			end
			total += count(f.members)
			table.insert(accepted, sel)
		end
	end
	selected = accepted
	for gid in frozen do
		if not sourceTargets[gid] then
			unfreeze(gid)
		end
	end
	if total == 0 then
		return
	end
	local pending: any = {}
	local zeroCounts: { [string]: number } = {}
	local names: { [string]: string } = {}
	for gid, f in info.flags do
		zeroCounts[gid], names[gid] = 0, f.name
	end
	for uid, gid in info.members do
		pending[uid] = { guildId = gid, at = os.time(), open = open[gid] }
	end
	MatchBridge.setMatch(privateServerId :: string, info)
	MatchBridge.publishBattle({
		privateServerId = privateServerId :: string,
		matchId = info.matchId,
		accessCode = accessCode :: string,
		remainingSeconds = Config.Match.DurationSeconds,
		totalPlayers = 0,
		flags = zeroCounts,
		names = names,
		open = open,
		updatedAt = os.time(),
		createdAt = info.createdAt,
		pending = pending,
	})
	MatchBridge.setMatch(privateServerId :: string, info)
	-- フラッグに入ってから出撃するまでの待ち時間（設計書 11.10 O-2）
	for _, sel in selected do
		for uid, m in byId[sel.guildId].members do
			local p = Players:GetPlayerByUserId(tonumber(uid) :: number)
			if p and m.lobby == game.JobId then
				Metrics.event(p, "FlagWaitSeconds", os.time() - m.at)
				table.insert(recentWaits, os.time() - m.at)
				if #recentWaits > RECENT_WAITS then
					table.remove(recentWaits, 1)
				end
			end
		end
	end
	for gid, targetId in sourceTargets do
		local launched = MatchBridge.updateFlag(gid, function(old: MatchBridge.Flag?): MatchBridge.Flag?
			if not old or old.status ~= "allocating" or old.privateServerId ~= privateServerId then
				return nil
			end
			old.allocateUntil = nil
			old.status = "launching"
			old.accessCode = accessCode :: string
			old.privateServerId = privateServerId :: string
			return old
		end)
		if launched and launched.partyKeys then
			for key in launched.partyKeys do
				MatchBridge.setPartyBattle(key, {
					privateServerId = privateServerId :: string,
					accessCode = accessCode :: string,
					guildId = targetId,
					guildName = info.flags[targetId].name,
					color = info.flags[targetId].color,
					temporary = info.flags[targetId].temporary,
					open = info.flags[targetId].open,
					mercenary = false,
				})
			end
		end
	end
	MatchBridge.setMatch(privateServerId :: string, info)
	MatchBridge.clearCountdown()
	task.delay(25, function()
		for gid in sourceTargets do
			MatchBridge.updateFlag(gid, function(old: MatchBridge.Flag?): MatchBridge.Flag?
				if old and old.status == "launching" and old.privateServerId == privateServerId then
					old.members = {}
					return old
				end
				return nil
			end)
		end
	end)
end

-- 待合にいるこのロビーの人を、すでに受付中の戦場へ出撃し直す。だれかを送ったら true
local function redirectWaiting(flags: { MatchBridge.Flag }, present: { [string]: Player }): boolean
	local open = false
	for _, b in MatchBridge.listBattles() do
		local remaining = b.remainingSeconds - math.max(0, os.time() - b.updatedAt)
		if not b.autoClosed and remaining > Config.Match.JoinCutoffSeconds and b.totalPlayers < Config.Server.NewTeamJoinLimit then
			open = true
			break
		end
	end
	if not open then
		return false
	end
	local moved = false
	for _, f in flags do
		if f.status == "recruiting" then
			for uid, m in f.members do
				local p = present[uid]
				if p and m.lobby == game.JobId and myFlag[p] == f.guildId and not teleported[p.UserId] then
					local ok, why = Matchmaker.sortie(p)
					if ok and why == "sortie.joining" then
						moved = true
						notifyHook(p, { key = "notify.launch" }, "info")
					end
				end
			end
		end
	end
	return moved
end

local function poll()
	if workspace:GetAttribute("StudioBattle") then
		return
	end
	local flags = MatchBridge.listFlags()
	local present: { [string]: Player } = {}
	for _, p in Players:GetPlayers() do
		present[tostring(p.UserId)] = p
	end

	for _, f in flags do
		-- 出撃：このロビーのメンバーをテレポート
		if f.status == "launching" and f.accessCode then
			local group = {}
			for uid, m in f.members do
				local p = present[uid]
				if m.lobby == game.JobId and p and not teleported[p.UserId] then
					teleported[p.UserId] = true
					if f.privateServerId then
						outgoingBattle[p] = f.privateServerId
					end
					-- 移動に失敗したときに備えて、しばらくしたら再参加できるようにする
					task.delay(60, function()
						teleported[p.UserId] = nil
					end)
					myFlag[p] = nil
					table.insert(group, p)
					notifyHook(p, { key = "notify.launch" }, "info")
				end
			end
			if #group > 0 then
				task.spawn(Travel.toBattle, group, f.accessCode)
			end
		elseif f.status == "allocating" and (f.allocateUntil or 0) <= os.time() then
			-- A worker that failed mid-allocation cannot leave this queue frozen indefinitely.
			MatchBridge.updateFlag(f.guildId, function(old)
				if not old or old.status ~= "allocating" or (old.allocateUntil or 0) > os.time() then
					return nil
				end
				old.status, old.privateServerId, old.allocateUntil = "recruiting", nil, nil
				return old
			end)
		elseif f.status == "recruiting" then
			processRecruitQueue(f)
			-- いなくなったメンバーを外し、期限を延ばす
			local stale = false
			local mine = false
			for uid, m in f.members do
				if m.lobby == game.JobId then
					mine = true
					if not present[uid] or myFlag[present[uid]] ~= f.guildId then
						stale = true
					end
				end
			end
			if stale or (mine and os.time() - f.updatedAt > 30) then
				task.spawn(MatchBridge.updateFlag, f.guildId, function(old: MatchBridge.Flag?): MatchBridge.Flag?
					if not old or old.status ~= "recruiting" then
						return nil
					end
					for uid, m in old.members do
						if m.lobby == game.JobId and (not present[uid] or myFlag[present[uid]] ~= old.guildId) then
							old.members[uid] = nil
						end
					end
					return old
				end)
			end
		end
	end

	-- 開始の判断
	local infos = {}
	for _, f in flags do
		if f.status == "recruiting" then
			table.insert(infos, flagInfo(f))
		end
	end
	-- 11/14 Claude（A/B実機）：ほかの人の戦場を作っている数秒の間に出撃した人は、名簿にまだないその戦場を見つけられず、
	-- 自分の待合から別の戦場が作られて1人ずつに分かれた。新しく作る前に、受付中の戦場ができていればそこへ出撃し直す。
	if MatchRules.canStart(infos) and redirectWaiting(flags, present) then
		flagsCache = flags
		battlesCache = MatchBridge.listBattles()
		changedEvent:Fire()
		return
	end
	if MatchRules.canStart(infos) then
		countdownAt = MatchBridge.ensureCountdown(Config.Match.LobbyCountdownSeconds)
		if countdownAt and os.time() >= countdownAt then
			if MatchBridge.tryLock(game.JobId, 20) then
				launch(flags)
				MatchBridge.unlock()
				countdownAt = nil
			end
		end
	else
		if MatchBridge.getCountdown() then
			MatchBridge.clearCountdown()
		end
		countdownAt = nil
	end

	flagsCache = flags
	battlesCache = MatchBridge.listBattles()

	changedEvent:Fire()
end

-- 入口のフラッグ：傭兵も参加できるフラッグだけ。募集効果のあるフラッグほど選ばれやすい
local function refreshEntrances()
	local candidates = {}
	local weights = {}
	for _, f in flagsCache do
		if f.status == "recruiting" and count(f.members) > 0 and isOpen(f) then
			table.insert(candidates, f)
			table.insert(weights, if boosted(f) then 3 else 1)
		end
	end
	local rng = Random.new()
	for i = 1, Config.Lobby.EntranceCount do
		if #candidates == 0 then
			LobbyWorld.setEntrance(i, nil)
		else
			local total = 0
			for _, w in weights do
				total += w
			end
			local r = rng:NextNumber() * total
			local idx = #candidates
			for j, w in weights do
				r -= w
				if r < 0 then
					idx = j
					break
				end
			end
			local f = table.remove(candidates, idx) :: MatchBridge.Flag
			table.remove(weights, idx)
			LobbyWorld.setEntrance(i, { guildId = f.guildId, name = f.name, color = f.color, players = count(f.members), temporary = f.temporary == true })
		end
	end
end

-- 掲示板の内容（プレイヤーごとに「自分のフラッグ」「参加できるか」を付ける）
function Matchmaker.boardFor(player: Player): { [string]: any }
	local flags = {}
	local sorted = {}
	for _, f in flagsCache do
		if f.status == "recruiting" and count(f.members) > 0 then
			table.insert(sorted, f)
		end
	end
	table.sort(sorted, function(a, b)
		return MatchRules.boardOrder(flagInfo(a), flagInfo(b))
	end)
	local data = PlayerStore.get(player)
	local inGuild = data ~= nil and data.guildId ~= ""
	for _, f in sorted do
		local cap = MatchRules.maxPerFlag(f.guildId)
		local names = {}
		local friends = friendCache[player] or {}
		local hasFriend = false
		for uid, m in f.members do
			table.insert(names, m.name)
			local entry = friends[tonumber(uid) :: number]
			if entry and entry.value then
				hasFriend = true
			end
		end
		table.sort(names)
		local info = flagInfo(f)
		local joinable = if inGuild then (data ~= nil and f.guildId == data.guildId) else isOpen(f)
		table.insert(flags, {
			guildId = f.guildId,
			name = f.name,
			temporary = f.temporary == true,
			color = f.color,
			level = f.level,
			scope = f.scope or "open",
			players = info.players,
			cap = cap,
			boosted = info.boost == 1,
			members = names,
			mine = myFlag[player] == f.guildId,
			friend = hasFriend,
			canJoin = joinable and info.players < cap,
		})
	end
	local battles = {}
	for _, b in battlesCache do
		local want: string? = if inGuild and data then data.guildId else nil
		local ok, _, reason = MatchRules.canJoin({ remainingSeconds = b.remainingSeconds, totalPlayers = b.totalPlayers, flags = b.flags, open = b.open }, want)
		local list = {}
		for gid, n in b.flags do
			table.insert(list, { name = b.names[gid] or "?", players = n, owner = b.owner == gid })
		end
		-- 同じ人数なら名前順（並びが更新のたびに入れ替わらないように）
		table.sort(list, function(x, y)
			if x.players ~= y.players then
				return x.players > y.players
			end
			return x.name < y.name
		end)
		-- 無所属の人が選べる参加先（設計書 4.11）：傭兵を受け入れているギルド、臨時ギルド A〜E
		local targets = {}
		if not inGuild then
			local info = { remainingSeconds = b.remainingSeconds, totalPlayers = b.totalPlayers, flags = b.flags, open = b.open }
			for gid, n in b.flags do
				if not MatchRules.tempLetterOf(gid) and (b.open == nil or b.open[gid] ~= false) then
					local can = MatchRules.canJoinAs(info, gid)
					table.insert(targets, { id = gid, name = b.names[gid] or "?", players = n, cap = MatchRules.maxPerFlag(gid), canJoin = can })
				end
			end
			table.sort(targets, function(x, y)
				return x.name < y.name
			end)
			for _, letter in MatchRules.TempLetters do
				local id = MatchRules.tempTeamId(letter)
				local can = MatchRules.canJoinAs(info, id)
				table.insert(targets, { id = id, name = letter, temporary = true, players = b.flags[id] or 0, cap = MatchRules.maxPerFlag(id), canJoin = can })
			end
		end
		table.insert(battles, {
			id = b.privateServerId,
			remaining = b.remainingSeconds,
			total = b.totalPlayers,
			flags = list,
			ownerName = if b.owner then b.names[b.owner] else nil,
			canJoin = ok,
			reason = reason,
			targets = targets,
		})
	end
	local totalPlayers = 0
	for _, f in flags do
		totalPlayers += f.players
	end
	return {
		flags = flags,
		battles = battles,
		-- 開始条件の進み具合と、最近の待ち時間の目安（設計書 11.6 L-1 の仮決定）
		progress = { flags = #flags, players = totalPlayers, needFlags = Config.Match.MinFlags, needPlayers = Config.Match.MinTotalPlayers },
		waitEstimate = waitEstimate(),
		countdownAt = countdownAt,
		myFlag = myFlag[player],
		ranking = rankingCache,
		weeklyRanking = weeklyCache,
	}
end

function Matchmaker.entranceFlag(index: number): string?
	local e = LobbyWorld.entrances()[index]
	return if e then e.guildId else nil
end

function Matchmaker.start()
	Travel.Failed:Connect(function(player: Player, placeId: number)
		if placeId ~= Config.BattlePlaceId then
			return
		end
		local target = outgoingBattle[player]
		if target then
			MatchBridge.releaseBattle(target, player.UserId)
			outgoingBattle[player] = nil
		end
		teleported[player.UserId], myFlag[player] = nil, nil
		local gid = player:GetAttribute("Flag")
		player:SetAttribute("Flag", nil)
		if typeof(gid) == "string" then
			MatchBridge.updateFlag(gid, function(old: MatchBridge.Flag?): MatchBridge.Flag?
				if not old then
					return nil
				end
				old.members[tostring(player.UserId)] = nil
				return old
			end)
		end
		changedEvent:Fire()
	end)
	task.spawn(function()
		while true do
			task.wait(10)
			xpcall(refreshFriends, function(err)
				warn("[Matchmaker] フレンドの確認に失敗:", err)
			end)
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		outgoingBattle[p] = nil -- Successful departures retain their reservation until acknowledged.
		friendCache[p] = nil
		if myFlag[p] then
			local gid = myFlag[p]
			myFlag[p] = nil
			MatchBridge.updateFlag(gid, function(old: MatchBridge.Flag?): MatchBridge.Flag?
				if not old or old.status ~= "recruiting" then
					return nil
				end
				old.members[tostring(p.UserId)] = nil
				return old
			end)
		end
		teleported[p.UserId] = nil
	end)
	task.spawn(function()
		local n = 0
		while true do
			local ok, err = pcall(function()
				poll()
			end)
			if not ok then
				warn("[Matchmaker]", err)
			end
			n += 1
			if n % 3 == 1 then
				pcall(refreshEntrances)
			end
			if n % 20 == 1 then
				-- 戦場で反映できなかった試合結果の順番待ちを、少しずつ反映する（12.6・16.4）。
				-- 残りが多い・古いものが残っているときは警告する（保存の障害が続いている合図。14.2 #39）
				task.spawn(function()
					GuildStore.drainQueue(5)
					local count, oldest = GuildStore.queueStatus(Config.Guild.ResultQueueWarnCount)
					local t = os.clock()
					if (count >= Config.Guild.ResultQueueWarnCount or oldest >= Config.Guild.ResultQueueWarnAgeSeconds) and t - lastQueueWarn >= 600 then
						lastQueueWarn = t
						warn(
							`[Matchmaker] 試合結果の順番待ちが反映しきれていません：残り {count} 件以上・一番古いもの {math.floor(
								oldest / 60
							)} 分前`
						)
					end
				end)
				if not rankingBusy then
					rankingBusy = true
					task.spawn(function()
						local got, list = pcall(GuildStore.topRanking, 12)
						if got then
							rankingCache = list
							-- 外周の12枠に累計ランキングを掲げる（設計書 #120）。
							LobbyWorld.setRankBanners(list)
						end
						local gotWeek, weekList = pcall(GuildStore.topRanking, 10, true)
						if gotWeek then
							weeklyCache = weekList
							LobbyWorld.setRankBanners(weekList, true)
						end
						rankingBusy = false
					end)
				end
			end
			task.wait(Config.Lobby.PollSeconds)
		end
	end)
end

return Matchmaker
