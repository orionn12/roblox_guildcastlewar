--!strict
-- Only filtered text is stored. UpdateAsync keeps daily limits consistent across servers.
local DataStores = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local Http = game:GetService("HttpService")
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local Store = {}
local memory: { [string]: any } = {}
local temporary = false
local issueAttempts: { [number]: { day: string, at: number, saved: boolean } } = {}
function Store.isTemporary(): boolean
	return temporary
end
local function update(key: string, transform: (any) -> any): (boolean, any)
	if temporary then
		local value = transform(memory[key])
		if value ~= nil then
			memory[key] = value
		end
		return true, memory[key]
	end
	local ok, result = pcall(function()
		return DataStores:GetDataStore("Operations_v1"):UpdateAsync(key, transform)
	end)
	if not ok and RunService:IsStudio() then
		temporary = true
		return update(key, transform)
	end
	return ok, result
end
local function read(key: string): (boolean, any)
	if temporary then
		return true, memory[key]
	end
	local ok, result = pcall(function()
		return DataStores:GetDataStore("Operations_v1"):GetAsync(key)
	end)
	if not ok and RunService:IsStudio() then
		temporary = true
		return true, memory[key]
	end
	return ok, result
end
function Store.filter(userId: number, text: any, maximum: number): string?
	if typeof(text) ~= "string" or not utf8.len(text) or #text > maximum * 4 or (utf8.len(text) :: number) > maximum then
		return nil
	end
	text = string.gsub(text, "^%s*(.-)%s*$", "%1")
	if text == "" then
		return nil
	end
	local ok, filtered = pcall(function()
		return TextService:FilterStringAsync(text, userId):GetNonChatStringForBroadcastAsync()
	end)
	return if ok and typeof(filtered) == "string" and filtered ~= "" then filtered else nil
end
function Store.submit(userId: number, kind: any, text: any): (boolean, string)
	-- 問い合わせの区分は11/8になくした（個別の返信はしない。8.6）。古いクライアントから来ても受け付けない
	if not table.find({ "bug", "request", "other" }, kind) then
		return false, "ops.invalid"
	end
	local filtered = Store.filter(userId, text, 600)
	if not filtered then
		return false, "ops.filterFailed"
	end
	local day = os.date("!%Y%m%d", os.time())
	local id = Http:GenerateGUID(false)
	local accepted = false
	local ok = update("feedback:" .. day, function(old)
		local value = if typeof(old) == "table" then old else { entries = {}, counts = {} }
		accepted = false
		local count = value.counts[tostring(userId)] or 0
		if count >= 3 or #value.entries >= 500 then
			return nil
		end
		for _, item in value.entries do
			if item.id == id then
				accepted = true
				return nil
			end
		end
		value.counts[tostring(userId)] = count + 1
		table.insert(value.entries, { id = id, userId = userId, kind = kind, text = filtered, at = os.time() })
		accepted = true
		return value
	end)
	return ok and accepted, if not ok then "ops.saveFailed" elseif not accepted then "ops.dailyLimit" else "ops.sent"
end
function Store.review(userId: number, id: string, status: any, comment: any): (boolean, string)
	if not table.find({ "adopt", "reject", "pending" }, status) then
		return false, "ops.invalid"
	end
	local filtered = if comment == "" then "" else Store.filter(userId, comment, 240)
	if filtered == nil then
		return false, "ops.filterFailed"
	end
	local ok = update("reviews", function(old)
		local value = if typeof(old) == "table" then old else {}
		value[id] = { status = status, comment = filtered, at = os.time(), userId = userId }
		return value
	end)
	return ok, if ok then "ops.saved" else "ops.saveFailed"
