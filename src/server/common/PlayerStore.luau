--!strict
-- プレイヤーの永続データ（所持品・装備・チケット・ポイント・戦績）。
-- DataStore に保存する。ロビーと戦場を行き来するので、セッションロックで二重書き込みを防ぐ。
-- Studio で API が使えないときはメモリ上だけで動く。

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Loadout = require(Shared.Loadout)
local Jobs = require(Shared.Data.Jobs)
local SystemProfile = require(Shared.SystemProfile)
local MigrationBackup = require(Shared.MigrationBackup)
local Catalog = require(Shared.SystemCatalog)
local LegacyArmors = require(Shared.Data.Armors)
local Settings = require(Shared.Settings)
local Quests = require(Shared.Quests)
local Locale = require(Shared.Locale)

export type JobLoadout = Loadout.JobLoadout
export type EquipmentSet = Loadout.EquipmentSet

export type Data = {
	version: number,
	equipmentVersion: number,
	retiredItems: { [string]: boolean },
	items: { [string]: boolean },
	specialJobs: { [string]: boolean },
	healerAccessMigrated: boolean?,
	statisticsFirstSeen: boolean?,
	job: string,
	loadouts: { [string]: JobLoadout },
	activeSet: number, -- 1, 2, 3（設計書 4.3・4.5 E-9）
	equipmentSets: { EquipmentSet }, -- 3 つの装備セット（職業＋装備一式）
	gold: { free: number, paid: number }, -- お金。無料で得た分と購入した分を分けて持つ（設計書 6）
	starterChosen: boolean, -- 最初の職業を選んで初期装備を受け取ったか（設計書 4.10）
	points: number,
	guildId: string, -- 現在選択中のメインギルド
	guildIds: { string }, -- 最大3つまでの所属ギルド（設計書 11.1b）
	pendingGuild: string, -- 加入申請中のギルド（互換用）
	pendingGuilds: { string }, -- 加入申請中のギルド一覧
	stats: { matches: number, wins: number, kills: number, assists: number, captures: number, damage: number, support: number },
	quests: Quests.State,
	statusMessage: string, -- TextServiceを通した公開メッセージのみ
	lastSeenAt: number,
	settings: { [string]: any }, -- 設定（shared/Settings。設計書 11.8 U-1）
	lastMatchDay: number,
	lastDailyWinDay: number,
	recruitReadyAt: number,
	lastResult: { [string]: any }?,
	lastBattleTeam: { id: string }?,
	receipts: { string },
	tutorialDone: boolean,
	starterGiftSeen: boolean,
}

local STORE_NAME = "PlayerData_v1"
local LOCK_STALE_SECONDS = 90
local AUTOSAVE_SECONDS = 60

local PlayerStore = {}

local store: DataStore? = nil
local memoryOnly = false
local closing = false
local profiles: { [Player]: Data } = {}
local saving: { [Player]: boolean } = {}
local releasing: { [Player]: boolean } = {}
local erasing: { [number]: boolean } = {}
local eraseTokens: { [number]: string } = {}
local committedClaims: { [number]: string } = {}
local beforeRelease: { (Player) -> () } = {}
local publicMessages: { [Player]: string } = {}
local publicEvent = Instance.new("BindableEvent")
PlayerStore.PublicChanged = publicEvent.Event
-- 11/13 Claude：他人の保存データは読まない。メッセージはギルドの記録、在席はGuildPresenceから出す（E-32・D-19）
local GuildPresence = require(script.Parent.GuildPresence)
GuildPresence.Changed:Connect(function()
	publicEvent:Fire(0)
end)
local changedEvent = Instance.new("BindableEvent")
PlayerStore.Changed = changedEvent.Event -- (player, data)

do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		memoryOnly = RunService:IsStudio()
		warn("[PlayerStore] DataStore が使えないため、メモリ上だけで動きます:", result)
	end
end

local DATA_VERSION = SystemProfile.Version

