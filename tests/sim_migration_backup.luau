--!strict
-- 移行前の写しを確保してから移行し、競合・期限・削除時も元データを守る。
local Runtime = require("./sim/Runtime")
local serde = require("@lune/serde")
local rt = Runtime.new({ live = true, jobId = "migration-backup" })
rt:mountProject("lobby.project.json")
local common, shared = rt.game.ServerScriptService.Common, rt.game.ReplicatedStorage.Shared
local service = rt.services.DataStoreService
local getStore = service.GetDataStore
local ds = getStore(service, "PlayerData_v1")
local update = ds.UpdateAsync
local conflict = false
local fail = false
ds.UpdateAsync = function(self, key, transform)
	if fail then
		error("simulated write failure")
	end
	if conflict then
		conflict = false
		transform(self:GetAsync(key))
		update(self, key, function(old)
			old.gold.free = 22222
			return old
		end)
	end
	return update(self, key, transform)
end
service.GetDataStore = function(self, name, ...)
	return if name == "PlayerData_v1" then ds else getStore(self, name, ...)
end
local store = rt.requireInstance(common.PlayerStore)
local backup = rt.requireInstance(shared.MigrationBackup)
local retention = rt.requireInstance(shared.Config).MigrationBackupRetentionSeconds
local function legacy(p)
	rt.stores.data.PlayerData_v1["u_" .. p.UserId] = {
		version = 8,
		equipmentVersion = 0,
		gold = { free = 987, paid = 9 },
		points = 12,
		receipts = { "purchase-kept" },
		items = { staff_seal = true },
		job = "mage",
		starterChosen = true,
	}
end
local p = rt:addPlayer("OldProfile")
legacy(p)
local original = serde.encode("json", ds:GetAsync("u_" .. p.UserId))
local loaded = store.load(p)
assert(loaded and loaded.version == 10 and loaded.gold.free == 987 and loaded.gold.paid == 9, "移行後も通貨/所持品を保持")
local raw = ds:GetAsync("u_" .. p.UserId)
assert(raw.version == 8 and raw.migrationBackups["10:1"], "移行前の写しをロックと同じ保存で先に確保")
assert(serde.encode("json", raw.migrationBackups["10:1"].data) == original, "元の版・装備・購入履歴をそのまま残す")
store.update(p, function(d)
	d.gold.free = 555
end)
assert(store.save(p), "通常の保存を継続")
local saved = ds:GetAsync("u_" .. p.UserId)
assert(
	saved.version == 10 and saved.gold.free == 555 and saved.migrationBackups["10:1"].data.gold.free == 987,
	"同じ時間内の保存でも移行前の状態は上書きしない"
)
local writes = rt.stores.writes
local candidate = rt.requireInstance(common.DataRecovery).inspectMigrationBackup(p.UserId, "10:1")
assert(
	candidate and candidate.version == 8 and candidate.receipts[1] == "purchase-kept" and rt.stores.writes == writes,
	"保守の読取りで書き戻さない"
)
candidate.gold.free = 0
assert(ds:GetAsync("u_" .. p.UserId).migrationBackups["10:1"].data.gold.free == 987, "読み出した写しの編集が保存元を変えない")
local chained = backup.prepare(saved, 11, 1, rt.baseTime, retention)
assert(
	chained.migrationBackups["10:1"] and chained.migrationBackups["11:1"].data.migrationBackups == nil,
	"次の移行でも前の写しを保持し、入れ子で膨らませない"
)
assert(backup.retain(chained, rt.baseTime + retention, retention).migrationBackups == nil, "30日経過した写しを通常保存時に除去")
local q = rt:addPlayer("RetryProfile")
legacy(q)
conflict = true
assert(store.load(q), "競合後の再試行で読める")
assert(ds:GetAsync("u_" .. q.UserId).migrationBackups["10:1"].data.gold.free == 22222, "再試行後の確定した元データを写す")
local failed = rt:addPlayer("FailedCopy")
legacy(failed)
local before = serde.encode("json", ds:GetAsync("u_" .. failed.UserId))
fail = true
local completed, failedResult = false, nil
rt.server.values.task.spawn(function()
	failedResult = store.load(failed)
	completed = true
end)
rt:run(18)
assert(completed and not failedResult, "写しの保存に失敗したら移行して遊ばせない")
fail = false
assert(serde.encode("json", ds:GetAsync("u_" .. failed.UserId)) == before, "保存失敗時は元データに触れない")
assert(store.release(p), "削除前に保存を終える")
rt:removePlayer(p)
assert(store.erase(p.UserId), "本人の削除で移行前の写しも同じキーから消す")
assert(ds:GetAsync("u_" .. p.UserId) == nil, "現在のデータと写しの両方が消える")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 移行前の写し：確保・再試行・同一時間内保存・保守読取り・期限・失敗保護・削除")
