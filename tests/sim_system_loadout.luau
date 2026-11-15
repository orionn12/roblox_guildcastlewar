--!strict
-- 架空の採用表で画面を検査。実データ・未承認の効果をプレイへ反映しない。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
local player = rt:addPlayer("SystemUI")
local ctx = rt:createClient(player, { touch = process.args[1] == "phone" or process.args[1] == "portrait" })
if process.args[1] == "portrait" then
	rt.workspace.CurrentCamera.ViewportSize = roblox.Vector2.new(390, 844)
end
if process.args[1] == "pad" then
	ctx.uis.GamepadEnabled = true
	ctx.uis.KeyboardEnabled = false
	ctx.uis.MouseEnabled = false
end
local common = rt.game.ReplicatedStorage.ClientCommon
local shared = rt.game.ReplicatedStorage.Shared
local Equipment = rt:require(ctx, shared.SystemEquipment)
local Collection = rt:require(ctx, shared.SystemCollection)
local Ui = rt:require(ctx, common.Ui)
local Panel = rt:require(ctx, common.SystemLoadoutPanel)
local Locale = rt:require(ctx, shared.Locale)
Locale.setLanguage(if process.args[2] == "en" then "en" else "ja")
local catalog = {
	fixture_sword = { id = "fixture_sword", kind = "active", system = "onehand_sword" },
	fixture_sword2 = { id = "fixture_sword2", kind = "active", system = "onehand_sword" },
	fixture_guard = { id = "fixture_guard", kind = "passive", system = "onehand_sword" },
	fixture_locked = { id = "fixture_locked", kind = "passive", system = "onehand_sword" },
	fixture_heavy = { id = "fixture_heavy", kind = "passive", system = "twohand_sword" },
}
local profile = {
	job = "warrior",
	activeSet = 1,
	equipmentSets = {},
	items = { "fixture_sword", "fixture_sword2", "fixture_guard", "fixture_heavy" },
	loadout = Equipment.empty(),
}
local owned = { fixture_sword = true, fixture_sword2 = true, fixture_guard = true, fixture_heavy = true }
local changed = roblox.Instance.new("BindableEvent")
local requests = {}
local state = {
	catalog = catalog,
	Changed = changed.Event,
	getProfile = function()
		return profile
	end,
	itemName = function(id)
		return id
	end,
	itemDescription = function(_id)
		return Locale.t("equipment.passive")
	end,
	request = function(action, payload)
		table.insert(requests, { action = action, payload = payload })
		if action == "equip" then
			local updated = Equipment.replace(profile.job, profile.loadout, owned, catalog, payload.kind, payload.slot, payload.item)
			if not updated then
				return { ok = false }
			end
			profile.loadout = updated
		elseif action == "setJob" then
			profile.job, profile.loadout = payload, Equipment.empty()
		elseif action == "selectSet" then
			profile.activeSet = payload
		end
		changed:Fire("profile")
		return { ok = true }
	end,
}
local screen = Ui.screen("SystemEquipmentTest")
Panel.open(screen, state)
rt:run(0.2)
if not Ui.isTouch() then
	local overview = screen:FindFirstChild("SystemOverview", true)
	assert(overview.Parent:IsA("ScrollingFrame"), "Short desktop windows can scroll the full equipment overview")
	assert(overview:FindFirstChildOfClass("UISizeConstraint").MinSize.Y >= 500, "Rendering retains enough height for all eight equipment cards")
end
local expectedDescriptionSize = if Ui.isTouch() then 15 elseif Ui.isGamepad() then 18 else 20
assert(
	screen:FindFirstChild("SystemOverviewInfo", true).TextSize == expectedDescriptionSize,
	"Readable overview text on PC/controller; mobile size retained: " .. tostring(screen:FindFirstChild("SystemOverviewInfo", true).TextSize)
)
if process.args[1] == "pad" then
	assert(Ui.isGamepad(), "実際にパッドのサイズ/ナビゲーション分岐を使う")
	local service = ctx.values.game:GetService("GuiService")
	assert(service.SelectedObject and service.SelectedObject:IsDescendantOf(screen), "窓にパッド選択を移す")
end
for slot = 1, 4 do
	assert(screen:FindFirstChild("SystemSlot_active" .. slot, true), "技4枠")
	assert(screen:FindFirstChild("SystemSlot_passive" .. slot, true), "パッシブ4枠")
end
assert(not screen:FindFirstChild("SystemJob_engineer", true), "追加職は画面に出ない")
local counts = Collection.forJob("warrior", owned, catalog)
assert(counts.owned == 4 and counts.total == 5 and counts.passives == 2, "職ごとの集まり具合")
local firstSlot = screen:FindFirstChild("SystemSlot_passive1", true)
if process.args[1] == "pad" then
	assert(firstSlot.Selectable, "パッドで装備枠を選べる")
	ctx.values.game:GetService("GuiService").SelectedObject = firstSlot
