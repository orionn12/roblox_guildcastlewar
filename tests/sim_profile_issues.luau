--!strict
local Runtime = require("./sim/Runtime")
local serde = require("@lune/serde")
local rt = Runtime.new({ live = true, jobId = "profile-issues" })
rt:mountProject("lobby.project.json")
local common, shared = rt.game.ServerScriptService.Common, rt.game.ReplicatedStorage.Shared
local profile = rt.requireInstance(common.PlayerStore)
local operations = rt.requireInstance(common.OperationsStore)
rt.requireInstance(shared.Net).setup()
rt.requireInstance(common.OperationsService).start()
local broken = rt:addPlayer("DamagedProfile")
local uid, key = broken.UserId, "u_" .. broken.UserId
local raw = { version = 9, gold = { free = "invalid-value", paid = 5 }, privateField = "do-not-copy-profile" }
rt.stores.data.PlayerData_v1[key] = raw
local original = serde.encode("json", raw)
assert(profile.load(broken) == nil and broken.Parent == nil, "broken profile cannot enter")
rt:run(0.2)
assert(serde.encode("json", rt.stores.data.PlayerData_v1[key]) == original, "original profile is never changed or locked")
local snapshot = operations.snapshot()
assert(snapshot.ok and #snapshot.profileIssues == 1, "operator can see a load issue even though the player was kicked")
local issue = snapshot.profileIssues[1]
assert(issue.userId == uid and issue.kind == "invalidProfile", "only the affected id and predefined issue are recorded")
assert(not serde.encode("json", snapshot):find("do-not-copy-profile", 1, true), "do not copy profile contents into operations")
local writes = rt.stores.writes
assert(operations.profileIssue(uid) and rt.stores.writes == writes, "same-server repeated detection does not write again")
local other = rt:require({ modules = {}, values = rt.server.values }, common.OperationsStore)
assert(other.profileIssue(uid) and rt.stores.writes == writes, "other module state also deduplicates the persisted daily issue")
local ordinary = rt:addPlayer("Ordinary")
local denied = rt:invokeServer("Operations", ordinary, "snapshot")
assert(not denied.ok, "ordinary players cannot read affected user ids")
assert(not rt:invokeServer("Operations", ordinary, "profileIssue", uid).ok, "there is no remote for forged system reports")
local owner = rt:addPlayer("Owner", function(p)
	p.UserId = 9704392268
end)
local ctx = rt:createClient(owner)
local ui = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Ui)
local panel = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.OperationsPanel)
local screen = ui.screen("ProfileIssueReview")
panel.inbox(screen)
local row = screen:FindFirstChild("ProfileIssue_" .. uid, true)
assert(row and row.Text:find(tostring(uid), 1, true), "admin inbox displays affected id prominently")
assert(row.Text:find("元データ", 1, true), "admin inbox explains that original data is protected")
assert(row.Text:find("7.2", 1, true) and row.Text:find("DataRecovery", 1, true), "admin inbox shows section 7.2 recovery guidance")
-- A failed alert write must not make a bad profile writable or throw from load.
local getStore = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	if name == "Operations_v1" then
		error("operations unavailable")
	end
	return getStore(service, name)
end
local another = rt:addPlayer("AlertStorageUnavailable")
local anotherKey = "u_" .. another.UserId
rt.stores.data.PlayerData_v1[anotherKey] = raw
assert(profile.load(another) == nil, "alert failure never bypasses invalid profile rejection")
rt:run(0.2)
assert(serde.encode("json", rt.stores.data.PlayerData_v1[anotherKey]) == original, "alert failure preserves the source")
rt.services.DataStoreService.GetDataStore = getStore
assert(not operations.profileIssue(another.UserId), "failed alert attempts are rate limited")
rt:run(61, 1)
assert(operations.profileIssue(another.UserId), "failed alert can retry after backoff")
-- 日次保存だけ成功し、永続一覧の保存に失敗したときも再試行で補完する。
local partialUid = 123456789
rt.services.DataStoreService.GetDataStore = function(service, name)
	local store = getStore(service, name)
	if name ~= "Operations_v1" then
		return store
	end
	return {
		GetAsync = function(_, ...)
			return store:GetAsync(...)
		end,
		UpdateAsync = function(_, storeKey, transform)
			if storeKey == "profile_issues" then
				error("persistent issue list unavailable")
			end
			return store:UpdateAsync(storeKey, transform)
		end,
	}
