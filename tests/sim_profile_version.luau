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
	version = 11,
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
assert(loaded and loaded.version == 10, "現在の形式は通常どおり読み込める")
store.update(current, function(data)
	data.points = 15
end)
assert(store.save(current), "現在の形式は保存できる")
local key = "u_" .. current.UserId
-- 他の更新が新形式へ進んだ直後、古いメモリ上のプロフィールから保存を試す。
ds[key].version = 11
ds[key].equipmentVersion = 1
ds[key].newOnlyField = { passives = { "new-passive" } }
local beforeSave = serde.encode("json", ds[key])
assert(not store.save(current), "旧メモリから新しい形式を上書きしない")
assert(serde.encode("json", ds[key]) == beforeSave, "保存拒否後も新形式を保持")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
local nextEquipment = rt:addPlayer("NextEquipmentFormat")
local equipmentKey = "u_" .. nextEquipment.UserId
ds[equipmentKey] = { version = 9, equipmentVersion = 2, gold = { free = 888, paid = 20 }, receipts = { "future-equipment" } }
local equipmentSnapshot = serde.encode("json", ds[equipmentKey])
assert(store.load(nextEquipment) == nil, "装備形式だけが新しいデータもロック取得前に拒否")
assert(serde.encode("json", ds[equipmentKey]) == equipmentSnapshot, "装備の新形式を読み込み拒否してもデータとロックを変えない")
ds[key].version, ds[key].equipmentVersion = 9, 2
local equipmentBeforeSave = serde.encode("json", ds[key])
assert(not store.save(current), "旧装備形式からの保存で新装備を上書きしない")
assert(serde.encode("json", ds[key]) == equipmentBeforeSave, "保存拒否で新装備と通貨を保持")
for _, corrupt in
	{
		{ version = 9, gold = { free = -10, paid = 5 } },
		{ version = 9, gold = { free = "broken", paid = 5 } },
		{ version = 9, gold = { free = 50, paid = 5 }, stats = "broken" },
		"not-a-profile",
	}
do
	local damaged = rt:addPlayer("DamagedProfile")
	local damagedKey = "u_" .. damaged.UserId
	ds[damagedKey] = corrupt
	local original = serde.encode("json", corrupt)
	assert(store.load(damaged) == nil and damaged.Parent == nil, "malformed live profile is refused without an exception")
	assert(serde.encode("json", ds[damagedKey]) == original, "malformed live profile is not replaced or locked")
end
print("✓ 保存形式の更新：新形式/破損の読み込み/旧メモリ保存を拒否・通貨/レシート/新装備保持 OK")