-- 本文は書いたとき（作者がいる）にフィルターを通した結果だけを保存する。作者がこのサーバーに入るたびに
-- 通し直し、フィルターの更新を反映する。通し直しに失敗したら、前に通った保存済みの結果を使う。
-- FilterStringAsync は作者が同じサーバーにいないと失敗する（公式・11/13 A実機）。11/13ユーザー決定：
-- 作者がいないときは保存済みのフィルター済み本文をそのまま見せてよい（D-19）。
local function filteredMessage(text: any, userId: number): string
	if type(text) ~= "string" or text == "" then
		return ""
	end
	local ok, result = require(script.Parent.TextFilter).forBroadcast(text, userId, true)
	return if ok then result else text
end

-- 所属ギルドの記録の本文をそろえる処理（ProfileMirror）へ知らせる。GuildStoreとの循環参照を避ける
local messageEvent = Instance.new("BindableEvent")
PlayerStore.MessageChanged = messageEvent.Event -- (userId, guildIds, text)
local function mirrorMessage(userId: number, guildIds: { string }, text: string)
	messageEvent:Fire(userId, guildIds, text)
end

local function guildIdsOf(data: Data): { string }
	local ids = table.clone(data.guildIds or {})
	if data.guildId ~= "" and not table.find(ids, data.guildId) then
		table.insert(ids, data.guildId)
	end
	return ids
end

local function newerFormat(data: any): boolean
	return type(data) == "table"
		and (
			(type(data.version) == "number" and data.version > DATA_VERSION)
			or (type(data.equipmentVersion) == "number" and data.equipmentVersion > SystemProfile.EquipmentVersion)
		)
end

local function defaultData(): Data
	return {
		version = DATA_VERSION,
		equipmentVersion = 1,
		retiredItems = {},
		items = {},
		specialJobs = {},
		healerAccessMigrated = true,
		job = Jobs.starterJob,
		loadouts = {},
		activeSet = 1,
		equipmentSets = Loadout.defaultSets(Jobs.starterJob, nil),
		gold = { free = Config.Gacha.StarterGold, paid = 0 },
		starterChosen = false,
		points = 0,
		guildId = "",
		guildIds = {},
		pendingGuild = "",
		pendingGuilds = {},
		stats = { matches = 0, wins = 0, kills = 0, assists = 0, captures = 0, damage = 0, support = 0 },
		quests = Quests.default(os.time()),
		statusMessage = "",
		lastSeenAt = 0,
		settings = Settings.default() :: any,
		lastMatchDay = 0,
		lastDailyWinDay = 0,
		recruitReadyAt = 0,
		lastResult = nil,
		receipts = {},
		tutorialDone = false,
		starterGiftSeen = false,
	}
end

-- 古いデータを今の形にそろえる
local function reconcile(data: any): Data
	-- 版 1 → 2：チケットをお金に（1 枚 = ガチャ 1 回分）。版 1 の人は戦士の初期装備を持っているので選択済み扱い
	if (data.version or 1) < 2 then
		local t = data.tickets or { free = 0, paid = 0 }
		data.gold = { free = t.free * Config.Gacha.PullCost, paid = t.paid * Config.Gacha.PullCost }
		data.tickets = nil
		data.starterChosen = next(data.items or {}) ~= nil
		data.version = 2
	end
	local discarded: { [string]: boolean } = {}
	for id in LegacyArmors.byId do
		discarded[id] = true
	end
	local migrated, why = SystemProfile.migrate(data, Catalog, discarded)
	assert(migrated, why)
	data = migrated
	data.xp, data.achievements, data.title = nil, nil, nil
	-- 旧単一所属は既定の空配列で上書きする前に移行する。
	if data.guildIds == nil then
		data.guildIds = if data.guildId and data.guildId ~= "" then { data.guildId } else {}
	end
	if data.pendingGuilds == nil then
		data.pendingGuilds = if data.pendingGuild and data.pendingGuild ~= "" then { data.pendingGuild } else {}
	end
	local base = defaultData() :: any
	for k, v in base do
		if data[k] == nil then
			data[k] = v
		end
	end
	for k, v in base.stats do
		if data.stats[k] == nil then
			data.stats[k] = v
		end
	end
	if not data.guildIds then
		data.guildIds = if data.guildId and data.guildId ~= "" then { data.guildId } else {}
	end
	if not data.pendingGuilds then
		data.pendingGuilds = if data.pendingGuild and data.pendingGuild ~= "" then { data.pendingGuild } else {}
	end
	if not data.guildId and #data.guildIds > 0 then
		data.guildId = data.guildIds[1]
	end
	data.quests = Quests.normalize(data.quests, os.time())
	return data