end
rt:click(firstSlot)
rt:run(0.1)
local detail = screen:FindFirstChild("SystemItemInfo", true)
assert(detail.TextSize == expectedDescriptionSize and detail.AutomaticSize == roblox.Enum.AutomaticSize.Y, "Full description grows at readable size")
assert(detail.Parent:IsA("ScrollingFrame") and detail.Parent.Selectable, "Long descriptions can be scrolled with controller")
assert(screen:FindFirstChild("SystemItem_fixture_guard", true), "正しい系統の候補")
assert(not screen:FindFirstChild("SystemItem_fixture_heavy", true), "別の系統を候補にしない")
-- 2026-10-20 会社：持っていない品は候補に出さない。押したらすぐ装備する
assert(not screen:FindFirstChild("SystemItem_fixture_locked", true), "未所持品は候補に出さない")
local before = #requests
local button = screen:FindFirstChild("SystemItem_fixture_guard", true)
assert(button and button:IsA("TextButton"), "候補は押せる絵札")
-- 定期的なプロフィール更新で選択窓を消さない。
changed:Fire("profile")
rt:run(0.1)
assert(screen:FindFirstChild("SystemPicker", true), "関係のない更新で候補を閉じない")
rt:click(button)
rt:run(0.1)
assert(#requests > before and profile.loadout.passives[1] == "fixture_guard", "1回押すと装備する")
assert(not screen:FindFirstChild("SystemPicker", true), "保存後に候補窓を閉じる")
local overviewSlot = screen:FindFirstChild("SystemSlot_passive1", true)
overviewSlot.SelectionGained:Fire()
assert(screen:FindFirstChild("SystemOverviewInfo", true).Text:find("fixture_guard", 1, true), "Selected equipped passive has a description")
assert(screen:FindFirstChild("SystemOverviewInfo", true).Text:find(state.itemDescription("fixture_guard"), 1, true), "Overview includes its full effect")
screen:FindFirstChild("SystemSlot_active1", true).MouseEnter:Fire()
assert(screen:FindFirstChild("SystemOverviewInfo", true).Text == Locale.t("loadout.empty"), "Empty slot clears old description")
-- 職業は横並びではなく、選ぶ欄から一覧を開いて選ぶ
assert(not screen:FindFirstChild("SystemJob_healer", true), "職業を横に並べない")
rt:click(screen:FindFirstChild("SystemJobSelect", true))
rt:run(0.1)
assert(screen:FindFirstChild("SystemJobPicker", true), "職業の一覧が開く")
assert(not screen:FindFirstChild("SystemJob_engineer", true), "追加職は一覧に出ない")
rt:click(screen:FindFirstChild("SystemJob_healer", true))
rt:run(0.1)
assert(profile.job == "healer" and profile.loadout.actives[1] == "", "未所持の基本職は空欄に切替")
assert(not screen:FindFirstChild("SystemJobPicker", true), "選んだら一覧を閉じる")
-- 2026-10-20 会社：技をボタンに割り当てる。札を押すと次のボタンへ（もとそのボタンにあった技と入れ替え）
do
	local Settings = rt.requireInstance(shared.Settings)
	local ClientSettings = rt:require(ctx, common.ClientSettings)
	local chip = screen:FindFirstChild("SystemButtonChip_1", true)
	assert(chip, "技の枠にどのボタンで出るかの札")
	local guiService = ctx.values.game:GetService("GuiService")
	guiService.SelectedObject = chip
	rt:click(chip)
	rt:run(0.1)
	assert(table.concat(ClientSettings.get().buttonOrder, ",") == "2,1,3,4", "札を押すとボタン2に割り当て")
	assert(screen:FindFirstChild("SystemButtonChip_1", true).Text == Locale.t("loadout.buttonChip", { n = 2 }), "札の表示もボタン2に")
	assert(guiService.SelectedObject == chip and chip.Parent ~= nil, "button reassignment preserves the exact focused object")
	assert(chip.NextSelectionDown.Name == "SystemSlot_active1", "button row leads to active skills")
	assert(chip.NextSelectionUp.Name == "SystemJobSelect", "job selection precedes the button row")
	local active = screen:FindFirstChild("SystemSlot_active1", true)
	assert(active.NextSelectionRight.Name == "SystemSlot_active2", "horizontal active navigation skips assignment buttons")
	assert(active.NextSelectionDown.Name == "SystemSlot_passive1", "active row leads to passives")
	assert(screen:FindFirstChild("SystemSet1", true).NextSelectionDown.Name == "SystemJobSelect", "set then job then buttons")
	assert(
		table.concat(Settings.ordered({ "a", "b", "c", "d" }, ClientSettings.get().buttonOrder), ",") == "b,a,c,d",
		"戦場ではボタンの順に並べる"
	)
	ClientSettings.save(Settings.default())
	rt:run(0.6)
end
rt:click(screen:FindFirstChild("SystemSet3", true))
rt:run(0.1)
assert(profile.activeSet == 3, "3セットの切替")
Ui.closePanels(screen)
changed:Fire("profile")
rt:run(0.1)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(
	"✓ 系統装備UI・8枠/職業の一覧・未所持を出さない/別系統・1回で保存・定期更新・閉じた後 OK",
	process.args[1] or "pc",
	process.args[2] or "ja"
)