end
-- サーバーからだけ記録する。プロフィールの値や自由入力、表示名は保存しない。
-- 未解決の通知は日次記録に加えて一覧キー（profile_issues）にも保持し、8日以上経過しても対応済みになるまで消えないようにする。
function Store.profileIssue(userId: number): boolean
	if userId <= 0 or userId >= math.huge or userId ~= math.floor(userId) then
		return false
	end
	local day, now = os.date("!%Y%m%d", os.time()), os.time()
	local attempted = issueAttempts[userId]
	-- 対応済み操作は他サーバーでも起きる。成功した通知も再検出時に定期的に確かめ、同日の再発を隠さない。
	if attempted and attempted.day == day and now - attempted.at < Config.Operations.ProfileIssueRetrySeconds then
		return attempted.saved
	end
	local attempt = { day = day, at = now, saved = false }
	issueAttempts[userId] = attempt
	local accepted = false
	local issueAt = now
	local ok = update("feedback:" .. day, function(old)
		accepted = false
		issueAt = now
		local value = if type(old) == "table" then old else { entries = {}, counts = {} }
		value.issues = value.issues or {}
		for _, issue in value.issues do
			if issue.userId == userId then
				accepted = true
				issueAt = issue.at
				return nil -- 同じ人は1日1件。再接続を繰り返しても書込みを増やさない。
			end
		end
		if #value.issues >= Config.Operations.ProfileIssueDailyLimit then
			return nil
		end
		table.insert(value.issues, { userId = userId, at = now, kind = "invalidProfile" })
		accepted = true
		return value
	end)
	local persistentOk = false
	if ok and accepted then
		local readOk, active = read("profile_issues")
		persistentOk = readOk
		-- 日次の重複は永続保存の成功を意味しない。途中失敗・別サーバーからの再試行でも補完する。
		if readOk and (type(active) ~= "table" or active[tostring(userId)] == nil) then
			persistentOk = update("profile_issues", function(old)
				local value = if type(old) == "table" then old else {}
				if value[tostring(userId)] ~= nil then
					return nil
				end
				value[tostring(userId)] = { userId = userId, at = issueAt, kind = "invalidProfile" }
				return value
			end)
		end
	end
	attempt.saved = ok and accepted and persistentOk
	return attempt.saved
end
function Store.resolveProfileIssue(userId: number): boolean
	if type(userId) ~= "number" or userId <= 0 or userId >= math.huge or userId ~= math.floor(userId) then
		return false
	end
	for i = 0, 6 do
		local dayKey = "feedback:" .. os.date("!%Y%m%d", os.time() - i * 86400)
		local readOk, value = read(dayKey)
		if not readOk then
			return false
		end
		local hasIssue = false
		if type(value) == "table" and type(value.issues) == "table" then
			for _, issue in value.issues do
				if issue.userId == userId then
					hasIssue = true
					break
				end
			end
		end
		if hasIssue then
			local dayOk = update(dayKey, function(old)
				if type(old) ~= "table" or type(old.issues) ~= "table" then
					return nil
				end
				for idx = #old.issues, 1, -1 do
					if old.issues[idx].userId == userId then
						table.remove(old.issues, idx)
					end
				end
				return old
			end)
			if not dayOk then
				return false
			end
		end
	end
	-- 日次記録の整理に失敗した間は、古い通知も永続一覧に残して再対応できるようにする。
	local ok = update("profile_issues", function(old)
		if type(old) ~= "table" or old[tostring(userId)] == nil then
			return nil
		end
		old[tostring(userId)] = nil
		return old
	end)
	if not ok then
		return false
	end
	issueAttempts[userId] = nil
	return true
