--!strict
-- サーバー専用の保守処理。Remoteやチャットコマンドへ公開せず、承認済みの復旧時だけ呼び出す。
local DataStores = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Progression = require(ReplicatedStorage.Shared.Progression)
local PlayerStore = require(script.Parent.PlayerStore)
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
			local supported = PlayerStore.prepareRecovery(current)
			if not supported then
				reason = "unsupported-format"
				return nil
			end
			if not sameReceipts(candidate.receipts, current.receipts or {}) then
				reason = "receipts-changed"
				return nil
			end
			-- 所属は共有ギルドと別保存なので巻き戻さず、現在の関係を保持する。
			local restored = table.clone(candidate) :: any
			for _, field in { "guildId", "guildIds", "pendingGuild", "pendingGuilds" } do
				restored[field] = current[field]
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
-- スナップショットの代替ではない。版の保持期限を過ぎたキー/購入差分は自動修復しない。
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

local function clearOrderedStore(store: OrderedDataStore)
	local keys: { string } = {}
	local pages = store:GetSortedAsync(true, 100)
	while true do
		for _, row in pages:GetCurrentPage() do
			table.insert(keys, row.key)
		end
		if pages.IsFinished then
			break
		end
		pages:AdvanceToNextPageAsync()
	end
	for _, key in keys do
		store:RemoveAsync(key)
	end
end

local function guildNameKey(name: string): string
	local trimmed = string.match(name, "^%s*(.-)%s*$") or ""
	return string.lower(trimmed)
end

-- 共有ストア（Guilds_v1・GuildNames_v1・GuildResultQueue_v1）を基準に、
-- 派生索引（GuildRanking_v1・GuildRankingWeek_*・GuildRecruiting_v1・GuildResultQueueIndex_v1）と
-- 孤立した名前予約を再構築する（#361⑤）。
function Recovery.rebuildGuildIndexes(now: number?): (boolean, string?)
	local timestamp = math.floor(now or os.time())
	if timestamp <= 0 or timestamp >= math.huge then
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

		for _, key in listAllKeys(guildStore, "g_") do
			local guild = guildStore:GetAsync(key)
			if type(guild) == "table" and type(guild.id) == "string" and guild.id ~= "" then
				if guild.weekly and type(guild.weekly.week) == "number" then
					weeks[math.floor(guild.weekly.week)] = true
				end
				if not guild.dissolved then
					activeGuilds[guild.id] = guild
					if type(guild.name) == "string" and guild.name ~= "" then
						validNames[guildNameKey(guild.name)] = { id = guild.id, token = guild.nameToken }
					end
				end
			end
		end

		local queueItems: { [string]: number } = {}
		for _, key in listAllKeys(queueStore, nil) do
			local item = queueStore:GetAsync(key)
			if type(item) == "table" and type(item.at) == "number" then
				queueItems[key] = math.floor(item.at)
			end
		end

		local nameKeys = listAllKeys(nameStore, nil)
		stage = "write-failed"

		for _, key in nameKeys do
			local current = nameStore:GetAsync(key)
			local expected = validNames[key]
			local owner = if type(current) == "table" then (if current.released then nil else current.id) elseif type(current) == "string" then current else nil
			local token = if type(current) == "table" then current.token else nil
			if not expected or owner ~= expected.id or (expected.token ~= nil and token ~= nil and token ~= expected.token) then
				nameStore:RemoveAsync(key)
			end
		end
		for key, expected in validNames do
			local current = nameStore:GetAsync(key)
			local owner = if type(current) == "table" then (if current.released then nil else current.id) elseif type(current) == "string" then current else nil
			if owner ~= expected.id then
				nameStore:SetAsync(key, { id = expected.id, at = timestamp, token = expected.token })
			end
		end

		local rankingStore = DataStores:GetOrderedDataStore("GuildRanking_v1")
		clearOrderedStore(rankingStore)
		local recruitingStore = DataStores:GetOrderedDataStore("GuildRecruiting_v1")
		clearOrderedStore(recruitingStore)
		for week in weeks do
			clearOrderedStore(DataStores:GetOrderedDataStore("GuildRankingWeek_" .. week))
		end

		for _, guild in activeGuilds do
			local points = if type(guild.stats) == "table" and type(guild.stats.points) == "number" then math.floor(guild.stats.points) else 0
			rankingStore:SetAsync(guild.id, points)
			if type(guild.weekly) == "table" and type(guild.weekly.week) == "number" and type(guild.weekly.points) == "number" then
				DataStores:GetOrderedDataStore("GuildRankingWeek_" .. math.floor(guild.weekly.week)):SetAsync(guild.id, math.floor(guild.weekly.points))
			end
			if guild.recruitPublished == true then
				recruitingStore:SetAsync(guild.id, timestamp)
			end
		end

		local queueIndex = DataStores:GetOrderedDataStore("GuildResultQueueIndex_v1")
		clearOrderedStore(queueIndex)
		for key, at in queueItems do
			queueIndex:SetAsync(key, at)
		end
	end)
	return ok, if ok then nil else stage
end

return Recovery