end
assert(not operations.profileIssue(partialUid), "partial storage failure must not count as saved")
rt.services.DataStoreService.GetDataStore = getStore
rt:run(61, 1)
assert(operations.profileIssue(partialUid), "retry repairs the missing persistent entry after the daily write succeeded")
assert(rt.stores.data.Operations_v1.profile_issues[tostring(partialUid)], "retry actually persists the entry")
rt.stores.data.Operations_v1.profile_issues[tostring(partialUid)] = nil
local restarted = rt:require({ modules = {}, values = rt.server.values }, common.OperationsStore)
assert(restarted.profileIssue(partialUid), "another server can repair a daily-only issue")
assert(rt.stores.data.Operations_v1.profile_issues[tostring(partialUid)], "another server restores persistent retention")
rt.services.DataStoreService.GetDataStore = function(service, name)
	local store = getStore(service, name)
	if name ~= "Operations_v1" then
		return store
	end
	return {
		GetAsync = function()
			error("daily issue lookup unavailable")
		end,
		UpdateAsync = function(_, ...)
			return store:UpdateAsync(...)
		end,
	}
end
assert(not operations.resolveProfileIssue(partialUid), "failed resolution must report failure")
assert(rt.stores.data.Operations_v1.profile_issues[tostring(partialUid)], "failed resolution preserves the persistent notification")
rt.services.DataStoreService.GetDataStore = getStore
assert(operations.resolveProfileIssue(partialUid), "remove the partial-failure fixture")
-- 別サーバーで対応済みにした後、同日に再発した破損を古い成功キャッシュで隠さない。
rt:run(61, 1)
assert(restarted.profileIssue(partialUid), "a recurrent issue can be reported after another server resolved it")
assert(rt.stores.data.Operations_v1.profile_issues[tostring(partialUid)], "cross-server resolution does not suppress recurrence for the rest of the day")
assert(restarted.resolveProfileIssue(partialUid), "remove the recurrent-issue fixture")
for _ = 1, 3 do
	assert(operations.submit(uid, "bug", "normal report"), "system alerts do not consume the normal user's feedback quota")
end
assert(operations.eraseUser(uid), "privacy erasure also removes support issue records")
for _, remaining in operations.snapshot().profileIssues do
	assert(remaining.userId ~= uid, "affected id is removed from every daily issue list")
end
-- 未解決の通知は8日以上経過しても対応済みにするまで消えない
rt:run(8 * 86400, 86400)
local afterEightDays = operations.snapshot()
assert(
	afterEightDays.ok and #afterEightDays.profileIssues == 1 and afterEightDays.profileIssues[1].userId == another.UserId,
	"unresolved profile issue persists beyond 7 days"
)
assert(not rt:invokeServer("Operations", ordinary, "resolveProfileIssue", another.UserId).ok, "ordinary players cannot resolve profile issues")
panel.inbox(screen)
local resolveBtn = screen:FindFirstChild("ResolveProfileIssue_" .. another.UserId, true)
assert(resolveBtn, "admin inbox provides a button to mark profile issue resolved")
rt:click(resolveBtn)
assert(
	#operations.snapshot().profileIssues == 0 and not screen:FindFirstChild("ProfileIssue_" .. another.UserId, true),
	"resolved profile issue is cleared from inbox"
)
local config = rt.requireInstance(shared.Config)
-- 12/4ユーザー：管理者3名はすべての管理者機能を共有する。テスト用アカウントの操作は管理者の一覧で決める
assert(profile.load(ordinary) and not profile.testAccount(ordinary, "grant"), "ordinary players cannot use test-account tools")
table.insert(config.AdminUserIds, ordinary.UserId)
assert(profile.testAccount(ordinary, "grant"), "the administrator list is the single source for test-account tools")
table.remove(config.AdminUserIds, #config.AdminUserIds)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS invalid-profile alert, source protection, privacy, administrator UI, dedup/backoff and configured test owner")