end

-- 最初の職業を選び、その初期装備一式を受け取る。すでに選んでいたら false
function PlayerStore.chooseStarter(data: Data, jobId: string): boolean
	if not table.find(Jobs.starterChoices, jobId) then
		return false
	end
	local kit = Loadout.randomStarterKit(jobId)
	if not kit then
		return false
	end
	local selected = SystemProfile.chooseStarter(data, jobId, kit, Catalog)
	if not selected then
		return false
	end
	for k, v in selected do
		(data :: any)[k] = v
	end
	return true
end

-- 装備セットを切り替える（設計書 4.3・4.5 E-9）
function PlayerStore.setActiveSet(data: Data, setIndex: number): boolean
	if setIndex < 1 or setIndex > 3 or setIndex ~= math.floor(setIndex) then
		return false
	end
	data.activeSet = setIndex
	local s = data.equipmentSets[setIndex]
	if s then
		data.job = s.job
		data.loadouts[s.job] = s.loadout
	end
	return true
end

local function key(userId: number): string
	return "u_" .. userId
end

local function now(): number
	return os.time()
end

-- ロックを取りつつ読み込む。ほかのサーバーが持っていれば少し待つ
local function loadFromStore(userId: number): (Data?, string?)
	if memoryOnly then
		return defaultData()
	end
	if store == nil then
		return nil
	end
	local ds = store :: DataStore
	for _ = 1, 8 do
		local lockedByOther = false
		local newerVersion = false
		local deletionPending = false
		local malformed = false
		local ok, result = pcall(function()
			return ds:UpdateAsync(key(userId), function(old: any)
				lockedByOther, newerVersion, deletionPending, malformed = false, false, false, false
				if type(old) == "table" and old.erasing ~= nil then
					deletionPending = true
					return nil
				end
				if newerFormat(old) then
					newerVersion = true
					return nil -- 新しい形式の所持品/セットやロックを変更しない。
				end
				if old ~= nil and not PlayerStore.prepareRecovery(old) then
					malformed = true
					return nil -- 壊れた値を初期プロフィールやロックで上書きしない。
				end
				local data = old
				if data == nil then
					data = defaultData()
				end
				local lock = data.lock
				if lock and lock.jobId ~= game.JobId and now() - lock.at < LOCK_STALE_SECONDS then
					lockedByOther = true
					return nil -- 書き込まない
				end
				-- ロック確保と移行前の写しを同じUpdateAsyncで保存してから移行する。
				data = MigrationBackup.prepare(data, DATA_VERSION, SystemProfile.EquipmentVersion, now(), Config.MigrationBackupRetentionSeconds)
				data.lock = { jobId = game.JobId, at = now() }
				return data
			end)
		end)
		if ok and newerVersion then
			return nil, "kick.newerData"
		end
		if ok and deletionPending then
			return nil, "kick.erasing"
		end
		if ok and malformed then
			return nil, "kick.invalidProfile"
		end
		if ok and not lockedByOther and result then
			local data = result :: any
			data.lock = nil
			return reconcile(data)
		end
		if not ok then
			warn("[PlayerStore] 読み込み失敗:", result)
			if RunService:IsStudio() then
				-- Studio で API アクセスが許可されていない：メモリ上だけで続ける
				memoryOnly = true
				return defaultData()
			end
		end
		task.wait(2)
	end
	return nil
end

local function saveToStore(userId: number, data: Data, release: boolean): boolean
	if memoryOnly then
		return true
	end
	if store == nil then
		return false
	end
	local ds = store :: DataStore
	for _ = 1, 3 do
		local ok, result = pcall(function()
			return ds:UpdateAsync(key(userId), function(old: any)
				if newerFormat(old) or (type(old) == "table" and old.erasing ~= nil) then
					return nil -- 更新前のサーバーから新形式を上書きしない。
				end
				if not old or not old.lock or old.lock.jobId ~= game.JobId then
					-- ほかのサーバーがロックを持っている：上書きしない
					return nil
				end
				local copy = MigrationBackup.retain(data, now(), Config.MigrationBackupRetentionSeconds) :: any
				copy.lastSeenAt = now()
				copy.lock = if release then nil else { jobId = game.JobId, at = now() }
				return copy
			end)
		end)
		if ok then
			return result ~= nil
		end
		warn("[PlayerStore] 保存失敗:", result)
		task.wait(1)
	end
	return false
