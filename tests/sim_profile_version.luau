--!strict
-- 新しい保存形式を旧サーバーが壊さない。DataStore相当の読み込み/保存経路を検査。
local Runtime = require("./sim/Runtime")
local serde = require("@lune/serde")
local rt = Runtime.new({ live = true, jobId = "old-server" })
rt:mountProject("lobby.project.json")
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
local ds = rt.stores.data.PlayerData_v1
local newer = rt:addPlayer("NewFormat")
local newKey = "u_" .. newer.UserId
ds[newKey] = {
	version = 10,
	equipmentVersion = 1,
	gold = { free = 777, paid = 10 },
	points = 50,
	receipts = { "saved-purchase" },
	items = { approved_passive = true },
	equipmentSets = { { job = "warrior", loadout = { actives = { "", "", "", "" }, passives = { "approved_passive", "", "", "" } } } },
}
local snapshot = serde.encode("json", ds[newKey])
assert(store.load(newer) == nil and newer.Parent == nil, "新形式を扱えないサーバーで遊ばせない")
assert(serde.encode("json", ds[newKey]) == snapshot, "読み込み拒否で通貨/購入履歴/装備/ロックを変えない")
local current = rt:addPlayer("CurrentFormat")
local loaded = store.load(current)
assert(loaded and loaded.version == 9, "現在の形式は通常どおり読み込める")
store.update(current, function(data)
	data.points = 15
end)
assert(store.save(current), "現在の形式は保存できる")
local key = "u_" .. current.UserId
-- 他の更新が新形式へ進んだ直後、古いメモリ上のプロフィールから保存を試す。
ds[key].version = 10
ds[key].equipmentVersion = 1
ds[key].newOnlyField = { passives = { "new-passive" } }
local beforeSave = serde.encode("json", ds[key])
assert(not store.save(current), "旧メモリから新しい形式を上書きしない")
assert(serde.encode("json", ds[key]) == beforeSave, "保存拒否後も新形式を保持")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 保存形式の更新：新形式の読み込み/旧メモリ保存を拒否・通貨/レシート/新装備保持 OK")
