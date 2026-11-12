--!strict
-- ロビーの操作の受け付けと、クライアントへの状態の送信。
-- クライアントからは LobbyRequest(action, payload) で頼み、結果は { ok, message = { key, args }, ... } で返す。
-- 文言は翻訳表のキーで返し、クライアントが各言語で表示する（設計書 5：言語）。

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Release = require(Shared.ContentRelease)
local Net = require(Shared.Net)
local Gacha = require(Shared.Gacha)
local Loadout = require(Shared.Loadout)
local Progression = require(Shared.Progression)
local Quests = require(Shared.Quests)
local Jobs = require(Shared.Data.Jobs)

local Common = game:GetService("ServerScriptService"):WaitForChild("Common")
local GuardLog = require(Common.GuardLog)
local PlayerStore = require(Common.PlayerStore)
local GuildStore = require(Common.GuildStore)
local GuildChat = require(Common.GuildChat)
local TextFilter = require(Common.TextFilter)
local Metrics = require(Common.Metrics)

local Matchmaker = require(script.Parent.Matchmaker)
local Monetization = require(script.Parent.Monetization)
local LobbyPractice = require(script.Parent.LobbyPractice)
local RoomService = require(script.Parent.RoomService)

local PostLobby = require(Common.PostMatchLobby)
local LobbyService = {}

type Result = { [string]: any }

local stateEvent: RemoteEvent
local notifyEvent: RemoteEvent
local busy: { [Player]: boolean } = {}

local function fail(key: string?, args: { [string]: any }?): Result
	return { ok = false, message = { key = key or "common.failed", args = args } }
end

local function success(extra: Result?, key: string?, args: { [string]: any }?): Result
	local r: Result = extra or {}
	r.ok = true
	if key then
		r.message = { key = key, args = args }
	end
	return r
end

local function jobUnlocked(data: PlayerStore.Data, jobId: string): boolean
	local job = Jobs.byId[jobId]
	if not job or not Release.job(jobId) then
		return false
	end
	return not job.special or data.specialJobs[jobId] == true
end

-- 所属ギルドの状態（最大3つ）を、ギルド側のデータ（承認・追放）に合わせる（設計書 11.1b）
local function sameIds(a: { string }, b: { string }): boolean
	if #a ~= #b then
		return false
	end
	for i, id in a do
		if b[i] ~= id then
			return false
		end
	end
	return true
end

local MASTER_TOUCH_SECONDS = 3600

