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

local function freshValue(store: DataStore, key: string): any
	local options = Instance.new("DataStoreGetOptions")
	options.UseCache = false
	return store:GetAsync(key, options)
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

-- 読取専用（書込み0件）：PlayerData_v1・Guilds_v1・GuildNames_v1 の相互整合性（所属・申請・人数・マスター・同盟・名前予約・削除中ロック）を検査する（7.2 手順2・手順5、#361⑤）。
function Recovery.verifyWorldConsistency(): (boolean, { ConsistencyIssue }?, string?)
	local issues: { ConsistencyIssue } = {}
	local ok = pcall(function()
		local playerStore = DataStores:GetDataStore("PlayerData_v1")
		local guildStore = DataStores:GetDataStore("Guilds_v1")
		local nameStore = DataStores:GetDataStore("GuildNames_v1")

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
					end
				end
			end
		end

		for gid, g in guildsById do
			if not g.dissolved and type(g.members) == "table" then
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
		end
	end)
	if not ok then
		return false, nil, "read-failed"
	end
	return #issues == 0, issues, nil
end

return Recovery
