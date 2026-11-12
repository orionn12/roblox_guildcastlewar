--!strict
-- 会社決定の枠と保存移行を、採用前の架空品目で検査する（技の内容を承認した扱いにはしない）。
local Equipment = require("../src/shared/SystemEquipment")
local Profile = require("../src/shared/SystemProfile")
local Jobs = require("../src/shared/Data/SystemJobs")
local Collection = require("../src/shared/SystemCollection")
local Economy = require("../src/shared/SystemEconomy")
local serde = require("@lune/serde")
local catalog: Equipment.Catalog = {}
local owned: { [string]: boolean } = {}
for system in Jobs.systemJobs do
	for _, kind: Equipment.Kind in { "active", "passive" } do
		for number = 1, 2 do
			local id = system .. "_" .. kind .. number
			catalog[id] = { id = id, kind = kind, system = system }
			owned[id] = true
		end
	end
end
local pool = Economy.catalog(catalog)
assert(#pool == 40, "5職全系統の技/パッシブを均等候補にする")
local percentages = Economy.probabilities(catalog)
local total = 0
for _, entry in percentages do
	total += entry.percent
	assert(entry.system and #entry.jobs > 0, "結果と確率に系統/職を持つ")
end
assert(math.abs(total - 100) < 0.0001, "表示確率の合計100%")
for index, entry in pool do
	local rolled = Economy.roll(catalog, {}, function()
		return (index - 0.5) / #pool
	end)
	assert(rolled and rolled.id == entry.id and not rolled.duplicate and rolled.points == 0, "各候補に等幅の抽選区間")
	local duplicate = Economy.roll(catalog, owned, function()
		return (index - 0.5) / #pool
	end)
	assert(duplicate and duplicate.duplicate and duplicate.points == 10, "重複だけ10ポイント")
	assert(entry.cost == 300, "技/パッシブ指定交換300")
end
assert(not Economy.roll({}, {}, function()
	return 0
end), "空の採用表では購入抽選しない")
for _, value in { 0 / 0, math.huge, -0.1, 1 } do
	assert(not Economy.roll(catalog, {}, function()
		return value
	end), "不正な乱数を拒否")
end
for _, job in Jobs.list do
	local counts = Collection.forJob(job.id, owned, catalog)
	assert(counts.owned == 8 and counts.total == 8, "職ごとの集まり具合")
end
local function kitFor(job: string): Equipment.Loadout
	local kit = Equipment.empty()
	for slot = 1, 4 do
		local system = Equipment.systemForSlot(job, slot) :: string
		kit.actives[slot] = system .. "_active" .. ((slot - 1) % 2 + 1)
		kit.passives[slot] = system .. "_passive" .. ((slot - 1) % 2 + 1)
	end
	return kit
end
assert(not Profile.chooseStarter({ starterChosen = false }, "warrior", Equipment.empty(), {}), "採用表がないと初期配布を確定しない")
assert(#Jobs.list == 5, "最初の公開は5職")
for _, job in Jobs.list do
	local kit = kitFor(job.id)
	assert(Equipment.validate(job.id, kit, owned, catalog), "技4/パッシブ4を装備できる")
	assert(Equipment.validate(job.id, Equipment.empty(), {}, catalog), "全枠空でも出撃できる")
	local wrong = Equipment.normalize(job.id, kit, owned, catalog)
	wrong.passives[1] = kit.passives[3]
	assert(not Equipment.validate(job.id, wrong, owned, catalog), "別系統のパッシブ拒否")
	wrong.passives[1] = kit.actives[1]
	assert(not Equipment.validate(job.id, wrong, owned, catalog), "技をパッシブ枠へ送れない")
	wrong = Equipment.normalize(job.id, kit, owned, catalog)
	wrong.actives[2] = wrong.actives[1]
	assert(not Equipment.validate(job.id, wrong, owned, catalog), "同じ技を重ねられない")
	local missing = table.clone(owned)
	missing[kit.passives[1]] = nil
	assert(not Equipment.validate(job.id, kit, missing, catalog), "未所持パッシブ拒否")
	local swapped = Equipment.replace(job.id, kit, owned, catalog, "active", 1, kit.actives[2])
	assert(swapped and swapped.actives[1] == kit.actives[2] and swapped.actives[2] == kit.actives[1], "同じ系統内で交換")
	assert(kit.actives[1] ~= swapped.actives[1], "元の装備を変更しない")
	assert(not Equipment.replace(job.id, kit, owned, catalog, "passive", 1, kit.passives[3]), "付け替えでも系統を検査")
	local cleared = Equipment.replace(job.id, kit, owned, catalog, "active", 1, "")
	assert(cleared and cleared.actives[1] == "", "1枠だけ外せる")
	assert(Equipment.normalize(job.id, cleared, owned, catalog).actives[1] == "", "空欄を勝手に補充しない")
end
local warrior = kitFor("warrior")
for _, slot in { 0, -1, 5, 1.5, math.huge, -math.huge, 0 / 0, "1", false } do
	assert(not Equipment.replace("warrior", warrior, owned, catalog, "active", slot, ""), "不正な枠番号拒否")
end
assert(not Equipment.validate("engineer", warrior, owned, catalog), "追加職は未公開")
for _, lo in
	{ false, "loadout", {}, { actives = false, passives = {} }, { actives = { [5] = "" }, passives = {} }, { actives = { ["1"] = "" }, passives = {} } }
do
	assert(not Equipment.validate("warrior", lo, owned, catalog), "不正な装備データを拒否")
end
local legacy = {
	version = 6,
	gold = { free = 1234, paid = 17 },
	points = 80,
	receipts = { "purchase-1", "purchase-2" },
	guildId = "my-guild",
	guildIds = { "my-guild" },
	stats = { wins = 7, damage = 320 },
	starterChosen = true,
	activeSet = 2,
	specialJobs = { engineer = true },
	items = { onehand_sword_active1 = true, twohand_sword_active1 = true, armor_fixture = true, old_extra_skill = true },
	equipmentSets = {
		{ job = "warrior", loadout = { weapons = { "twohand_sword_active1", "onehand_sword_active1" }, armors = { "armor_fixture" } } },
		{ job = "engineer", loadout = { weapons = { "onehand_sword_active1" }, armors = { "armor_fixture" } } },
		{ job = "healer", loadout = { weapons = {}, armors = {} } },
	},
}
local before = serde.encode("json", legacy)
local migrated, err = Profile.migrate(legacy, catalog, { armor_fixture = true })
assert(migrated and not err, "版11の保存データを移行できる")
assert(serde.encode("json", legacy) == before, "移行元を変更しない")
assert(migrated.version == 10 and migrated.equipmentVersion == 1, "新形式の版")
assert(migrated.gold.free == 1234 and migrated.gold.paid == 17 and migrated.points == 80, "通貨/ポイントを保持")
assert(#migrated.receipts == 2 and migrated.guildId == "my-guild" and migrated.stats.wins == 7, "レシート/ギルド/戦績保持")
assert(not migrated.items.armor_fixture and not migrated.retiredItems.armor_fixture, "防具を破棄")
assert(migrated.retiredItems.old_extra_skill, "採用されなかった旧技を保管")
assert(
	migrated.equipmentSets[1].loadout.actives[1] == "onehand_sword_active1" and migrated.equipmentSets[1].loadout.actives[3] == "twohand_sword_active1",
	"旧武器を一致する系統へ移動"
)
assert(migrated.equipmentSets[1].loadout.passives[1] == "", "旧防具から勝手にパッシブを配らない")
assert(migrated.equipmentSets[2].job == "warrior" and migrated.equipmentSets[2].loadout.actives[1] == "", "非公開の追加職は空欄基本職へ")
local twice = Profile.migrate(migrated, catalog, { armor_fixture = true })
assert(twice and serde.encode("json", twice) == serde.encode("json", migrated), "移行が繰り返されても変わらない")
assert(not Profile.migrate({ version = 99 }, catalog, {}), "将来形式を古いコードで壊さない")
assert(not Profile.migrate({ equipmentVersion = 99 }, catalog, {}), "将来の装備形式も保護")
for _, job in Jobs.list do
	local selected = Profile.chooseStarter({ items = {}, starterChosen = false, gold = { free = 1000, paid = 0 } }, job.id, kitFor(job.id), catalog)
	assert(selected and selected.job == job.id and selected.starterChosen, "初期職を選べる")
	local count = 0
	for id in selected.items do
		count += 1
		assert(table.find(job.systems, catalog[id].system), "選んだ職の2系統だけ配布")
	end
	assert(count == 8, "選んだ職だけ技4/パッシブ4")
	assert(not Profile.chooseStarter(selected, job.id, kitFor(job.id), catalog), "初期配布の二重付与を拒否")
	assert(selected.equipmentSets[2].loadout.actives[1] == "", "ほかのセットは勝手に初期装備にしない")
	local restored = Profile.migrate(selected, catalog, {})
	assert(
		restored and restored.loadouts[job.id].actives[1] == selected.equipmentSets[1].loadout.actives[1],
		"再接続で同職の空きセットに現在の装備を上書きされない"
	)
	local another = Profile.changeJob(restored, if job.id == "warrior" then "healer" else "warrior", catalog)
	assert(another and another.equipmentSets[another.activeSet].loadout.actives[1] == "", "ほかの職へ切替えても装備を配布/自動補充しない")
	assert(not Profile.changeJob(restored, "engineer", catalog), "隠した追加職へのRPC相当の変更を拒否")
	local changed = Profile.equip(restored, "active", 1, "", catalog)
	assert(
		changed and changed.loadouts[job.id].actives[1] == "" and selected.equipmentSets[1].loadout.actives[1] ~= "",
		"装備操作はコピーにだけ反映し、選択セットと職キャッシュを一致させる"
	)
	local switched = Profile.selectSet(changed, 2, catalog)
	assert(switched and switched.activeSet == 2 and switched.loadouts[job.id].actives[1] == "", "セット切替でもキャッシュ一致")
	assert(not Profile.selectSet(changed, 0 / 0, catalog), "セット番号NaNを拒否")
end
print("✓ 5職/10系統・空欄・不正装備拒否・旧保存移行/再移行・初期1職配布の基盤 OK")