end

function PlayerStore.load(player: Player): Data?
	local data, reason = loadFromStore(player.UserId)
	if not data then
		player:Kick(Locale.t(reason or "kick.loadFailed", nil, Locale.fromLocaleId(player.LocaleId)))
		if reason == "kick.invalidProfile" then
			-- ログ保存の失敗/待ちで接続拒否や元データの保護を妨げない。
			task.spawn(function()
				local ok, saved = pcall(function()
					return require(script.Parent.OperationsStore).profileIssue(player.UserId)
				end)
				if not ok or not saved then
					warn("[PlayerStore] Invalid profile detected; operations notification could not be saved", player.UserId)
				end
			end)
		end
		return nil
	end
	if player.Parent == nil then
		saveToStore(player.UserId, data, true)
		return nil
	end
	local message = filteredMessage(data.statusMessage, player.UserId)
	if player.Parent ~= Players then
		saveToStore(player.UserId, data, true)
		return nil
	end
	data.lastSeenAt = now()
	data.statusMessage = message -- 通し直した結果（次の保存で残す）
	publicMessages[player] = message
	profiles[player] = data
	GuildPresence.clearErased(player.UserId)
	mirrorMessage(player.UserId, guildIdsOf(data), message)
	changedEvent:Fire(player, data)
	return data
end

function PlayerStore.get(player: Player): Data?
	return if releasing[player] then nil else profiles[player]
end

-- 公開項目だけ。このサーバーにいる人は今回通した本文、いない人はギルドの記録の本文（書いたときに通したもの）。
-- 在席と最後のログインはギルドごとの GuildPresence（他人の保存データは読まない）。
function PlayerStore.publicProfile(userId: number, guild: any?): any
	if erasing[userId] then
		return { message = "", online = false, lastSeenAt = 0 }
	end
	local player = Players:GetPlayerByUserId(userId)
	local data = if player then PlayerStore.get(player) else nil
	if data then
		return { message = publicMessages[player :: Player] or "", lastSeenAt = now(), online = true }
	end
	local message = ""
	if type(guild) == "table" and type(guild.profileMessages) == "table" then
		local text = guild.profileMessages[tostring(userId)]
		message = if type(text) == "string" then text else ""
	end
	local presence = GuildPresence.of(if type(guild) == "table" then guild.id else nil, userId)
	return { message = message, online = presence.online, lastSeenAt = presence.seenAt }
end

-- データを変更する。fn の中で data を書き換える
function PlayerStore.update(player: Player, fn: (Data) -> ())
	local data = profiles[player]
	if not data or releasing[player] then
		return
	end
	fn(data)
	changedEvent:Fire(player, data)
end