end
-- 保存されている意見の日（feedback:UTC日付）を、すべて列挙する
local function feedbackKeys(): (boolean, { string })
	local keys: { string } = {}
	if temporary then
		for key in memory do
			if key:sub(1, 9) == "feedback:" then
				table.insert(keys, key)
			end
		end
		return true, keys
	end
	local listed = pcall(function()
		local pages = DataStores:GetDataStore("Operations_v1"):ListKeysAsync("feedback:", 50)
		while true do
			for _, row in pages:GetCurrentPage() do
				table.insert(keys, row.KeyName)
			end
			if pages.IsFinished then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	return listed, keys
end

-- 指定した日のキーを読み、受信箱の形にまとめる（新しい順）
local function collect(keys: { string }): any
	local ok, reviews = read("reviews")
	if not ok then
		return { ok = false, message = "ops.saveFailed" }
	end
	local issuesOk, activeIssues = read("profile_issues")
	if not issuesOk then
		return { ok = false, message = "ops.saveFailed" }
	end
	local feedback = {}
	local issuesByUser: { [number]: any } = {}
	if type(activeIssues) == "table" then
		for _, issue in activeIssues do
			if type(issue) == "table" and type(issue.userId) == "number" then
				issuesByUser[issue.userId] = issue
			end
		end
	end
	for _, key in keys do
		local success, value = read(key)
		if not success then
			return { ok = false, message = "ops.saveFailed" }
		end
		for _, row in if typeof(value) == "table" then value.entries or {} else {} do
			table.insert(feedback, row)
		end
		for _, row in if typeof(value) == "table" then value.issues or {} else {} do
			local existing = issuesByUser[row.userId]
			if not existing or row.at > existing.at then
				issuesByUser[row.userId] = row
			end
		end
	end
	local issues = {}
	for _, row in issuesByUser do
		table.insert(issues, row)
	end
	table.sort(feedback, function(x, y)
		return x.at > y.at
	end)
	table.sort(issues, function(x, y)
		return x.at > y.at
	end)
	return { ok = true, temporary = temporary, reviews = reviews or {}, feedback = feedback, profileIssues = issues }
end

-- days日分（最大7日）を、今日からoffsetDays日さかのぼった日から読む（管理者の部屋の受信箱）
function Store.snapshot(days: number?, offsetDays: number?): any
	local span = math.clamp(math.floor(days or 7), 1, 7)
	local offset = if type(offsetDays) == "number" and offsetDays == offsetDays then math.clamp(math.floor(offsetDays), 0, 36500) else 0
	local keys = {}
	for i = offset, offset + span - 1 do
		table.insert(keys, "feedback:" .. os.date("!%Y%m%d", os.time() - i * 86400))
	end
	local result = collect(keys)
	if result.ok then
		result.offset, result.days = offset, span
		result.from = os.date("!%Y/%m/%d", os.time() - (offset + span - 1) * 86400)
		result.to = os.date("!%Y/%m/%d", os.time() - offset * 86400)
	end
	return result
end

-- 保存されているすべての日の意見を一度に読む（11/8 ユーザー：エージェントがどんな意見が多いかを確かめるため。8.6）
function Store.snapshotAll(): any
	local listed, keys = feedbackKeys()
	if not listed then
		return { ok = false, message = "ops.saveFailed" }
	end
	table.sort(keys)
	local result = collect(keys)
	if result.ok then
		result.all, result.days = true, #keys
		local function date(key: string): string
			local d = key:sub(10)
			return d:sub(1, 4) .. "/" .. d:sub(5, 6) .. "/" .. d:sub(7, 8)
		end
		result.from = if #keys > 0 then date(keys[1]) else nil
		result.to = if #keys > 0 then date(keys[#keys]) else nil
	end
	return result
end

-- エージェントがサーバーコンソールで全部の意見を読むためのもの。1件1行で出力し、件数を返す。読むだけで書き込まない。
-- 例：require(game.ServerScriptService.Common.OperationsStore).printAll()
function Store.printAll(): number
	local result = Store.snapshotAll()
	if not result.ok then
		warn("[GCW_FEEDBACK] 読み込みに失敗しました")
		return -1
	end
	print(string.format("[GCW_FEEDBACK] %d件（%s〜%s、%d日分。新しい順）", #result.feedback, result.from or "-", result.to or "-", result.days))
	for i, row in result.feedback do
		local text = string.gsub(tostring(row.text), "[\r\n]+", " ")
		print(
			string.format("[GCW_FEEDBACK] %d\t%s UTC\t%s\tUserId %s\t%s", i, os.date("!%Y/%m/%d %H:%M", row.at), tostring(row.kind), tostring(row.userId), text)
		)
	end
	return #result.feedback
end
function Store.reviews(): any
	local ok, value = read("reviews")
	return { ok = ok, temporary = temporary, reviews = if ok then value or {} else {}, message = if ok then nil else "ops.saveFailed" }
end

-- 過去の投稿日も列挙する。画面に表示する直近7日だけで削除済みとは判断しない。
function Store.eraseUser(userId: number): boolean
	local listed, keys = feedbackKeys()
	if not listed then
		return false
	end
	for _, key in keys do
		local ok = update(key, function(old)
			if type(old) ~= "table" then
				return nil
			end
			local changed = false
			if old.counts and old.counts[tostring(userId)] ~= nil then
				old.counts[tostring(userId)] = nil
				changed = true
			end
			for i = #(old.entries or {}), 1, -1 do
				if old.entries[i].userId == userId then
					table.remove(old.entries, i)
					changed = true
				end
			end
			for i = #(old.issues or {}), 1, -1 do
				if old.issues[i].userId == userId then
					table.remove(old.issues, i)
					changed = true
				end
			end
			return if changed then old else nil
		end)
		if not ok then
			return false
		end
	end
	local issuesCleared = update("profile_issues", function(old)
		if type(old) ~= "table" or old[tostring(userId)] == nil then
			return nil
		end
		old[tostring(userId)] = nil
		return old
	end)
	if not issuesCleared then
		return false
	end
	local ok = update("reviews", function(old)
		if type(old) ~= "table" then
			return nil
		end
		local changed = false
		for id, review in old do
			if review.userId == userId then
				old[id] = nil
				changed = true
			end
		end
		return if changed then old else nil
	end)
	if ok then
		issueAttempts[userId] = nil
	end
	return ok
end
return Store