local function syncGuild(player: Player): (GuildStore.Guild?, boolean)
	local data = PlayerStore.get(player)
	if not data then
		return nil, false
	end
	local originalGuilds = table.clone(data.guildIds)
	local originalPending = table.clone(data.pendingGuilds)
	local originalActive, originalRequest = data.guildId, data.pendingGuild

	local validGuildIds: { string } = {}
	local touchedActiveGuild: GuildStore.Guild? = nil
	local changed = false

	-- 既存所属ギルドの検証
	local currentGuildIds: { string } = if data.guildIds then table.clone(data.guildIds) else {}
	if data.guildId ~= "" and not table.find(currentGuildIds, data.guildId) then
		table.insert(currentGuildIds, data.guildId)
	end

	for _, gid in currentGuildIds do
		local g, loaded = GuildStore.read(gid)
		if not loaded then
			return nil, false -- 不明な所属を消さず、次の同期で再試行する。
		end
		if g and g.members[tostring(player.UserId)] then
			if not table.find(validGuildIds, gid) then
				table.insert(validGuildIds, gid)
			end
			-- マスターの最終活動（1か月不在の判定用）。ギルドの記録への書き込みは回数に上限があるので、
			-- 操作のたびではなく、前回の記録から MASTER_TOUCH_SECONDS 以上たったときだけ書く
			if g.ownerId == player.UserId and os.time() - (g.ownerActiveAt or 0) >= MASTER_TOUCH_SECONDS then
				GuildStore.touchMaster(g.id, player.UserId, os.time())
			end
			if gid == data.guildId then
				touchedActiveGuild = g
			end
		else
			changed = true
		end
	end

	-- 申請中ギルドの検証
	local pendingGuilds: { string } = if data.pendingGuilds then table.clone(data.pendingGuilds) else {}
	if data.pendingGuild ~= "" and not table.find(pendingGuilds, data.pendingGuild) then
		table.insert(pendingGuilds, data.pendingGuild)
	end
	local validPending: { string } = {}

	for _, pgid in pendingGuilds do
		local g, loaded = GuildStore.read(pgid, true)
		if not loaded then
			return nil, false -- 取得失敗を却下として保存しない。
		end
		if g and g.members[tostring(player.UserId)] then
			-- 承認された
			changed = true
			if #validGuildIds < Config.Guild.MaxGuildsPerPlayer and not table.find(validGuildIds, pgid) then
				table.insert(validGuildIds, pgid)
				if touchedActiveGuild == nil then
					touchedActiveGuild = g
				end
			elseif not table.find(validGuildIds, pgid) then
				-- 旧版のデータで所属が上限を超える承認：受け取れないので、ギルド側からも抜けて幽霊メンバーを残さない（16.9 C-32）。
				-- 抜けられなかったら申請中として残し、次の同期でやり直す
				if not GuildStore.leave(pgid, player.UserId) and not table.find(validPending, pgid) then
					table.insert(validPending, pgid)
				end
			end
		elseif g and g.pending and g.pending[tostring(player.UserId)] then
			-- まだ承認待ち
			if not table.find(validPending, pgid) then
				table.insert(validPending, pgid)
			end
		else
			-- 却下された、またはギルドが存在しない
			changed = true
		end
	end

	-- 旧版のデータで「所属＋申請中」が上限を超えている：新しい申請から取り消す（ギルド側の申請一覧からも消す。16.9 C-32）
	-- 取り消せなかったら残し、次の同期でやり直す
	while #validGuildIds + #validPending > Config.Guild.MaxGuildsPerPlayer and #validPending > 0 do
		local last = validPending[#validPending]
		if not GuildStore.cancelRequest(last, player.UserId) then
			break
		end
		table.remove(validPending)
		changed = true
	end

	local newActive = data.guildId
	-- 最初の所属が承認されたときだけ初期選択する。既存所属者が選んだ無所属は維持。
	if newActive == "" and #originalGuilds == 0 and #validGuildIds > 0 then
		newActive = validGuildIds[1]
		changed = true
	end
	if newActive ~= "" and not table.find(validGuildIds, newActive) then
		newActive = validGuildIds[1] or ""
		changed = true
		touchedActiveGuild = if newActive ~= "" then GuildStore.get(newActive) else nil
	end

	-- GetAsync等が待っている間に申請・脱退・選択中のギルド切替が行われたら、
	-- 古いスナップショットを保存せず、次の同期に任せる。
	if
		PlayerStore.get(player) ~= data
		or data.guildId ~= originalActive
		or data.pendingGuild ~= originalRequest
		or not sameIds(data.guildIds, originalGuilds)
		or not sameIds(data.pendingGuilds, originalPending)
	then
		return nil, false
	end
	if changed or not sameIds(validGuildIds, data.guildIds) or not sameIds(validPending, data.pendingGuilds) or newActive ~= data.guildId then
		PlayerStore.update(player, function(d)
			d.guildIds = validGuildIds
			d.pendingGuilds = validPending
			d.guildId = newActive
			d.pendingGuild = validPending[1] or ""
		end)
	end

	-- ギルドチャットは選択中のギルドだけ（設計書 4.9）。無所属を選んでいるときは入らない
	local current = PlayerStore.get(player)
	local main = if current and current.guildId ~= "" and table.find(validGuildIds, current.guildId) then current.guildId else nil
	GuildChat.sync(player, if main then { main } else {})
	if not PostLobby.current() then
		local list = {}
		local seen = {}
		for _, p in Players:GetPlayers() do
			local d = PlayerStore.get(p)
			if d and d.guildId ~= "" and not seen[d.guildId] then
				local g = GuildStore.get(d.guildId)
				if g then
					table.insert(
						list,
						{ id = g.id, name = g.name, color = Progression.FlagColors[g.colorIndex].rgb, image = g.mark and g.mark.image, mark = g.mark }
					)
					seen[d.guildId] = true
				end
			end
		end
		table.sort(list, function(a, b)
			return a.id < b.id
		end)
		require(script.Parent.LobbyWorld).setFlagRooms(list)
	end
	-- 同盟チャット：選択中のギルドが同盟に入っていれば、その同盟（#92）
	local mainGuild = if main then GuildStore.get(main) else nil
	task.spawn(GuildChat.syncAlliance, player, if mainGuild then mainGuild.allianceId else nil)

	-- 追放などで、メンバーとして入っている部屋のギルドに所属しなくなったら、部屋から外す
	-- （外さないと、抜けたギルドの一員として出撃し、ギルドの戦績にも数えられてしまう）
	local room, merc = Matchmaker.roomOf(player)
	-- 同盟の部屋（ID は同盟のID）は、選択中のギルドがその同盟に入っていればメンバーのまま（#92）
	local inAllianceRoom = room ~= nil and mainGuild ~= nil and mainGuild.allianceId == room
	if room and not merc and string.sub(room, 1, 4) ~= "tmp_" and not inAllianceRoom and not table.find(validGuildIds, room) then
		Matchmaker.leaveFlag(player)
		notifyEvent:FireClient(player, { key = "flag.removedNotMember" }, "warning")
	end

	return if newActive == ""
		then nil
		else (if touchedActiveGuild and touchedActiveGuild.id == newActive then touchedActiveGuild else GuildStore.get(newActive)),
		true
end

local function profileFor(player: Player): Result?
	local data = PlayerStore.get(player)
	if not data then
		return nil
	end
	local items = {}
	for id in data.items do
		if Release.item(id) then
			table.insert(items, id)
		end
	end
	table.sort(items)
	local jobs = {}
	for _, j in Jobs.list do
		if Release.job(j.id) then
			table.insert(jobs, { id = j.id, unlocked = jobUnlocked(data, j.id) })
		end
	end
	local loadout = Loadout.autoFill(data.job, data.loadouts[data.job], data.items)
	local starterChoices = {}
	for _, id in Jobs.starterChoices do
		if Release.job(id) then
			table.insert(starterChoices, id)
		end
	end

	local myGuilds = {}
	local myGids: { string } = if data.guildIds then data.guildIds else {}
	for _, gid in myGids do
		local g = GuildStore.get(gid)
		if g then
			local s = GuildStore.summary(g)
			s.myRole = GuildStore.role(g, player.UserId)
			s.canOpen = GuildStore.can(g, player.UserId, "open")
			s.canApprove = GuildStore.can(g, player.UserId, "approve")
			s.canReport = GuildStore.can(g, player.UserId, "report")
			s.isActive = (gid == data.guildId)
			table.insert(myGuilds, s)
		end
	end

	local guild = if data.guildId ~= "" then GuildStore.get(data.guildId) else nil
	local summary = if guild then GuildStore.summary(guild) else nil
	if summary and guild then
		summary.myRole = GuildStore.role(guild, player.UserId)
		summary.canOpen = GuildStore.can(guild, player.UserId, "open")
		summary.canApprove = GuildStore.can(guild, player.UserId, "approve")
		summary.canReport = GuildStore.can(guild, player.UserId, "report")
		summary.isActive = true
	end
	return {
		userId = player.UserId,
		job = data.job,
		jobs = jobs,
		loadout = loadout,
		activeSet = data.activeSet,
		equipmentSets = data.equipmentSets,
		items = items,
		gold = { free = data.gold.free, paid = data.gold.paid },
		points = data.points,
		starterChosen = data.starterChosen,
		starterChoices = starterChoices,
		guild = summary,
		guildId = data.guildId,
		guildIds = data.guildIds or {},
		myGuilds = myGuilds,
		pendingGuild = if data.pendingGuild ~= "" then data.pendingGuild else nil,
		pendingGuilds = data.pendingGuilds or {},
		stats = data.stats,
		quests = Quests.view(data.quests, os.time()),
		lastResult = data.lastResult,
		recruitReadyAt = data.recruitReadyAt,
		canBuyGold = Monetization.anyProductConfigured() and Monetization.canBuy(player),
		tutorialDone = data.tutorialDone,
		starterGiftSeen = data.starterGiftSeen,
		hasRobloxPlus = Progression.hasRobloxPlus(player),
		questGift = if data.quests.pendingGold > 0
			then { id = data.quests.pendingId, amount = data.quests.pendingGold, daily = data.quests.pendingDaily, weekly = data.quests.pendingWeekly }
			else nil,
		dailyBattleAvailable = (data.lastMatchDay ~= Progression.dayNumber(os.time())),
		dailyWinAvailable = (data.lastDailyWinDay ~= Progression.dayNumber(os.time())),
		serverTime = os.time(),
		room = RoomService.stateFor(player), -- ルームにいるとき（設計書 4.13）
	}
end

function LobbyService.pushProfile(player: Player)
	local p = profileFor(player)
	if p then
		stateEvent:FireClient(player, { profile = p })
	end
end

function LobbyService.pushBoard(player: Player)
	stateEvent:FireClient(player, { board = Matchmaker.boardFor(player), serverTime = os.time() })
end

local function notify(player: Player, msg: Matchmaker.Message, kind: string?)
	notifyEvent:FireClient(player, msg, kind or "info")
end

-- ギルドのメンバー全員（このロビーにいる人）に最新の状態を送る
local function pushGuildMembers(guildId: string)
	GuildStore.get(guildId, true)
	for _, p in Players:GetPlayers() do
		local d = PlayerStore.get(p)
		if d then
			local inGuild = (d.guildIds and table.find(d.guildIds, guildId) ~= nil) or d.guildId == guildId
			local isPending = (d.pendingGuilds and table.find(d.pendingGuilds, guildId) ~= nil) or d.pendingGuild == guildId
			if inGuild or isPending then
				syncGuild(p)
				LobbyService.pushProfile(p)
			end
		end
	end
end

function LobbyService.pushGuildMembers(guildId: string)
	pushGuildMembers(guildId)
end

-- 操作 -----------------------------------------------------------------

-- DataStore・MemoryStore を読み書きする操作（回数をきつく制限する。テストからも読む）
LobbyService.StoreActions = {
	starterGiftSeen = true,
	questGiftSeen = true,
	allianceInvite = true,
	allianceAccept = true,
	allianceDecline = true,
	allianceLeave = true,
	allianceKick = true,
	dissolveGuild = true,
	renameGuild = true,
	createGuild = true,
	joinGuild = true,
	cancelRequest = true,
	decideRequest = true,
	manageMember = true,
	setGuildMark = true,
	setGuildNotice = true,
	setGuildRecruitment = true,
	postGuildDiscussion = true,
	setGuildScope = true,
	leaveGuild = true,
	switchGuild = true,
	setGuildColor = true,
	joinFlag = true,
	raiseFlag = true,
	leaveFlag = true,
	recruit = true,
	joinBattle = true,
	enterEntrance = true,
	sortie = true,
	joinBattleAs = true,
	guildRoom = true,
	privateRoom = true,
	roomKick = true,
	roomLeave = true,
}

local handlers: { [string]: (Player, any) -> Result } = {}

handlers.getState = function(player)
	syncGuild(player)
	return success({ profile = profileFor(player), board = Matchmaker.boardFor(player) })
end

-- ルーム（設計書 4.13・#122）
handlers.guildRoom = function(player)
	return RoomService.enterGuild(player)
end

handlers.privateRoom = function(player, payload)
	return RoomService.enterPrivate(player, if type(payload) == "table" then payload.pin else payload)
end

handlers.roomKick = function(player, payload)
	local r = RoomService.kick(player, if type(payload) == "table" then payload.userId else payload)
	if r.ok then
		for _, p in Players:GetPlayers() do
			LobbyService.pushProfile(p)
		end
	end
	return r
end

handlers.roomLeave = function(player)
	return RoomService.leave(player)
end

handlers.tutorialDone = function(player)
	PlayerStore.update(player, function(d)
		d.tutorialDone = true
	end)
	Metrics.onboarding(player, "FinishTutorial")
	return success()
end

handlers.starterGiftSeen = function(player)
	local data = PlayerStore.get(player)
	if not data or not data.starterChosen then
		return fail("common.invalid")
	end
	if data.starterGiftSeen then
		return success()
	end
	PlayerStore.update(player, function(d)
		d.starterGiftSeen = true
	end)
	if not PlayerStore.save(player) then
		PlayerStore.update(player, function(d)
			d.starterGiftSeen = false
		end)
		return fail("common.network")
	end
	return success()
end

handlers.questGiftSeen = function(player, payload)
	local data = PlayerStore.get(player)
	if not data or typeof(payload) ~= "string" then
		return fail("common.invalid")
	end
	local nextState, ok = Quests.acknowledge(data.quests, os.time(), payload)
	if not ok then
		return fail("common.invalid")
	end
	local previous = data.quests
	PlayerStore.update(player, function(d)
		d.quests = nextState
	end)
	if not PlayerStore.save(player) then
		PlayerStore.update(player, function(d)
			d.quests = previous
		end)
		return fail("common.network")
	end
	return success()
end

-- 11/9 ユーザー指示：戦場から戻ったときの結果は1回だけ出す（入り直したときに、もう一度出さない）
handlers.lastResultSeen = function(player, payload)
	local data = PlayerStore.get(player)
	local result = data and data.lastResult
	if not result or typeof(payload) ~= "string" or result.matchId ~= payload then
		return fail("common.invalid")
	end
	if not result.seen then
		PlayerStore.update(player, function(d)
			if d.lastResult and d.lastResult.matchId == payload then
				d.lastResult.seen = true
			end
		end)
	end
	return success()
end

-- 最初の職業選び（設計書 4.10）
handlers.chooseStarter = function(player, payload)
	local jobId = if typeof(payload) == "string" then payload else ""
	if not Release.job(jobId) or not table.find(Jobs.starterChoices, jobId) then
		return fail("starter.invalid")
	end
	local chosen = false
	PlayerStore.update(player, function(d)
		chosen = PlayerStore.chooseStarter(d, jobId)
	end)
	if not chosen then
		return fail("starter.already")
	end
	Metrics.onboarding(player, "ChooseClass")
	Metrics.event(player, "StarterClass", nil, { job = jobId })
	return success(nil, "starter.done", { job = jobId })
end

-- 職業と装備 -----------------------------------------------------------

handlers.setJob = function(player, payload)
	local jobId = if typeof(payload) == "string" then payload else nil
	local data = PlayerStore.get(player)
	if not data or not jobId or not Jobs.byId[jobId] then
		return fail("job.notFound")
	end
	if not jobUnlocked(data, jobId) then
		return fail("job.locked")
	end
	PlayerStore.update(player, function(d)
		d.job = jobId
		d.loadouts[jobId] = Loadout.autoFill(jobId, d.loadouts[jobId], d.items)
		d.equipmentSets[d.activeSet] = { job = jobId, loadout = d.loadouts[jobId] }
	end)
	LobbyPractice.refresh(player)
	return success(nil, "job.changed", { job = jobId })
end

handlers.selectSet = function(player, payload)
	-- 1〜3 の整数だけ（NaN・小数は範囲の比較をすり抜けるので、整数かどうかも見る）
	local setIndex = if typeof(payload) == "number" and payload == math.floor(payload) then payload else nil
	local data = PlayerStore.get(player)
	if not data or not setIndex or setIndex < 1 or setIndex > 3 or not data.equipmentSets[setIndex] then
		return fail("common.invalid")
	end
	if not Release.job(data.equipmentSets[setIndex].job) then
		return fail("job.locked")
	end
	PlayerStore.update(player, function(d)
		PlayerStore.setActiveSet(d, setIndex)
	end)
	LobbyPractice.refresh(player)
	return success(nil, "job.changed", { job = data.equipmentSets[setIndex].job })
end

-- payload = { kind = "active" | "passive", slot = number, item = string（"" で外す） }
handlers.equip = function(player, payload)
	local data = PlayerStore.get(player)
	if not data or typeof(payload) ~= "table" then
		return fail("common.invalid")
	end
	local kind, slot, item = payload.kind, payload.slot, payload.item
	if (kind ~= "active" and kind ~= "passive") or typeof(slot) ~= "number" or typeof(item) ~= "string" then
		return fail("common.invalid")
	end
	local current = Loadout.autoFill(data.job, data.loadouts[data.job], data.items)
	local new = Loadout.replace(data.job, current, data.items, kind, slot, item)
	if not new then
		return fail("equip.invalid")
	end
	PlayerStore.update(player, function(d)
		d.loadouts[d.job] = new
		d.equipmentSets[d.activeSet] = { job = d.job, loadout = new }
	end)
	LobbyPractice.refresh(player)
	return success()
end

-- ガチャ（お金で引く。設計書 6） ------------------------------------------

handlers.gachaInfo = function()
	local pool = Gacha.pool()
	local probs = Gacha.probabilities(pool)
	local list = {}
	for i, e in pool do
		table.insert(list, { id = e.id, kind = e.kind, rarity = e.rarity, percent = probs[i].percent })
	end
	return success({ pool = list, duplicatePoints = Config.Gacha.DuplicatePoints, pullCost = Config.Gacha.PullCost })
end

handlers.rollGacha = function(player, payload)
	local n = if payload == 11 then 11 elseif payload == 10 then 10 else 1
	local data = PlayerStore.get(player)
	if not data then
		return fail("common.loading")
	end
	local cost = (if n == 11 then 10 else n) * Config.Gacha.PullCost
	if data.gold.free + data.gold.paid < cost then
		return fail("gacha.notEnough")
	end
	-- 購入したお金（paid）を使うときだけ、地域の規則（有料のランダム要素の制限）を確かめる
	local mayUsePaid = false
	if data.gold.free < cost then
		-- Existing paid balances are not a new sale; keep the policy check during beta.
		if not Monetization.canReceivePaidItem(player) then
			return fail("gacha.paidRestricted")
		end
		mayUsePaid = true
	end
	-- PolicyServiceの応答待ち中に移動が始まっていないか確認する。
	if PlayerStore.get(player) ~= data then
		return fail("common.loading")
	end
	local pool = Gacha.pool()
	local rng = Random.new()
	local results = {}
	local failure: string? = "common.loading" -- 保存の終わり（退出中）で反映されなかったとき
	PlayerStore.update(player, function(d)
		failure = nil
		-- 同時に届いた別の引く要求で、確かめた後にお金が減っていることがある。ここで改めて確かめる
		-- （足りないのに引ける・規則を確かめずに購入したお金を使う、を防ぐ）
		if d.gold.free < cost and not mayUsePaid then
			failure = "gacha.paidRestricted"
			return
		end
		if not Gacha.spend(d.gold, cost) then
			failure = "gacha.notEnough"
			return
		end
		for _ = 1, n do
			local r = Gacha.roll(pool, d.items, function()
				return rng:NextNumber()
			end)
			if r.duplicate then
				d.points += r.points
			else
				d.items[r.id] = true
			end
			table.insert(results, r)
		end
	end)
	if failure then
		return fail(failure)
	end
	local after = PlayerStore.get(player)
	Metrics.gold(player, false, cost, if after then after.gold.free + after.gold.paid else 0, "Shop", "gacha")
	Metrics.event(player, "GachaPull", n)
	return success({ results = results })
end

handlers.buyGold = function(player, payload)
	local key = if typeof(payload) == "string" then payload else ""
	local ok, why = Monetization.prompt(player, key)
	return if ok then success() else fail(why)
end

-- ポイント交換所 -------------------------------------------------------

handlers.exchangeInfo = function(player)
	local data = PlayerStore.get(player)
	local list = {}
	for _, e in Gacha.catalog() do
		local owned = false
		if data then
			if e.kind == "job" then
				owned = data.specialJobs[string.sub(e.id, 5)] == true
			else
				owned = data.items[e.id] == true
			end
		end
		table.insert(list, { id = e.id, kind = e.kind, cost = e.cost, owned = owned })
	end
	return success({ catalog = list })
end

handlers.exchange = function(player, payload)
	local id = if typeof(payload) == "string" then payload else ""
	local entry = Gacha.catalogEntry(id)
	local data = PlayerStore.get(player)
	if not entry or not data then
		return fail("exchange.notFound")
	end
	if entry.kind == "job" then
		if data.specialJobs[string.sub(id, 5)] then
			return fail("exchange.owned")
		end
	elseif data.items[id] then
		return fail("exchange.owned")
	end
	if data.points < entry.cost then
		return fail("exchange.notEnough")
	end
	PlayerStore.update(player, function(d)
		d.points -= entry.cost
		if entry.kind == "job" then
			d.specialJobs[string.sub(id, 5)] = true
		else
			d.items[id] = true
		end
	end)
	if id == "job_healer" then
		require(script.Parent.Parent.Common.Statistics).add("economy.healerPurchases")
	end
	return success({ id = id }, "exchange.done", { item = id })
end

-- ギルド（設計書 4.7） ---------------------------------------------------

-- ギルド（設計書 4.7、11.1b） ---------------------------------------------

local function targetGuildId(data: PlayerStore.Data, payload: any): string
	if typeof(payload) == "table" and typeof(payload.guildId) == "string" and payload.guildId ~= "" then
		return payload.guildId
	end
	return data.guildId
end

-- 解散・脱退は、ギルドの ID をそのまま（文字列で）送ってくる（画面の「解散」「脱退」ボタン）。
-- 文字列を無視して選択中のギルドを対象にすると、別のギルドの画面で押したのに選択中のギルドを抜ける・解散してしまう
local function guildIdArg(data: PlayerStore.Data, payload: any): string
	if typeof(payload) == "string" and payload ~= "" then
		return payload
	end
	return targetGuildId(data, payload)
end

-- 解散・改名（設計書 11.5 D-3 の仮決定。マスターだけ）
handlers.dissolveGuild = function(player, payload)
	local data = PlayerStore.get(player)
	if not data then
		return fail("guild.notMember")
	end
	local gid = guildIdArg(data, payload)
	if gid == "" or (not table.find(data.guildIds or {}, gid) and data.guildId ~= gid) then
		return fail("guild.notMember")
	end
	local g = GuildStore.get(gid)
	if not g then
		return fail("guild.notMember")
	end
	local ok, why = GuildStore.dissolve(gid, player.UserId)
	if not ok then
		return fail(why)
	end
	local oldAllianceId = g.allianceId
	-- 解散したギルドは同盟からも外す（相手のギルドの同盟の一覧から消す。#92）
	if oldAllianceId then
		local allies: { string } = table.clone(g.allies or {})
		GuildStore.detachAlliance(gid)
		for _, a in allies do
			pushGuildMembers(a)
		end
	end
	-- 解散したギルド（またはその同盟）の部屋にいるときだけ抜ける（ほかのギルドの部屋にいるなら、そのまま）
	local currentRoom = Matchmaker.roomOf(player)
	if currentRoom == gid or (oldAllianceId ~= nil and currentRoom == oldAllianceId) then
		Matchmaker.leaveFlag(player)
	end
	PlayerStore.update(player, function(d)
		local idx = table.find(d.guildIds, gid)
		if idx then
			table.remove(d.guildIds, idx)
		end
		if d.guildId == gid then
			d.guildId = d.guildIds[1] or ""
		end
	end)
	syncGuild(player)
	LobbyService.pushProfile(player)
	pushGuildMembers(gid)
	return success(nil, "guild.dissolved", { name = g.name })
end

handlers.renameGuild = function(player, payload)
	local data = PlayerStore.get(player)
	if not data then
		return fail("guild.notMember")
	end
	local gid = targetGuildId(data, payload)
	local text = if typeof(payload) == "table" and typeof(payload.name) == "string" then payload.name elseif typeof(payload) == "string" then payload else ""
	if gid == "" or (not table.find(data.guildIds or {}, gid) and data.guildId ~= gid) then
		return fail("guild.notMember")
	end
	if #text > 80 then
		return fail("guild.nameLength")
	end
	local ok, filtered = TextFilter.forBroadcast(text, player.UserId)
	if not ok then
		return fail(filtered)
	end
	local renamed, why = GuildStore.rename(gid, player.UserId, filtered, os.time())
	if not renamed then
		return fail(why, if why == "guild.renameCooldown" then { days = Config.Guild.RenameCooldownDays } else nil)
	end
	pushGuildMembers(gid)
	return success(nil, "guild.renamed", { name = filtered })
end

handlers.createGuild = function(player, payload)
	local _, synced = syncGuild(player)
	if not synced then
		return fail("common.network")
	end
	local data = PlayerStore.get(player)
	if not data or typeof(payload) ~= "table" or typeof(payload.name) ~= "string" then
		return fail("common.invalid")
	end
	if #(data.guildIds or {}) >= Config.Guild.MaxGuildsPerPlayer then
		return fail("guild.maxGuilds", { max = Config.Guild.MaxGuildsPerPlayer })
	end
	if #payload.name > 80 then
		return fail("guild.nameLength")
	end
	local ok, filtered = TextFilter.forBroadcast(payload.name, player.UserId)
	if not ok then
		return fail(filtered)
	end
	local colorIndex = 1
	local created, guild = GuildStore.create(player.UserId, player.DisplayName, filtered, colorIndex)
	if not created then
		return fail(guild :: string)
	end
	local g = guild :: GuildStore.Guild
	local remaining: { string } = {}
	for _, code in data.pendingGuilds do
		local cancelled = GuildStore.cancelRequest(code, player.UserId)
		if not cancelled then
			table.insert(remaining, code)
		end
		pushGuildMembers(code)
	end
	PlayerStore.update(player, function(d)
		d.pendingGuilds = remaining
		d.pendingGuild = remaining[1] or ""
	end)
	Matchmaker.leaveFlag(player)
	PlayerStore.update(player, function(d)
		if not table.find(d.guildIds, g.id) then
			table.insert(d.guildIds, g.id)
		end
		d.guildId = g.id
	end)
	syncGuild(player)
	LobbyService.pushProfile(player)
	return success(nil, "guild.created", { name = g.name, code = g.id })
end

-- ギルドコードで加入を申請する。「加入を認める人」が承認すると入る
handlers.joinGuild = function(player, payload)
	local _, synced = syncGuild(player)
	if not synced then
		return fail("common.network")
	end
	local data = PlayerStore.get(player)
	local code = ""
	if typeof(payload) == "string" then
		code = string.upper((string.gsub(payload, "%s", "")))
	elseif typeof(payload) == "table" and typeof(payload.code) == "string" then
		code = string.upper((string.gsub(payload.code, "%s", "")))
	end
	if not data or #code ~= 6 then
		return fail("guild.codeFormat")
	end
	if #(data.guildIds or {}) >= Config.Guild.MaxGuildsPerPlayer then
		return fail("guild.maxGuilds", { max = Config.Guild.MaxGuildsPerPlayer })
	end
	if table.find(data.guildIds or {}, code) or data.guildId == code then
		return fail("guild.alreadyMember")
	end
	if table.find(data.pendingGuilds or {}, code) or data.pendingGuild == code then
		return fail("guild.alreadyRequested")
	end
	if #data.guildIds + #data.pendingGuilds >= Config.Guild.MaxGuildsPerPlayer then
		return fail("guild.slotsReserved")
	end
	-- 存在しないコードは、書き込み（UpdateAsync）をせずに断る（読み込みはキャッシュが効く。連打で書き込みの上限を使わせない）
	local target, loaded = GuildStore.read(code)
	if not loaded then
		return fail("common.network")
	end
	if not target or target.dissolved then
		return fail("guild.notFound")
	end
	local message = if typeof(payload) == "table" and typeof(payload.message) == "string" then payload.message else ""
	if #message > 400 or (utf8.len(message) or math.huge) > 100 then
		return fail("common.invalid")
	end
	if message ~= "" then
		local filteredOk, filtered = TextFilter.forBroadcast(message, player.UserId)
		if not filteredOk then
			return fail(filtered)
		end
		message = filtered
	end
	local ok, why = GuildStore.requestJoin(code, player.UserId, player.DisplayName, message)
	if not ok then
		return fail(why)
	end
	PlayerStore.update(player, function(d)
		if not table.find(d.pendingGuilds, code) then
			table.insert(d.pendingGuilds, code)
		end
		d.pendingGuild = code
	end)
	pushGuildMembers(code)
	local g = GuildStore.get(code)
	return success(nil, "guild.requested", { name = if g then g.name else code })
end

handlers.cancelRequest = function(player, payload)
	local data = PlayerStore.get(player)
	if not data then
		return fail("common.loading")
	end
	local target = if typeof(payload) == "string" and payload ~= ""
		then payload
		elseif typeof(payload) == "table" and typeof(payload.code) == "string" and payload.code ~= "" then payload.code
		else nil
	-- 自分が申請中のギルドだけ（ほかの ID を送られても、そのギルドの記録を書き換えない：書き込みの回数を無駄にしない）
	if target and not table.find(data.pendingGuilds or {}, target) and data.pendingGuild ~= target then
		return fail("common.invalid")
	end
	local listToCancel: { string } = if target then { target } else (if data.pendingGuilds then table.clone(data.pendingGuilds) else {})
	if #listToCancel == 0 and data.pendingGuild ~= "" then
		table.insert(listToCancel, data.pendingGuild)
	end
	local firstName = ""
	for _, gid in listToCancel do
		GuildStore.cancelRequest(gid, player.UserId)
		pushGuildMembers(gid)
		if firstName == "" then
			local g = GuildStore.get(gid)
			if g then
				firstName = g.name
			end
		end
	end
	PlayerStore.update(player, function(d)
		if target then
			local idx = table.find(d.pendingGuilds, target)
			if idx then
				table.remove(d.pendingGuilds, idx)
			end
			if d.pendingGuild == target then
				d.pendingGuild = d.pendingGuilds[1] or ""
			end
		else
			d.pendingGuilds = {}
			d.pendingGuild = ""
		end
	end)
	if firstName ~= "" then
		return success(nil, "guild.requestCancelled", { name = firstName })
	end
	return success()
end

-- 申請の承認・却下  payload = { userId, accept, guildId? }
handlers.decideRequest = function(player, payload)
	local data = PlayerStore.get(player)
	if not data or typeof(payload) ~= "table" or typeof(payload.userId) ~= "number" then
		return fail("common.invalid")
	end
	local gid = targetGuildId(data, payload)
	if gid == "" then
		return fail("common.invalid")
	end
	local ok, why = GuildStore.decide(gid, player.UserId, payload.userId, payload.accept == true)
	if not ok then
		return fail(why)
	end
	local g = GuildStore.get(gid)
	local guildName = if g then g.name else gid
	pushGuildMembers(gid)
	-- C-44: 申請者本人へ承認または却下のリアルタイム通知を配信
	local applicant = Players:GetPlayerByUserId(payload.userId)
	if applicant then
		if payload.accept == true then
			notify(applicant, { key = "guild.joinApproved", args = { name = guildName } }, "good")
		else
			notify(applicant, { key = "guild.joinRejected", args = { name = guildName } }, "info")
		end
	end
	return success(nil, if payload.accept == true then "guild.approved" else "guild.rejected")
end

-- メンバーの管理  payload = { action = "kick" | "transfer" | "sub" | "unsub" | "promote" | "perm", userId, perm?, value?, guildId? }
handlers.manageMember = function(player, payload)
	local data = PlayerStore.get(player)
	if not data or typeof(payload) ~= "table" or typeof(payload.userId) ~= "number" then
		return fail("common.invalid")
	end
	local gid = targetGuildId(data, payload)
	if gid == "" then
		return fail("common.invalid")
	end
	local target = payload.userId
	local ok: boolean, why: string? = false, "common.invalid"
	if payload.action == "kick" then
		ok, why = GuildStore.kick(gid, player.UserId, target)
	elseif payload.action == "transfer" then
		ok, why = GuildStore.transfer(gid, player.UserId, target)
	elseif payload.action == "sub" or payload.action == "unsub" then
		ok, why = GuildStore.setSub(gid, player.UserId, target, payload.action == "sub")
	elseif payload.action == "promote" then
		ok, why = GuildStore.promoteToMaster(gid, player.UserId, os.time())
	elseif payload.action == "perm" and typeof(payload.perm) == "string" then
		ok, why = GuildStore.setPerm(gid, player.UserId, target, payload.perm, payload.value == true)
	end
	if not ok then
		return fail(why)
	end
	local g = GuildStore.get(gid)
	local guildName = if g then g.name else gid
	pushGuildMembers(gid)
	-- C-44: 追放された本人へリアルタイム通知を配信
	if payload.action == "kick" then
		local kicked = Players:GetPlayerByUserId(target)
		if kicked then
			notify(kicked, { key = "guild.kicked", args = { name = guildName } }, "bad")
		end
	end
	if payload.action == "promote" then
		return success(nil, "guild.promoted", { name = player.DisplayName })
	end
	return success(nil, "guild.updated")
end

handlers.setGuildMark = function(player, payload)
	local data = PlayerStore.get(player)
	if not data or typeof(payload) ~= "table" then
		return fail("common.invalid")
	end
	local gid = targetGuildId(data, payload)
	if gid == "" then
		return fail("common.invalid")
	end
	local ok, why = GuildStore.setMark(gid, player.UserId, payload)
	if not ok then
		return fail(why)
	end
	pushGuildMembers(gid)
	return success(nil, "guild.markSaved")
end

-- フラッグの参加範囲  payload = "open" | "members" または { scope = string, guildId? }
handlers.setGuildNotice = function(player, payload)
	local data = PlayerStore.get(player)
	if not data then
		return fail("common.invalid")
	end
	local gid = targetGuildId(data, payload)
	local text = if typeof(payload) == "table" and typeof(payload.text) == "string"
		then payload.text
		elseif typeof(payload) == "table" and typeof(payload.notice) == "string" then payload.notice
		elseif typeof(payload) == "string" then payload
		else ""
	if gid == "" or #text > 400 then
		return fail("common.invalid")
	end
	if text ~= "" then
		local ok, filtered = TextFilter.forBroadcast(text, player.UserId)
		if not ok then
			return fail(filtered)
		end
		text = filtered
	end
	local ok, why = GuildStore.setNotice(gid, player.UserId, text, os.time())
	if not ok then
		return fail(why, if why == "guild.noticeLength" then { max = Config.Guild.NoticeMax } else nil)
	end
	pushGuildMembers(gid)
	return success(nil, "guild.noticeSaved")
end

local function guildTextAction(player: Player, payload: any, recruitment: boolean): Result
	local data = PlayerStore.get(player)
	if not data or typeof(payload) ~= "table" or typeof(payload.text) ~= "string" then
		return fail("common.invalid")
	end
	local gid = targetGuildId(data, payload)
	local text = payload.text
	if gid == "" or #text > 400 or (utf8.len(text) or math.huge) > 100 then
		return fail("common.invalid")
	end
	if text ~= "" then
		local filteredOk, filtered = TextFilter.forBroadcast(text, player.UserId)
		if not filteredOk then
			return fail(filtered)
		end
		text = filtered
	end
	local ok, why
	if recruitment then
		ok, why = GuildStore.setRecruitment(gid, player.UserId, payload.published == true, text)
	else
		ok, why = GuildStore.postDiscussion(gid, player.UserId, text, os.time())
	end
	if not ok then
		return fail(why)
	end
	pushGuildMembers(gid)
	return success(nil, "guild.saved")
end
handlers.setGuildRecruitment = function(player, payload)
	return guildTextAction(player, payload, true)
end
handlers.postGuildDiscussion = function(player, payload)
	return guildTextAction(player, payload, false)
end

handlers.setGuildScope = function(player, payload)
	local data = PlayerStore.get(player)
	if not data then
		return fail("common.invalid")
	end
	local gid = targetGuildId(data, payload)
	local scope = if typeof(payload) == "table" and typeof(payload.scope) == "string" then payload.scope elseif typeof(payload) == "string" then payload else ""
	if gid == "" or scope == "" then
		return fail("common.invalid")
	end
	local ok, why = GuildStore.setScope(gid, player.UserId, scope)
	if not ok then
		return fail(why)
	end
	Matchmaker.refreshScope(gid, scope)
	pushGuildMembers(gid)
	return success(nil, "guild.updated")
end

handlers.leaveGuild = function(player, payload)
	local data = PlayerStore.get(player)
	if not data then
		return fail("guild.notMember")
	end
	local gid = guildIdArg(data, payload)
	if gid == "" or (not table.find(data.guildIds or {}, gid) and data.guildId ~= gid) then
		return fail("guild.notMember")
	end
	local oldGuild = GuildStore.get(gid)
	local oldAllianceId = if oldGuild then oldGuild.allianceId else nil
	local ok, why = GuildStore.leave(gid, player.UserId)
	if not ok then
		return fail(why)
	end
	-- 抜けたギルド（またはその同盟）の部屋にいるときだけ抜ける（ほかの所属ギルドの部屋にいるなら、そのまま）
	local currentRoom = Matchmaker.roomOf(player)
	if currentRoom == gid or (oldAllianceId ~= nil and currentRoom == oldAllianceId) then
		Matchmaker.leaveFlag(player)
	end
	PlayerStore.update(player, function(d)
		local idx = table.find(d.guildIds, gid)
		if idx then
			table.remove(d.guildIds, idx)
		end
		if d.guildId == gid then
			d.guildId = d.guildIds[1] or ""
		end
	end)
	syncGuild(player)
	LobbyService.pushProfile(player)
	pushGuildMembers(gid)
	return success(nil, "guild.left")
end

-- 同盟（設計書 4.7・#92）：依頼・承認・断る・脱退・解消。どれもマスターとサブマスター
-- payload = { guildId = 自分のギルド, target = 相手のギルドのコード }（依頼）／{ guildId, from = 依頼を出したギルド }（承認・断る）
local function allianceTarget(payload: any, field: string): string
	if typeof(payload) == "table" and typeof(payload[field]) == "string" then
		return string.upper((string.gsub(payload[field], "%s", "")))
	end
	return ""
end

local function myLeaderGuild(player: Player, payload: any): (string?, string?)
	local data = PlayerStore.get(player)
	if not data then
		return nil, "common.loading"
	end
	local gid = targetGuildId(data, payload)
	if gid == "" or not table.find(data.guildIds or {}, gid) then
		return nil, "guild.notMember"
	end
	return gid, nil
end

local function pushAlliance(gid: string)
	pushGuildMembers(gid)
	local g = GuildStore.get(gid)
	local allyIds: { string } = if g then g.allies or {} else {}
	for _, a in allyIds do
		pushGuildMembers(a)
	end
end

handlers.allianceInvite = function(player, payload)
	local gid, why = myLeaderGuild(player, payload)
	if not gid then
		return fail(why)
	end
	local target = allianceTarget(payload, "target")
	local ok, err = GuildStore.allianceInvite(gid, player.UserId, target)
	if not ok then
		return fail(err)
	end
	pushGuildMembers(target)
	return success(nil, "alliance.invited")
end

handlers.allianceAccept = function(player, payload)
	local gid, why = myLeaderGuild(player, payload)
	if not gid then
		return fail(why)
	end
	local from = allianceTarget(payload, "from")
	local ok, err = GuildStore.allianceAccept(gid, player.UserId, from)
	if not ok then
		return fail(err)
	end
	pushAlliance(gid)
	return success(nil, "alliance.joined")
end

handlers.allianceDecline = function(player, payload)
	local gid, why = myLeaderGuild(player, payload)
	if not gid then
		return fail(why)
	end
	local ok, err = GuildStore.allianceDecline(gid, player.UserId, allianceTarget(payload, "from"))
	if not ok then
		return fail(err)
	end
	pushGuildMembers(gid)
	return success(nil, "alliance.declined")
end

handlers.allianceLeave = function(player, payload)
	local gid, why = myLeaderGuild(player, payload)
	if not gid then
		return fail(why)
	end
	local before = GuildStore.get(gid)
	local allies: { string } = if before then table.clone(before.allies or {}) else {}
	local ok, err = GuildStore.allianceLeave(gid, player.UserId)
	if not ok then
		return fail(err)
	end
	pushGuildMembers(gid)
	for _, a in allies do
		pushGuildMembers(a)
	end
	return success(nil, "alliance.left")
end

handlers.allianceKick = function(player, payload)
	local gid, why = myLeaderGuild(player, payload)
	if not gid then
		return fail(why)
	end
	local before = GuildStore.get(gid)
	local allies: { string } = if before then table.clone(before.allies or {}) else {}
	local target = allianceTarget(payload, "target")
	local ok, err = GuildStore.allianceKick(gid, player.UserId, target)
	if not ok then
		return fail(err)
	end
	pushGuildMembers(gid)
	for _, a in allies do
		pushGuildMembers(a)
	end
	return success(nil, "alliance.kicked")
end

-- 選択中のギルド（メインギルド）を切り替える（設計書 11.1b）
handlers.switchGuild = function(player, payload)
	if typeof(payload) ~= "string" and not (typeof(payload) == "table" and typeof(payload.guildId) == "string") then
		return fail("common.invalid")
	end
	local data = PlayerStore.get(player)
	local gid = if typeof(payload) == "string"
		then payload
		elseif typeof(payload) == "table" and typeof(payload.guildId) == "string" then payload.guildId
		else ""
	if not data or (gid ~= "" and not table.find(data.guildIds or {}, gid)) then
		return fail("guild.notMember")
	end
	if data.guildId == gid then
		return success()
	end
	local g = if gid ~= "" then GuildStore.get(gid) else nil
	local expectedRoom = if g then (g.allianceId or g.id) else nil
	-- 選択中のギルドを替えたら、いまの部屋から抜ける。ただし、新しい選択中のギルド（または同じ同盟）の部屋に入っているなら、そのまま
	if Matchmaker.roomOf(player) ~= expectedRoom then
		Matchmaker.leaveFlag(player)
	end
	PlayerStore.update(player, function(d)
		d.guildId = gid
	end)
	syncGuild(player)
	LobbyService.pushProfile(player)
	if gid == "" then
		return success(nil, "guild.switchedUnguilded")
	end
	return success(nil, "guild.switched", { name = if g then g.name else gid })
end

-- 加入募集掲示板の取得（設計書 11.1b 募集掲示板・C-34 ギルド名絞り込み）
handlers.getRecruitmentBoard = function(_player, payload)
	local query: string? = nil
	local limit = 20
	if typeof(payload) == "table" then
		if typeof(payload.query) == "string" then
			query = payload.query
		end
		if typeof(payload.limit) == "number" then
			limit = payload.limit
		end
	elseif typeof(payload) == "string" then
		query = payload
	end
	local list = GuildStore.recruiting(limit, query)
	return success({ board = list })
end

handlers.setGuildColor = function(player, payload)
	local data = PlayerStore.get(player)
	if not data or typeof(payload) ~= "table" and typeof(payload) ~= "number" then
		return fail("common.invalid")
	end
	local gid = targetGuildId(data, payload)
	local colorIndex = if typeof(payload) == "table" and typeof(payload.color) == "number"
		then payload.color
		elseif typeof(payload) == "number" then payload
		else 1
	if gid == "" then
		return fail("common.invalid")
	end
	local ok, why = GuildStore.setColor(gid, player.UserId, colorIndex)
	if not ok then
		return fail(why)
	end
	pushGuildMembers(gid)
	return success(nil, "guild.colorChanged")
end

handlers.guildColors = function(player, payload)
	local data = PlayerStore.get(player)
	local gid = if data then targetGuildId(data, payload) else ""
	local g = if gid ~= "" then GuildStore.get(gid) else nil
	local level = if g then (Progression.levelFromXp(g.xp)) else 1
	local list = {}
	for i, c in Progression.FlagColors do
		table.insert(list, { index = i, rgb = c.rgb, level = c.level, available = c.level <= level })
	end
	return success({ colors = list })
end

-- フラッグ・大戦 -------------------------------------------------------

handlers.joinFlag = function(player, payload)
	local gid: string? = nil
	if typeof(payload) == "table" then
		gid = if typeof(payload.guildId) == "string" then payload.guildId else nil
	elseif typeof(payload) == "string" then
		gid = payload
	end
	local ok, why, args = Matchmaker.joinFlag(player, gid)
	if ok then
		Metrics.onboarding(player, "JoinFlag")
	end
	return if ok then success(nil, "flag.joined") else fail(why, args)
end

handlers.raiseFlag = function(player)
	local ok, why, args = Matchmaker.joinFlag(player, nil)
	if ok then
		Metrics.onboarding(player, "JoinFlag")
	end
	return if ok then success(nil, "flag.raised") else fail(why, args)
end

handlers.leaveFlag = function(player)
	Matchmaker.leaveFlag(player)
	return success(nil, "flag.left")
end

handlers.recruit = function(player)
	local ok, key = Matchmaker.recruit(player)
	return if ok then success(nil, key) else fail(key)
end

handlers.joinBattle = function(player, payload)
	local id = ""
	if typeof(payload) == "table" then
		id = if typeof(payload.id) == "string" then payload.id else ""
	elseif typeof(payload) == "string" then
		id = payload
	end
	local ok, why, args = Matchmaker.joinBattle(player, id)
	return if ok then success(nil, "battle.joining") else fail(why, args)
end

-- 出撃（設計書 4.11）。ロビーの出撃門・掲示板の「出撃する」
handlers.sortie = function(player)
	local ok, key = Matchmaker.sortie(player)
	if ok then
		Metrics.onboarding(player, "JoinFlag")
	end
	return if ok then success(nil, key) else fail(key)
end

-- 無所属の人が部屋と参加先を選ぶ  payload = { id = 戦場, target = 参加先のチームID }
handlers.joinBattleAs = function(player, payload)
	if typeof(payload) ~= "table" or typeof(payload.id) ~= "string" or typeof(payload.target) ~= "string" then
		return fail("common.invalid")
	end
	local ok, why = Matchmaker.joinBattleAs(player, payload.id, payload.target)
	return if ok then success(nil, "battle.joining") else fail(why)
end

handlers.enterEntrance = function(player, payload)
	-- payload = 入口の番号、または { index }
	local index = 0
	if typeof(payload) == "number" then
		index = payload
	elseif typeof(payload) == "table" and typeof(payload.index) == "number" then
		index = payload.index
	end
	local gid = Matchmaker.entranceFlag(index)
	if not gid then
		return fail("flag.entranceEmpty")
	end
	local ok, why, args = Matchmaker.joinFlag(player, gid)
	return if ok then success(nil, "flag.joined") else fail(why, args)
end

-- Old callers cannot bypass automatic allocation.
handlers.raiseFlag = handlers.sortie
handlers.joinFlag = handlers.sortie
handlers.joinBattle = handlers.sortie
handlers.joinBattleAs = function(_player, _payload)
	return fail("common.invalid")
end
handlers.enterEntrance = handlers.sortie

-- 起動 -----------------------------------------------------------------

function LobbyService.start()
	stateEvent = Net.event("LobbyState")
	notifyEvent = Net.event("Notify")
	Matchmaker.setNotify(notify)

	GuardLog.start()
	local limiter = Net.rateLimiter(4, 8, function(player)
		GuardLog.record(player, "lobbyRate")
	end)
	-- DataStore・MemoryStore を読み書きする操作は、もう一段きつく制限する。サーバー全体の 1 分あたりの上限
	-- （60＋人数×10）を 1 人の連打で使い切って、ほかの人の保存・承認・試合結果が遅れないように
	local storeLimiter = Net.rateLimiter(0.5, 5)
	Net.func("LobbyRequest").OnServerInvoke = function(player: Player, action: any, payload: any)
		if typeof(action) ~= "string" or not handlers[action] then
			return fail("common.unknownAction")
		end
		if not limiter(player) then
			return fail("common.tooFast")
		end
		if LobbyService.StoreActions[action] and not storeLimiter(player) then
			return fail("common.tooFast")
		end
		if busy[player] then
			return fail("common.busy")
		end
		local data = PlayerStore.get(player)
		if not data then
			return fail("common.loading")
		end
		-- 最初の職業を選ぶまでは、職業選びと状態の取得だけ
		if not data.starterChosen and action ~= "chooseStarter" and action ~= "getState" and action ~= "gachaInfo" then
			return fail("starter.chooseFirst")
		end
		busy[player] = true
		local ok, result = pcall(handlers[action], player, payload)
		busy[player] = nil
		if not ok then
			warn("[Lobby]", action, result)
			return fail("common.error")
		end
		return result
	end

	local publicPending = false
	local function refreshPublic()
		if publicPending then
			return
		end
		publicPending = true
		task.delay(0.5, function()
			publicPending = false
			for _, p in Players:GetPlayers() do
				LobbyService.pushProfile(p)
			end
		end)
	end
	PlayerStore.PublicChanged:Connect(refreshPublic)
	local visibleMessages: { [Player]: string } = {}
	Players.PlayerRemoving:Connect(function(player)
		visibleMessages[player] = nil
		refreshPublic()
	end)
	PlayerStore.Changed:Connect(function(player: Player)
		GuildChat.prune(player)
		LobbyService.pushProfile(player)
		local data = PlayerStore.get(player)
		if data and visibleMessages[player] ~= data.statusMessage then
			visibleMessages[player] = data.statusMessage
			refreshPublic()
		end
	end)
	Matchmaker.Changed:Connect(function()
		for _, p in Players:GetPlayers() do
			LobbyService.pushBoard(p)
		end
	end)
	local function onPlayerAdded(player: Player)
		if PlayerStore.load(player) then
			local data = PlayerStore.get(player)
			if data and not data.statisticsFirstSeen then
				if not data.starterChosen then
					require(script.Parent.Parent.Common.Statistics).add("newPlayers")
				end
				PlayerStore.update(player, function(d)
					d.statisticsFirstSeen = true
				end)
			end
			pcall(function()
				player:GetPropertyChangedSignal("HasRobloxSubscription"):Connect(function()
					LobbyService.pushProfile(player)
				end)
			end)
			local _, why = Matchmaker.resumeParty(player)
			if why then
				notify(player, { key = why }, "info")
			end
			Metrics.onboarding(player, "EnterLobby")
			if RoomService.current() then
				for _, other in Players:GetPlayers() do
					if other ~= player then
						LobbyService.pushProfile(other)
					end
				end
			end
		end
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end
	Players.PlayerRemoving:Connect(function(p)
		busy[p] = nil
		GuildChat.remove(p)
		if RoomService.current() then
			for _, other in Players:GetPlayers() do
				if other ~= p then
					LobbyService.pushProfile(other)
				end
			end
		end
	end)
	-- ギルドの情報（レベル・人数・承認）は時々変わるので定期的に送り直す
	task.spawn(function()
		while true do
			task.wait(30)
			for _, p in Players:GetPlayers() do
				syncGuild(p)
				LobbyService.pushProfile(p)
			end
		end
	end)
end

return LobbyService
