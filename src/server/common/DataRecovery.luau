--!strict
-- サーバー専用の保守処理。Remoteやチャットコマンドへ公開せず、承認済みの復旧時だけ呼び出す。
local DataStores = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Progression = require(ReplicatedStorage.Shared.Progression)
local PlayerStore = require(script.Parent.PlayerStore)
local MigrationBackup = require(ReplicatedStorage.Shared.MigrationBackup)
local Config = require(ReplicatedStorage.Shared.Config)
local Recovery = {}

local function online(userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	return player ~= nil and player.Parent ~= nil
end

local function validId(userId: number): boolean
	return userId > 0 and userId < math.huge and userId == math.floor(userId)
end

-- 読み取りだけ。ページは呼び出し側で順にたどる。
function Recovery.versions(userId: number): (any?, string?)
	if not validId(userId) then
		return nil, "invalid-user"
	end
	local ok, pages = pcall(function()
		return DataStores:GetDataStore("PlayerData_v1"):ListVersionsAsync("u_" .. userId, Enum.SortDirection.Descending, nil, nil, 50)
	end)
	return if ok then pages else nil, if ok then nil else "read-failed"
end

function Recovery.inspect(userId: number, version: string): (any?, string?)
	if not validId(userId) or version == "" then
		return nil, "invalid-request"
	end
	local ok, value = pcall(function()
		return DataStores:GetDataStore("PlayerData_v1"):GetVersionAsync("u_" .. userId, version)
	end)
	if not ok then
		return nil, "read-failed"
	end
	return PlayerStore.prepareRecovery(value)
end

-- 移行直前の写しを保守担当が読み出す。自動復旧・Remote公開はしない。
function Recovery.inspectMigrationBackup(userId: number, targetFormat: string): (any?, string?)
	if not validId(userId) or targetFormat == "" then
		return nil, "invalid-request"
	end
	local ok, value = pcall(function()
		return DataStores:GetDataStore("PlayerData_v1"):GetAsync("u_" .. userId)
	end)
	if not ok then
		return nil, "read-failed"
	end
	if type(value) ~= "table" or value.erasing ~= nil then
		return nil, "unavailable"
	end
	local raw = MigrationBackup.read(value, targetFormat, os.time(), Config.MigrationBackupRetentionSeconds)
	return raw, if raw then nil else "unavailable"
end

local function sameReceipts(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then
		return false
	end
	for _, id in a do
		if type(id) ~= "string" or not table.find(b, id) then
			return false
		end
	end
	for _, id in b do
		if type(id) ~= "string" or not table.find(a, id) then
			return false
		end
	end
	return true
end

-- 調査時の最新Versionと一致した場合のみ復旧。並行更新・プレイ中・購入の巻き戻しは拒否。
function Recovery.restore(userId: number, sourceVersion: string, expectedVersion: string): (boolean, string?)
	if not validId(userId) or expectedVersion == "" then
		return false, "invalid-request"
	end
	if online(userId) then
		return false, "player-online"
	end
	local candidate, why = Recovery.inspect(userId, sourceVersion)
	if not candidate then
		return false, why
	end
	local reason = "changed-version"
	local ok, result = pcall(function()
		return DataStores:GetDataStore("PlayerData_v1"):UpdateAsync("u_" .. userId, function(current: any, info: DataStoreKeyInfo)
			reason = "changed-version"
			if not info or info.Version ~= expectedVersion or type(current) ~= "table" then
				return nil
			end
			if online(userId) or (current.lock and os.time() - current.lock.at < 90) then
				reason = "player-online"
				return nil
			end
			-- 11/17 Claude（#395）：今の値が壊れている人（入室で拒否され運営へ通知される人）こそ戻す対象なので、
			-- 壊れた値は受け付ける。新しい形式と削除中だけは、これまでどおり変更しない。
			local _, currentWhy = PlayerStore.prepareRecovery(current)
			if currentWhy == "unsupported-format" or currentWhy == "erasure-pending" then
				reason = "unsupported-format"
				return nil
			end
			if not sameReceipts(candidate.receipts, current.receipts or {}) then
				reason = "receipts-changed"
				return nil
			end
			-- 所属は共有ギルドと別保存なので巻き戻さず、現在の関係を保持する。
			local restored = table.clone(candidate) :: any
			-- 復旧でも、現在保存されている期限内の移行前の写しを消さない。
			restored.migrationBackups = MigrationBackup.retain(current, os.time(), Config.MigrationBackupRetentionSeconds).migrationBackups
			for _, field in { "guildId", "guildIds", "pendingGuild", "pendingGuilds" } do
				restored[field] = current[field]
			end
			-- 戻した結果も壊れていれば書かない（今の所属の値が壊れている場合など）。
			if not PlayerStore.prepareRecovery(restored) then
				reason = "invalid-profile"
				return nil
			end
			return restored, info:GetUserIds(), info:GetMetadata()
		end)
	end)
	if ok and result ~= nil then
		pcall(function()
			require(script.Parent.OperationsStore).resolveProfileIssue(userId)
		end)
	end
	return ok and result ~= nil, if not ok then "write-failed" elseif result == nil then reason else nil
end

export type Request = { userId: number, sourceVersion: string, expectedVersion: string }
export type Plan = { requests: { Request }, blocked: { { userId: number, reason: string } } }

-- 書き込まずに、事故前時刻を使って全プロフィールの復旧計画を作る。
-- 版の保持期限を過ぎたキー/購入差分は自動修復しない。
function Recovery.planAt(cutoffMillis: number): (Plan?, string?)
	if cutoffMillis <= 0 or cutoffMillis > os.time() * 1000 or cutoffMillis ~= math.floor(cutoffMillis) then
		return nil, "invalid-time"
	end
	local plan: Plan = { requests = {}, blocked = {} }
	local ok = pcall(function()
		local ds = DataStores:GetDataStore("PlayerData_v1")
		local pages = ds:ListKeysAsync("u_", 50)
		while true do
			for _, entry in pages:GetCurrentPage() do
				local id = tonumber(string.match(entry.KeyName, "^u_(%d+)$"))
				if not id or not validId(id) then
					continue
				end
				local options = Instance.new("DataStoreGetOptions")
				options.UseCache = false
				local current, info = ds:GetAsync(entry.KeyName, options)
				local candidate, reason = PlayerStore.prepareRecovery(current)
				local sourceVersion: string? = nil
				if not info or not candidate then
					reason = reason or "missing-current"
				elseif online(id) or (current.lock and os.time() - current.lock.at < 90) then
					reason = "player-online"
				else
					local versions = ds:ListVersionsAsync(entry.KeyName, Enum.SortDirection.Descending, nil, cutoffMillis, 50)
					-- 最も新しい対象版が削除印なら、古い版へさかのぼって復活させない。
					local source = versions:GetCurrentPage()[1]
					if not source or source.IsDeleted then
						reason = "missing-source"
					else
						local past, why = Recovery.inspect(id, source.Version)
						if past and sameReceipts(past.receipts, candidate.receipts) then
							sourceVersion = source.Version
						else
							reason = why or "receipts-changed"
						end
					end
				end
				if sourceVersion then
					table.insert(plan.requests, { userId = id, sourceVersion = sourceVersion, expectedVersion = info.Version })
				else
					table.insert(plan.blocked, { userId = id, reason = reason or "invalid-profile" })
				end
			end
			if pages.IsFinished then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	return if ok then plan else nil, if ok then nil else "read-failed"
end

-- 一括処理でも各人のVersionを再検査。失敗した位置で止め、部分成功を必ず返す。
function Recovery.restoreBatch(requests: { Request }): (boolean, { { userId: number, ok: boolean, reason: string? } })
	local seen: { [number]: boolean } = {}
	for _, request in requests do
		if not validId(request.userId) or seen[request.userId] or request.sourceVersion == "" or request.expectedVersion == "" then
			return false, {}
		end
		seen[request.userId] = true
	end
	local results = {}
	for _, request in requests do
		local ok, reason = Recovery.restore(request.userId, request.sourceVersion, request.expectedVersion)
		table.insert(results, { userId = request.userId, ok = ok, reason = reason })
		if not ok then
			return false, results
		end
	end
	return true, results
end

local function listAllKeys(store: DataStore, prefix: string?): { string }
	local keys: { string } = {}
	local pages = store:ListKeysAsync(prefix, 50)
	while true do
		for _, entry in pages:GetCurrentPage() do
			table.insert(keys, entry.KeyName)
		end
		if pages.IsFinished then
			break
		end
		pages:AdvanceToNextPageAsync()
	end
	return keys
end

local function listOrderedValues(store: OrderedDataStore): { [string]: number }
	local values: { [string]: number } = {}
	local pages = store:GetSortedAsync(true, 100)
	while true do
		for _, row in pages:GetCurrentPage() do
			values[row.key] = row.value
		end
		if pages.IsFinished then
			break
		end
		pages:AdvanceToNextPageAsync()
	end
	return values
end

local function syncOrderedStore(store: OrderedDataStore, existingValues: { [string]: number }, targetValues: { [string]: number })
	for key, value in targetValues do
		if existingValues[key] ~= value then
			store:SetAsync(key, value)
		end
	end
	for key in existingValues do
		if targetValues[key] == nil then
			store:RemoveAsync(key)
		end
	end
end

local function guildNameKey(name: string): string
	local trimmed = string.match(name, "^%s*(.-)%s*$") or ""
	return string.lower(trimmed)
end

local function validCounter(value: any): boolean
	return type(value) == "number" and value >= 0 and value <= 9007199254740991 and value == math.floor(value)
end

local function freshValue(store: DataStore, key: string): (any, DataStoreKeyInfo?)
	local options = Instance.new("DataStoreGetOptions")
	options.UseCache = false
	return store:GetAsync(key, options)
end

local SHARED_STORE_PREFIXES: { [string]: string } = {
	Guilds_v1 = "g_",
	GuildNames_v1 = "",
	GuildResultQueue_v1 = "",
}

local SHARED_STORE_ORDER: { string } = { "Guilds_v1", "GuildNames_v1", "GuildResultQueue_v1" }

local function validateSharedRecord(storeName: string, key: string, value: any): (boolean, string?)
	if storeName == "Guilds_v1" then
		if type(value) ~= "table" or type(value.id) ~= "string" or value.id == "" or key ~= "g_" .. value.id then
			return false, "invalid-guild"
		end
		if value.dissolved ~= nil and type(value.dissolved) ~= "boolean" then
			return false, "invalid-guild"
		end
		if value.weekly ~= nil then
			if type(value.weekly) ~= "table" or not validCounter(value.weekly.week) or not validCounter(value.weekly.points) then
				return false, "invalid-guild"
			end
		end
		if not value.dissolved then
			local actualMembers = 0
			if type(value.members) == "table" then
				for _ in value.members do
					actualMembers += 1
				end
			end
			if
				type(value.stats) ~= "table"
				or not validCounter(value.stats.points)
				or type(value.name) ~= "string"
				or guildNameKey(value.name) == ""
				or (value.nameToken ~= nil and type(value.nameToken) ~= "string")
				or (value.recruitPublished ~= nil and type(value.recruitPublished) ~= "boolean")
				or type(value.members) ~= "table"
				or type(value.ownerId) ~= "number"
				or value.members[tostring(value.ownerId)] == nil
				or value.memberCount ~= actualMembers
			then
				return false, "invalid-guild"
			end
		end
		return true, nil
	elseif storeName == "GuildNames_v1" then
		if key == "" or guildNameKey(key) ~= key then
			return false, "invalid-name-reservation"
		end
		if type(value) == "string" and value ~= "" then
			return true, nil
		end
		if type(value) == "table" then
			if value.released == true then
				return true, nil
			end
			if type(value.id) == "string" and value.id ~= "" and (value.token == nil or type(value.token) == "string") then
				return true, nil
			end
		end
		return false, "invalid-name-reservation"
	elseif storeName == "GuildResultQueue_v1" then
		if
			type(value) ~= "table"
			or not validCounter(value.at)
			or type(value.id) ~= "string"
			or value.id == ""
			or type(value.matchId) ~= "string"
			or value.matchId == ""
			or key ~= value.matchId .. "|" .. value.id
			or type(value.result) ~= "table"
			or type(value.result.won) ~= "boolean"
			or not validCounter(value.result.points)
			or not validCounter(value.result.xp)
			or not validCounter(value.result.captures)
		then
			return false, "invalid-queue-item"
		end
		return true, nil
	end
	return false, "invalid-store"
end

-- 読取専用：共有ストア（Guilds_v1・GuildNames_v1・GuildResultQueue_v1）の過去版を取得・検証する（7.2 手順2・3、#361⑤）。
function Recovery.inspectShared(storeName: string, key: string, version: string): (any?, string?)
	if SHARED_STORE_PREFIXES[storeName] == nil or key == "" or version == "" then
		return nil, "invalid-request"
	end
	local ok, value = pcall(function()
		return DataStores:GetDataStore(storeName):GetVersionAsync(key, version)
	end)
	if not ok then
		return nil, "read-failed"
	end
	local valid, reason = validateSharedRecord(storeName, key, value)
	if not valid then
		return nil, reason
	end
	return value, nil
end

-- 調査時の現在Versionと一致した場合のみ共有キーを過去版へ戻す（sourceVersion == nil の場合は基準時刻後に作られた不要キーをVersion確認のうえで除去）。
function Recovery.restoreShared(storeName: string, key: string, sourceVersion: string?, expectedVersion: string): (boolean, string?)
	if SHARED_STORE_PREFIXES[storeName] == nil or key == "" or expectedVersion == "" or (sourceVersion ~= nil and sourceVersion == "") then
		return false, "invalid-request"
	end
	if #Players:GetPlayers() > 0 then
		return false, "server-active"
	end
	if sourceVersion == nil then
		if expectedVersion == "missing" then
			return false, "invalid-request"
		end
		local readOk, _, info = pcall(function()
			return freshValue(DataStores:GetDataStore(storeName), key)
		end)
		if not readOk then
			return false, "read-failed"
		end
		if not info or info.Version ~= expectedVersion then
			return false, "changed-version"
		end
		local remOk = pcall(function()
			DataStores:GetDataStore(storeName):RemoveAsync(key)
		end)
		return remOk, if remOk then nil else "write-failed"
	end
	local candidate, why = Recovery.inspectShared(storeName, key, sourceVersion)
	if not candidate then
		return false, why
	end
	local reason = "changed-version"
	local ok, result = pcall(function()
		return DataStores:GetDataStore(storeName):UpdateAsync(key, function(current: any, info: DataStoreKeyInfo)
			reason = "changed-version"
			if expectedVersion == "missing" then
				if current ~= nil or (info and info.Version ~= nil and info.Version ~= "") then
					return nil
				end
			elseif not info or info.Version ~= expectedVersion then
				return nil
			end
			if #Players:GetPlayers() > 0 then
				reason = "server-active"
				return nil
			end
			local userIds = if info and type((info :: any).GetUserIds) == "function" then info:GetUserIds() else nil
			local metadata = if info and type((info :: any).GetMetadata) == "function" then info:GetMetadata() else nil
			local restored = if type(candidate) == "table" then table.clone(candidate) else candidate
			return restored, userIds, metadata
		end)
	end)
	return ok and result ~= nil, if not ok then "write-failed" elseif result == nil then reason else nil
end

export type SharedRequest = { storeName: string, key: string, sourceVersion: string?, expectedVersion: string }
export type SharedBlocked = { storeName: string, key: string, reason: string, expectedVersion: string? }
export type SharedPlan = { requests: { SharedRequest }, blocked: { SharedBlocked } }

-- 読取専用（書込み0件）：基準時刻以前の共有ストア（Guilds_v1・GuildNames_v1・GuildResultQueue_v1）全キーの復旧計画を作る（7.2 手順2・3）。
function Recovery.planSharedAt(cutoffMillis: number, knownKeysByStore: { [string]: { string } }?): (SharedPlan?, string?)
	if cutoffMillis <= 0 or cutoffMillis > os.time() * 1000 or cutoffMillis ~= math.floor(cutoffMillis) then
		return nil, "invalid-time"
	end
	if #Players:GetPlayers() > 0 then
		return nil, "server-active"
	end
	local plan: SharedPlan = { requests = {}, blocked = {} }
	local ok = pcall(function()
		local seenGuildNames: { [string]: string } = {}
		for _, storeName in SHARED_STORE_ORDER do
			local prefix = SHARED_STORE_PREFIXES[storeName]
			local ds = DataStores:GetDataStore(storeName)
			local keySet: { [string]: boolean } = {}
			local keys: { string } = {}
			for _, key in listAllKeys(ds, if prefix ~= "" then prefix else nil) do
				if not keySet[key] then
					keySet[key] = true
					table.insert(keys, key)
				end
			end
			if knownKeysByStore and type(knownKeysByStore[storeName]) == "table" then
				for _, key in knownKeysByStore[storeName] do
					if type(key) == "string" and key ~= "" and not keySet[key] then
						keySet[key] = true
						table.insert(keys, key)
					end
				end
			end
			table.sort(keys)
			for _, key in keys do
				local current, info = freshValue(ds, key)
				local currentVersion = if current == nil
					then "missing"
					elseif info and type(info.Version) == "string" and info.Version ~= "" then info.Version
					else nil
				if not currentVersion then
					table.insert(plan.blocked, { storeName = storeName, key = key, reason = "missing-current" })
					continue
				end
				local versions = ds:ListVersionsAsync(key, Enum.SortDirection.Descending, nil, cutoffMillis, 50)
				local source = versions:GetCurrentPage()[1]
				if not source or source.IsDeleted then
					table.insert(plan.blocked, {
						storeName = storeName,
						key = key,
						reason = if source and source.IsDeleted then "deleted-at-cutoff" else "missing-source",
						expectedVersion = currentVersion,
					})
					continue
				end
				local past, why = Recovery.inspectShared(storeName, key, source.Version)
				if not past then
					table.insert(plan.blocked, {
						storeName = storeName,
						key = key,
						reason = why or "invalid-source",
						expectedVersion = currentVersion,
					})
					continue
				end
				if storeName == "Guilds_v1" and not past.dissolved then
					local nk = guildNameKey(past.name)
					if seenGuildNames[nk] ~= nil then
						table.insert(plan.blocked, {
							storeName = storeName :: string,
							key = key,
							reason = "duplicate-guild-name",
							expectedVersion = currentVersion,
						})
						continue
					end
					seenGuildNames[nk] = past.id
				end
				table.insert(plan.requests, {
					storeName = storeName,
					key = key,
					sourceVersion = source.Version,
					expectedVersion = currentVersion,
				})
			end
		end
	end)
	return if ok then plan else nil, if ok then nil else "read-failed"
end

-- 共有ストアの一括復旧：各キーのVersionを再確認し、失敗した位置で即停止してそこまでの成功/失敗を返す（7.2 手順3）。
function Recovery.restoreSharedBatch(requests: { SharedRequest }): (boolean, { { storeName: string, key: string, ok: boolean, reason: string? } })
	local seen: { [string]: boolean } = {}
	for _, req in requests do
		local id = tostring(req.storeName) .. "\0" .. tostring(req.key)
		if
			SHARED_STORE_PREFIXES[req.storeName] == nil
			or req.key == ""
			or seen[id]
			or req.expectedVersion == ""
			or (req.sourceVersion ~= nil and req.sourceVersion == "")
		then
			return false, {}
		end
		seen[id] = true
	end
	local results = {}
	for _, req in requests do
		local ok, reason = Recovery.restoreShared(req.storeName, req.key, req.sourceVersion, req.expectedVersion)
		table.insert(results, { storeName = req.storeName, key = req.key, ok = ok, reason = reason })
		if not ok then
			return false, results
		end
	end
	return true, results
end

-- 共有ストア（Guilds_v1・GuildNames_v1・GuildResultQueue_v1）を基準に、
-- 派生索引（GuildRanking_v1・GuildRankingWeek_*・GuildRecruiting_v1・GuildResultQueueIndex_v1）と
-- 孤立した名前予約を再構築する（#361⑤）。
function Recovery.rebuildGuildIndexes(now: number?): (boolean, string?)
	local timestamp = math.floor(now or os.time())
	if timestamp ~= timestamp or timestamp <= 0 or timestamp >= math.huge then
		return false, "invalid-time"
	end
	local stage = "read-failed"
	local ok = pcall(function()
		local guildStore = DataStores:GetDataStore("Guilds_v1")
		local nameStore = DataStores:GetDataStore("GuildNames_v1")
		local queueStore = DataStores:GetDataStore("GuildResultQueue_v1")
		local activeGuilds: { [string]: any } = {}
		local validNames: { [string]: { id: string, token: string? } } = {}
		local weeks: { [number]: boolean } = { [Progression.weekNumber(timestamp)] = true }
		local function rejectSource()
			stage = "invalid-source"
			error("invalid recovery source")
		end

		for _, key in listAllKeys(guildStore, "g_") do
			local guild = freshValue(guildStore, key)
			if guild ~= nil then
				if type(guild) ~= "table" or type(guild.id) ~= "string" or guild.id == "" or key ~= "g_" .. guild.id then
					rejectSource()
				end
				if guild.dissolved ~= nil and type(guild.dissolved) ~= "boolean" then
					rejectSource()
				end
				if guild.weekly ~= nil then
					if type(guild.weekly) ~= "table" or not validCounter(guild.weekly.week) or not validCounter(guild.weekly.points) then
						rejectSource()
					end
					weeks[guild.weekly.week] = true
				end
				if not guild.dissolved then
					if
						type(guild.stats) ~= "table"
						or not validCounter(guild.stats.points)
						or type(guild.name) ~= "string"
						or guildNameKey(guild.name) == ""
						or (guild.nameToken ~= nil and type(guild.nameToken) ~= "string")
						or (guild.recruitPublished ~= nil and type(guild.recruitPublished) ~= "boolean")
					then
						rejectSource()
					end
					local normalized = guildNameKey(guild.name)
					if validNames[normalized] ~= nil then
						rejectSource()
					end
					activeGuilds[guild.id] = guild
					validNames[normalized] = { id = guild.id, token = guild.nameToken }
				end
			end
		end

		local queueItems: { [string]: number } = {}
		for _, key in listAllKeys(queueStore, nil) do
			local item = freshValue(queueStore, key)
			if item ~= nil then
				if
					type(item) ~= "table"
					or not validCounter(item.at)
					or type(item.id) ~= "string"
					or item.id == ""
					or type(item.matchId) ~= "string"
					or item.matchId == ""
					or key ~= item.matchId .. "|" .. item.id
					or type(item.result) ~= "table"
					or type(item.result.won) ~= "boolean"
					or not validCounter(item.result.points)
					or not validCounter(item.result.xp)
					or not validCounter(item.result.captures)
				then
					rejectSource()
				end
				queueItems[key] = item.at
			end
		end

		-- 名前予約の後半で読取りに失敗しても、先に見た予約を消してしまわない。
		local nameKeys: { [string]: boolean } = {}
		for _, key in listAllKeys(nameStore, nil) do
			nameKeys[key] = true
		end
		for key in validNames do
			nameKeys[key] = true
		end
		local existingNames: { [string]: any } = {}
		for key in nameKeys do
			existingNames[key] = freshValue(nameStore, key)
		end

		-- OrderedDataStoreの一覧取得（GetSortedAsync）も書込み前にすべて完了させ、読取り失敗で途中書込みを残さない。
		local rankingStore = DataStores:GetOrderedDataStore("GuildRanking_v1")
		local existingRankingValues = listOrderedValues(rankingStore)
		local recruitingStore = DataStores:GetOrderedDataStore("GuildRecruiting_v1")
		local existingRecruitingValues = listOrderedValues(recruitingStore)
		local weekStores: { [number]: OrderedDataStore } = {}
		local existingWeekValues: { [number]: { [string]: number } } = {}
		for week in weeks do
			local ws = DataStores:GetOrderedDataStore("GuildRankingWeek_" .. week)
			weekStores[week] = ws
			existingWeekValues[week] = listOrderedValues(ws)
		end
		local queueIndex = DataStores:GetOrderedDataStore("GuildResultQueueIndex_v1")
		local existingQueueValues = listOrderedValues(queueIndex)

		local targetRanking: { [string]: number } = {}
		local targetRecruiting: { [string]: number } = {}
		local targetWeeks: { [number]: { [string]: number } } = {}
		for week in weeks do
			targetWeeks[week] = {}
		end
		for _, guild in activeGuilds do
			local points = if type(guild.stats) == "table" and type(guild.stats.points) == "number" then math.floor(guild.stats.points) else 0
			targetRanking[guild.id] = points
			if type(guild.weekly) == "table" and type(guild.weekly.week) == "number" and type(guild.weekly.points) == "number" then
				local w = math.floor(guild.weekly.week)
				targetWeeks[w] = targetWeeks[w] or {}
				targetWeeks[w][guild.id] = math.floor(guild.weekly.points)
			end
			if guild.recruitPublished == true then
				local existingStamp = existingRecruitingValues[guild.id]
				targetRecruiting[guild.id] = if validCounter(existingStamp) and existingStamp > 0 then existingStamp else timestamp
			end
		end

		stage = "write-failed"

		for key in nameKeys do
			local current = existingNames[key]
			local expected = validNames[key]
			local owner = if type(current) == "table" then (if current.released then nil else current.id) elseif type(current) == "string" then current else nil
			local token = if type(current) == "table" then current.token else nil
			if not expected and current ~= nil then
				nameStore:RemoveAsync(key)
			elseif expected and (owner ~= expected.id or (expected.token ~= nil and token ~= expected.token)) then
				nameStore:SetAsync(key, { id = expected.id, at = timestamp, token = expected.token })
			end
		end

		syncOrderedStore(rankingStore, existingRankingValues, targetRanking)
		syncOrderedStore(recruitingStore, existingRecruitingValues, targetRecruiting)
		for week, ws in weekStores do
			syncOrderedStore(ws, existingWeekValues[week] or {}, targetWeeks[week] or {})
		end
		syncOrderedStore(queueIndex, existingQueueValues, queueItems)
	end)
	return ok, if ok then nil else stage
end

export type ConsistencyIssue = { kind: string, key: string, detail: string }

-- 読取専用（書込み0件）：PlayerData_v1・Guilds_v1・GuildNames_v1・GuildResultQueue_v1 の相互整合性（所属・申請・役職・人数・マスター・同盟・勧誘・名前予約・待ち結果・削除中ロック）を検査する（7.2 手順2・手順5、#361⑤）。
function Recovery.verifyWorldConsistency(): (boolean, { ConsistencyIssue }?, string?)
	local issues: { ConsistencyIssue } = {}
	local ok = pcall(function()
		local playerStore = DataStores:GetDataStore("PlayerData_v1")
		local guildStore = DataStores:GetDataStore("Guilds_v1")
		local nameStore = DataStores:GetDataStore("GuildNames_v1")
		local queueStore = DataStores:GetDataStore("GuildResultQueue_v1")

		local guildsById: { [string]: any } = {}
		local expectedNames: { [string]: string } = {}
		for _, key in listAllKeys(guildStore, "g_") do
			local g = freshValue(guildStore, key)
			if g ~= nil then
				if type(g) ~= "table" or type(g.id) ~= "string" or key ~= "g_" .. g.id then
					table.insert(issues, { kind = "invalid-guild", key = key, detail = "corrupt guild record" })
				else
					guildsById[g.id] = g
					if g.dissolved then
						if g.members and next(g.members) ~= nil then
							table.insert(issues, { kind = "dissolved-has-members", key = g.id, detail = "dissolved guild retains members" })
						end
						if g.allianceId ~= nil or (g.allies and #g.allies > 0) then
							table.insert(issues, { kind = "dissolved-has-alliance", key = g.id, detail = "dissolved guild retains alliance" })
						end
						if g.pending and next(g.pending) ~= nil then
							table.insert(issues, { kind = "dissolved-has-pending", key = g.id, detail = "dissolved guild retains pending applicants" })
						end
						if g.allianceInvites and next(g.allianceInvites) ~= nil then
							table.insert(issues, { kind = "dissolved-has-alliance-invites", key = g.id, detail = "dissolved guild retains alliance invites" })
						end
					else
						local actualMembers = 0
						for _ in g.members or {} do
							actualMembers += 1
						end
						if g.memberCount ~= actualMembers then
							table.insert(
								issues,
								{ kind = "member-count-mismatch", key = g.id, detail = `expected {actualMembers}, got {tostring(g.memberCount)}` }
							)
						end
						if type(g.ownerId) ~= "number" or not g.members or g.members[tostring(g.ownerId)] == nil then
							table.insert(issues, { kind = "owner-not-member", key = g.id, detail = tostring(g.ownerId) })
						end
						if type(g.roles) == "table" then
							for uid in g.roles do
								if not g.members or g.members[uid] == nil then
									table.insert(issues, { kind = "non-member-role", key = g.id, detail = tostring(uid) })
								end
							end
						end
						if type(g.perms) == "table" then
							for uid in g.perms do
								if not g.members or g.members[uid] == nil then
									table.insert(issues, { kind = "non-member-perm", key = g.id, detail = tostring(uid) })
								end
							end
						end
						local nk = if type(g.name) == "string" then guildNameKey(g.name) else ""
						if nk == "" then
							table.insert(issues, { kind = "invalid-guild-name", key = g.id, detail = "empty name" })
						elseif expectedNames[nk] ~= nil then
							table.insert(issues, { kind = "duplicate-guild-name", key = nk, detail = `{expectedNames[nk]} vs {g.id}` })
						else
							expectedNames[nk] = g.id
						end
					end
				end
			end
		end

		for gid, g in guildsById do
			if not g.dissolved then
				local allies: { string } = if type(g.allies) == "table" then g.allies else {}
				if g.allianceId ~= nil and #allies == 0 then
					table.insert(issues, { kind = "orphan-alliance-id", key = gid, detail = tostring(g.allianceId) })
				elseif g.allianceId == nil and #allies > 0 then
					table.insert(issues, { kind = "missing-alliance-id", key = gid, detail = "has allies without allianceId" })
				end
				for _, peerId in allies do
					local peer = guildsById[peerId]
					if not peer or peer.dissolved or peer.allianceId ~= g.allianceId or type(peer.allies) ~= "table" or not table.find(peer.allies, gid) then
						table.insert(issues, { kind = "one-sided-alliance", key = gid, detail = tostring(peerId) })
					end
				end
				if type(g.allianceInvites) == "table" then
					for fromId in g.allianceInvites do
						local sender = guildsById[fromId]
						if not sender or sender.dissolved or table.find(allies, fromId) ~= nil then
							table.insert(issues, { kind = "dangling-alliance-invite", key = gid, detail = tostring(fromId) })
						end
					end
				end
			end
		end

		local seenNames: { [string]: boolean } = {}
		for _, key in listAllKeys(nameStore, nil) do
			seenNames[key] = true
			local cur = freshValue(nameStore, key)
			local owner = if type(cur) == "table" then (if cur.released then nil else cur.id) elseif type(cur) == "string" then cur else nil
			local expected = expectedNames[key]
			if owner ~= expected then
				table.insert(issues, { kind = "name-reservation-mismatch", key = key, detail = `expected {tostring(expected)}, got {tostring(owner)}` })
			end
		end
		for nk, gid in expectedNames do
			if not seenNames[nk] then
				table.insert(issues, { kind = "missing-name-reservation", key = nk, detail = gid })
			end
		end

		for _, key in listAllKeys(queueStore, nil) do
			local item = freshValue(queueStore, key)
			if item ~= nil then
				local validItem = validateSharedRecord("GuildResultQueue_v1", key, item)
				if not validItem then
					table.insert(issues, { kind = "invalid-result-queue", key = key, detail = "corrupt queue record" })
				else
					local targetGuild = guildsById[item.id]
					if not targetGuild or targetGuild.dissolved then
						table.insert(issues, { kind = "orphan-result-queue", key = key, detail = tostring(item.id) })
					end
				end
			end
		end

		local profilesById: { [string]: any } = {}
		for _, key in listAllKeys(playerStore, "u_") do
			local uid = string.match(key, "^u_(%d+)$")
			if uid then
				local p = freshValue(playerStore, key)
				if p ~= nil then
					profilesById[uid] = p
					if type(p) ~= "table" then
						table.insert(issues, { kind = "invalid-profile", key = key, detail = "not a table" })
					elseif p.erasing ~= nil then
						table.insert(issues, { kind = "erasing-in-progress", key = key, detail = tostring(p.erasing) })
					else
						local gids: { string } = if type(p.guildIds) == "table" then table.clone(p.guildIds) else {}
						if type(p.guildId) == "string" and p.guildId ~= "" and not table.find(gids, p.guildId) then
							table.insert(issues, { kind = "active-guild-not-in-list", key = key, detail = p.guildId })
							table.insert(gids, p.guildId)
						end
						for _, gid in gids do
							local g = guildsById[gid]
							if not g or g.dissolved or not g.members or g.members[uid] == nil then
								table.insert(issues, { kind = "one-sided-player-guild", key = key, detail = tostring(gid) })
							end
						end
						local pendingIds: { string } = if type(p.pendingGuilds) == "table" then table.clone(p.pendingGuilds) else {}
						if type(p.pendingGuild) == "string" and p.pendingGuild ~= "" and not table.find(pendingIds, p.pendingGuild) then
							table.insert(issues, { kind = "active-pending-not-in-list", key = key, detail = p.pendingGuild })
							table.insert(pendingIds, p.pendingGuild)
						end
						for _, gid in pendingIds do
							local g = guildsById[gid]
							if not g or g.dissolved or type(g.pending) ~= "table" or g.pending[uid] == nil then
								table.insert(issues, { kind = "one-sided-player-pending", key = key, detail = tostring(gid) })
							end
						end
					end
				end
			end
		end

		for gid, g in guildsById do
			if not g.dissolved then
				if type(g.members) == "table" then
					for uid in g.members do
						local p = profilesById[uid]
						local inPlayer = p ~= nil
							and type(p) == "table"
							and p.erasing == nil
							and ((type(p.guildIds) == "table" and table.find(p.guildIds, gid) ~= nil) or p.guildId == gid)
						if not inPlayer then
							table.insert(issues, { kind = "one-sided-guild-member", key = gid, detail = uid })
						end
					end
				end
				if type(g.pending) == "table" then
					for uid in g.pending do
						if type(g.members) == "table" and g.members[uid] ~= nil then
							table.insert(issues, { kind = "member-also-pending", key = gid, detail = uid })
						end
						local p = profilesById[uid]
						local inPending = p ~= nil
							and type(p) == "table"
							and p.erasing == nil
							and ((type(p.pendingGuilds) == "table" and table.find(p.pendingGuilds, gid) ~= nil) or p.pendingGuild == gid)
						if not inPending then
							table.insert(issues, { kind = "one-sided-guild-pending", key = gid, detail = uid })
						end
					end
				end
			end
		end
	end)
	if not ok then
		return false, nil, "read-failed"
	end
	return #issues == 0, issues, nil
end

return Recovery