local function copyData(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value do
		copy[k] = copyData(v)
	end
	return copy
end

-- 復旧候補だけを現行形式へ移行する。保存・ロック取得・既存プロフィールの変更は行わない。
function PlayerStore.prepareRecovery(value: any): (Data?, string?)
	if type(value) == "table" and value.erasing ~= nil then
		return nil, "erasure-pending"
	end
	if type(value) ~= "table" or newerFormat(value) then
		return nil, "unsupported-format"
	end
	if type(value.version) ~= "number" or value.version < 1 or value.version ~= math.floor(value.version) then
		return nil, "invalid-profile"
	end
	if
		(value.version >= 2 and type(value.gold) ~= "table")
		or (value.stats ~= nil and type(value.stats) ~= "table")
		or (value.receipts ~= nil and type(value.receipts) ~= "table")
	then
		return nil, "invalid-profile"
	end
	local ok, candidate = pcall(reconcile, copyData(value))
	if not ok then
		return nil, "invalid-profile"
	end
	local function validBalance(amount: any): boolean
		return type(amount) == "number" and amount == amount and amount >= 0 and amount < math.huge
	end
	if not validBalance(candidate.gold.free) or not validBalance(candidate.gold.paid) or not validBalance(candidate.points) then
		return nil, "invalid-balance"
	end
	(candidate :: any).lock = nil
	return candidate, nil
end

-- 移動・退出直前に、戦場の未精算報酬などを同じ保存に含める。コールバックは yield しない。
function PlayerStore.onBeforeRelease(fn: (Player) -> ())
	table.insert(beforeRelease, fn)
end

function PlayerStore.save(player: Player, release: boolean?): boolean
	if release then
		return PlayerStore.release(player)
	end
	while saving[player] do
		task.wait(0.05)
	end
	local data = profiles[player]
	if not data or releasing[player] then
		return false
	end
	saving[player] = true
	local ok = saveToStore(player.UserId, copyData(data), false)
	saving[player] = nil
	return ok
end

-- 他の保存/退出と直列化し、保存成功後に公開メッセージだけ反映する。
function PlayerStore.setMessage(player: Player, text: string): boolean
	while saving[player] do
		task.wait(0.05)
	end
	local data = PlayerStore.get(player)
	if not data or erasing[player.UserId] then
		return false
	end
	saving[player] = true
	local candidate = copyData(data)
	candidate.statusMessage = text
	local ok = saveToStore(player.UserId, candidate, false)
	saving[player] = nil
	if ok and profiles[player] == data and not erasing[player.UserId] then
		data.statusMessage = text
		publicMessages[player] = text
		mirrorMessage(player.UserId, guildIdsOf(data), text)
		changedEvent:Fire(player, data)
	end
	return ok
end

-- テレポート直前などに呼ぶ：保存してロックを外す
function PlayerStore.release(player: Player): boolean
	while saving[player] do
		task.wait(0.05)
	end
	local data = profiles[player]
	if not data then
		return true
	end
	for _, fn in beforeRelease do
		fn(player)
	end
	releasing[player] = true
	saving[player] = true
	local ok = saveToStore(player.UserId, copyData(data), true)
	if ok then
		profiles[player] = nil
		publicMessages[player] = nil
	end
	saving[player] = nil
	releasing[player] = nil
	return ok
end

-- データ消去（Roblox の Right to Erasure の依頼。設計書 7）：その人の保存データを消す。
-- 消す前に入っていた（申請していた）ギルドを返す（ギルドの記録からも名前を消すため）。サーバーにいる人は先に退出させておくこと
function PlayerStore.erase(userId: number, beforeDelete: (({ string }) -> boolean)?, resumeToken: string?): (boolean, { string })
	local guilds: { string } = {}
	if userId <= 0 or userId >= math.huge or userId ~= math.floor(userId) or erasing[userId] then
		return false, guilds
	end
	if memoryOnly then
		return not beforeDelete or beforeDelete(guilds), guilds
	end
	local ds = store
	if ds == nil then
		return false, guilds
	end
	local function add(id: any)
		if type(id) == "string" and id ~= "" and not table.find(guilds, id) then
			table.insert(guilds, id)
		end
	end
	local removed = false
	local token = resumeToken or eraseTokens[userId] or HttpService:GenerateGUID(false)
	erasing[userId] = true
	publicEvent:Fire(userId)
	-- 保存成功後に通信だけ失敗する場合も、次の再試行で同じ削除権を確認できるよう先に保持（明示再開トークン指定時は自分のトークンを上書きしない）。
	if resumeToken == nil then
		eraseTokens[userId] = token
	end
	local ok, err = pcall(function(): any
		-- 同じキーのUpdateAsyncで削除権を確保。関連処理がyieldしても、新規読込/古い保存を止める。
		local mustMatchClaim = resumeToken ~= nil or committedClaims[userId] == token
		local old = (ds :: DataStore):UpdateAsync(key(userId), function(current: any, info: DataStoreKeyInfo?)
			if type(current) == "table" then
				if newerFormat(current) then
					return nil
				end
				if current.lock and current.lock.jobId ~= "erase:" .. token and now() - current.lock.at < LOCK_STALE_SECONDS then
					return nil
				end
				if current.erasing ~= nil then
					if current.erasing ~= token then
						return nil
					end
				elseif mustMatchClaim then
					-- 削除完了後に別サーバーで新規作成されたプロフィールを、古い再開トークンで消さない。
					return nil
				end
			elseif current ~= nil then
				return nil
			end
			local claimed: any = if current then table.clone(current) else {}
			claimed.erasing = token
			claimed.lock = { jobId = "erase:" .. token, at = now() }
			return claimed, if info then info:GetUserIds() else nil, if info then info:GetMetadata() else nil
		end)
		if not old then
			return nil
		end
		committedClaims[userId] = token
		if type(old) == "table" then
			for _, id in old.guildIds or {} do
				add(id)
			end
			add(old.guildId)
			for _, id in old.pendingGuilds or {} do
				add(id)
			end
			add(old.pendingGuild)
		end
		-- 関連データを先に消す。失敗したら参照先を残し、安全に再試行できるようにする。
		if beforeDelete and not beforeDelete(guilds) then
			return nil
		end
		-- 今の保存データだけを消す。過去版には触れない（11/8 ユーザー決定・7.2）。過去版はRobloxが上書きの30日後に自動で消し、
		-- その間は間違えて消したときに戻せる。過去版を消す命令（RemoveVersionAsync）は非推奨で、本物での挙動も確かめられないため使わない。
		(ds :: DataStore):RemoveAsync(key(userId))
		removed = true
		eraseTokens[userId] = nil
		committedClaims[userId] = nil
		return nil
	end)
	erasing[userId] = nil
	if not ok then
		warn("[PlayerStore] データ消去に失敗:", err)
	end
	return ok and removed, guilds
end

function PlayerStore.isMemoryOnly(): boolean
	return memoryOnly
end

-- Owner-only test changes; retain shared membership and receipt idempotency.
function PlayerStore.testAccount(player: Player, action: string): boolean
	if player.UserId ~= Config.TestAccountOwnerUserId or closing or saving[player] or releasing[player] then
		return false
	end
	local current = profiles[player]
	if not current or (action ~= "reset" and action ~= "grant") then
		return false
	end
	local candidate = if action == "reset" then defaultData() else copyData(current)
	if action == "reset" then
		for _, field in { "receipts", "guildId", "guildIds", "pendingGuild", "pendingGuilds" } do
			(candidate :: any)[field] = copyData((current :: any)[field])
		end
	else
		if not candidate.starterChosen then
			PlayerStore.chooseStarter(candidate, Jobs.starterJob)
		end
		for id in Catalog do
			candidate.items[id] = true
		end
		for _, job in Jobs.list do
			candidate.specialJobs[job.id] = true
		end
	end
	saving[player], releasing[player] = true, true
	local ok = saveToStore(player.UserId, candidate, false)
	if ok then
		profiles[player] = candidate
	end
	saving[player], releasing[player] = nil, nil
	if ok then
		changedEvent:Fire(player, candidate)
	end
	return ok
end

function PlayerStore.markClosing()
	closing = true
end
function PlayerStore.isClosing(): boolean
	return closing
end

function PlayerStore.start()
	Players.PlayerRemoving:Connect(function(player)
		PlayerStore.release(player)
	end)
	task.spawn(function()
		-- 各プレイヤーを AUTOSAVE_SECONDS ごとに保存する。全員を同時に保存すると DataStore の順番待ちが詰まり、
		-- そのとき操作した人の保存（購入の確定など）が待たされるので、ユーザーIDで 1 秒ずつずらして散らす。
		-- 変更のないプレイヤーもロックを更新する（90秒で失効させない）。
		local tick = 0
		while true do
			task.wait(1)
			tick += 1
			local slot = tick % AUTOSAVE_SECONDS
			for player in profiles do
				if profiles[player] and player.UserId % AUTOSAVE_SECONDS == slot then
					task.spawn(PlayerStore.save, player, false)
				end
			end
		end
	end)
	game:BindToClose(function()
		PlayerStore.markClosing()
		if RunService:IsStudio() and memoryOnly then
			return
		end
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				PlayerStore.release(player)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)
end

return PlayerStore
