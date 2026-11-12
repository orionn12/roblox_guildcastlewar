--!strict
-- 本番には接続せず、過去版・競合・購入履歴・ギルド保持・新形式拒否を確認する。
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
local writes = rt.stores.writes
assert(recovery.inspect(userId, "known-past").gold.free == 777, "復旧候補の通貨を読み出せる")
assert(recovery.versions(userId):GetCurrentPage()[1].Version == "known-past", "過去版の識別子を取得できる")
assert(rt.stores.writes == writes, "調査は書き込まない")
assert(not recovery.restore(userId, "known-past", latest), "同じサーバーでプレイ中は拒否")
rt:removePlayer(p)
local before = serde.encode("json", bucket[key])
local function rejected(reason)
	local ok, why = recovery.restore(userId, "known-past", "current-version")
	assert(not ok and why == reason, tostring(why))
	assert(serde.encode("json", bucket[key]) == before, "拒否時に現在データを変えない")
end
failRead = true
rejected("read-failed")
failRead = false
failWrite = true
rejected("write-failed")
failWrite = false
concurrent = true
rejected("changed-version")
concurrent, latest = false, "current-version"
bucket[key].lock = { jobId = "other-server", at = rt.baseTime }
before = serde.encode("json", bucket[key])
rejected("player-online")
bucket[key].lock = nil
table.insert(bucket[key].receipts, "new-purchase")
before = serde.encode("json", bucket[key])
rejected("receipts-changed")
table.remove(bucket[key].receipts)
bucket[key].equipmentVersion = 2
before = serde.encode("json", bucket[key])
rejected("unsupported-format")
bucket[key].equipmentVersion = 1
local ops = rt.requireInstance(common.OperationsStore)
assert(ops.profileIssue(userId) and #ops.snapshot().profileIssues == 1, "復旧前の破損通知を記録")
bucket[key].migrationBackups = { ["9:1"] = { at = rt.baseTime, data = { version = 8, gold = { free = 987, paid = 9 } } } }
local ok, why = recovery.restore(userId, "known-past", latest)
assert(ok, tostring(why))
assert(#ops.snapshot().profileIssues == 0, "復旧成功時に保存データ要確認の未解決通知も自動で解消する")
assert(bucket[key].gold.free == 777 and bucket[key].points == 55, "過去版の通貨とポイントを復旧")
assert(bucket[key].receipts[1] == "already-granted", "購入済み記録を保持")
assert(bucket[key].guildId == "current-guild" and bucket[key].guildIds[1] == "current-guild", "共有ギルドとの関係を巻き戻さない")
assert(bucket[key].migrationBackups["9:1"].data.gold.free == 987, "過去版の復旧でも現在の移行前の写しを失わない")
assert(bucket[key].lock == nil, "過去のサーバーロックを復活させない")
assert(recovery.inspect(userId, "missing") == nil, "失われた過去版を初期データで置き換えない")
assert(recovery.versions(0) == nil and recovery.versions(math.huge) == nil, "不正UserIdは読込前に拒否")
local migrated = store.prepareRecovery({ version = 1, tickets = { free = 3, paid = 2 } })
assert(
	migrated and migrated.version == 10 and migrated.gold.free == 300 and migrated.gold.paid == 200,
	"旧形式の復旧でも購入由来通貨を失わない"
)
for _, invalid in
	{
		{},
		{ version = 9, gold = {} },
		{ version = 9, gold = { free = "100", paid = 0 } },
		{ version = 9, gold = { free = -1, paid = 0 } },
		{ version = 9, gold = { free = math.huge, paid = 0 } },
	}
do
	assert(store.prepareRecovery(invalid) == nil, "壊れた過去版を初期値で復旧しない")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 過去版復旧・調査は読取のみ・並行更新/プレイ中/レシート相違/新形式を拒否・ギルド保持")
