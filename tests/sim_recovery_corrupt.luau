--!strict
-- 11/17 Claude（#395）：今の値が壊れて入室を拒否された人を、過去版から戻せることを確かめる。新形式・削除中・購入差分は拒否のまま。
local Runtime = require("./sim/Runtime")
local serde = require("@lune/serde")
local rt = Runtime.new({ live = true, jobId = "recovery-test" })
rt:mountProject("lobby.project.json")
local common = rt.game.ServerScriptService.Common
local store = rt.requireInstance(common.PlayerStore)
local p = rt:addPlayer("Recovery")
local userId, key = p.UserId, "u_" .. p.UserId
assert(store.load(p))
store.update(p, function(data)
	data.gold.free = 777
	data.points = 55
	data.receipts = { "already-granted" }
	data.guildId, data.guildIds = "old-guild", { "old-guild" }
end)
assert(store.release(p))
local function copy(value)
	return serde.decode("json", serde.encode("json", value))
end
local bucket = rt.stores.data.PlayerData_v1
local past = copy(bucket[key])
bucket[key].gold.free = 1
bucket[key].points = 0
bucket[key].guildId, bucket[key].guildIds = "current-guild", { "current-guild" }
local latest = "current-version"
local failRead, failWrite, concurrent = false, false, false
local getStore = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getStore(service, name)
	if name ~= "PlayerData_v1" then
		return handle
	end
	function handle.GetVersionAsync(_, requestedKey, version)
		assert(requestedKey == key, "過去版の読込先は対象UserIdのキー")
		if failRead then
			error("読込障害")
		end
		return if version == "known-past" then copy(past) else nil
	end
	function handle.ListVersionsAsync(_, requestedKey)
		assert(requestedKey == key, "過去版一覧の対象UserIdのキー")
		return {
			IsFinished = true,
			GetCurrentPage = function()
				return { { Version = "known-past", CreatedTime = 1000 } }
			end,
		}
	end
	local update = handle.UpdateAsync
	function handle.UpdateAsync(self, requestedKey, fn)
		if failWrite then
			error("保存障害")
		end
		if concurrent then
			latest = "new-concurrent-version"
		end
		return update(self, requestedKey, function(current)
			local value, userIds, metadata = fn(current, {
				Version = latest,
				GetUserIds = function()
					return { userId }
				end,
				GetMetadata = function()
					return { keep = "metadata" }
				end,
			})
			if value then
				assert(userIds[1] == userId and metadata.keep == "metadata", "関連IDとメタデータを保持")
			end
			return value
		end)
	end
	return handle
end
local recovery = rt.requireInstance(common.DataRecovery)
rt:removePlayer(p)
local ops = rt.requireInstance(common.OperationsStore)
local function restoreWith(mutate)
	local saved = copy(bucket[key])
	mutate(bucket[key])
	local before = serde.encode("json", bucket[key])
	local ok, why = recovery.restore(userId, "known-past", latest)
	local after = serde.encode("json", bucket[key])
	if not ok then
		assert(after == before, "拒否したときは今の値を変えない")
	end
	return ok, why, saved
end
-- 壊れた値（入室で拒否される値）でも、過去版から戻せる
for i, broken in { "invalid-value", -5, 0 / 0 } do
	bucket[key] = copy(past)
	bucket[key].guildId, bucket[key].guildIds = "current-guild", { "current-guild" }
	bucket[key].gold.free = broken
	local probe = rt:addPlayer("Broken" .. i)
	rt.stores.data.PlayerData_v1["u_" .. probe.UserId] = copy(bucket[key])
	assert(store.load(probe) == nil, "壊れた値の人は入室で拒否される（前提）")
	assert(ops.profileIssue(userId), "運営への通知を記録")
	local ok, why = restoreWith(function() end)
	assert(ok, "壊れた値でも戻せる：" .. tostring(why))
	assert(bucket[key].gold.free == 777 and bucket[key].points == 55, "過去版のお金とポイントに戻る")
	assert(bucket[key].receipts[1] == "already-granted", "購入済みの記録を保つ")
	assert(bucket[key].guildId == "current-guild", "今の所属を保つ")
	assert(store.prepareRecovery(bucket[key]), "戻したあとは正しい値")
	for _, issue in ops.snapshot().profileIssues do
		assert(issue.userId ~= userId, "戻したら運営への通知も解消")
	end
end
-- 壊れていても、購入の記録が違えば戻さない
bucket[key] = copy(past)
bucket[key].gold.free = "invalid-value"
table.insert(bucket[key].receipts, "new-purchase")
local ok, why = restoreWith(function() end)
assert(not ok and why == "receipts-changed", tostring(why))
-- 新しい形式と削除中は、これまでどおり変更しない
bucket[key] = copy(past)
bucket[key].equipmentVersion = 99
ok, why = restoreWith(function() end)
assert(not ok and why == "unsupported-format", tostring(why))
bucket[key] = copy(past)
bucket[key].erasing = "token"
ok, why = restoreWith(function() end)
assert(not ok and why == "unsupported-format", tostring(why))
-- 消えたキーを生き返らせない
bucket[key] = nil
ok, why = recovery.restore(userId, "known-past", latest)
assert(not ok and bucket[key] == nil, "消えたデータを戻さない")
-- 戻した人がもう一度入れる
bucket[key] = copy(past)
bucket[key].gold.free = "invalid-value"
assert(recovery.restore(userId, "known-past", latest))
local back = rt:addPlayer("Back")
rt.stores.data.PlayerData_v1["u_" .. back.UserId] = copy(bucket[key])
local loaded = store.load(back)
assert(loaded and loaded.gold.free == 777, "戻した値で入室できる")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 壊れた値の過去版復旧・購入差分/新形式/削除中/消えたキーの拒否・再入室")
