--!strict
-- パッドモードの実際のロビーUIから職業選択→掲示板→1人出撃を通す。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ studioBattlePreview = true })
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:run(1)
local ctx
local p = rt:addPlayer("PadSolo", function(player)
	ctx = rt:createClient(player)
	ctx.uis.GamepadEnabled = true
	ctx.uis.KeyboardEnabled = false
	ctx.uis.MouseEnabled = false
end)
rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
rt:run(2)
local ui = ctx.playerGui:FindFirstChild("LobbyUi")
local service = ctx.values.game:GetService("GuiService")
local common = rt.game:GetService("ReplicatedStorage").ClientCommon
local nav = rt:require(ctx, common.GamepadNavigation)
local function activate(button)
	assert(button and button.Selectable, "パッドから選択可能なボタン")
	service.SelectedObject = button
	rt:click(button) -- Robloxの標準A/×→Activatedと同じクリック先を検査する。
	rt:run(2)
end
assert(service.SelectedObject and service.SelectedObject:IsDescendantOf(ui), "初期職に自動選択\n" .. table.concat(rt.errors, "\n"))
assert(ctx.playerGui.ControllerGuide.Enabled, "パッドのメニュー操作を画面に表示")
local mage
for _, d in ui:GetDescendants() do
	if d:IsA("TextLabel") and string.find(d.Text, "マジシャン", 1, true) and d.Parent:IsA("TextButton") then
		mage = d.Parent
		break
	end
end
activate(mage)
activate(ui:FindFirstChild("GiftAccept", true))
assert(ui:FindFirstChild("TutorialDeploy", true), "初回案内の出撃入口がある")
local commonUi = rt:require(ctx, common.Ui)
commonUi.closePanels(ui)
activate(ui:FindFirstChild("Bar_profile", true))
assert(service.SelectedObject and service.SelectedObject:IsDescendantOf(ui:FindFirstChild("Window", true)), "開いたプロフィールに選択を移す")
local beforeReveal = service.SelectedObject
local closed = 0
local reveal = rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient.GachaReveal)
reveal.show(ui, { { id = "staff_fireball" } }, function()
	closed += 1
end)
local function back()
	ctx.uis.InputBegan:Fire({ KeyCode = roblox.Enum.KeyCode.ButtonB, UserInputType = roblox.Enum.UserInputType.Gamepad1, Position = roblox.Vector3.zero }, true)
	rt:run(0.3)
end
rt:run(1.2)
assert(service.SelectedObject and service.SelectedObject.Name == "GachaReceive", "ガチャ演出後は受け取りへ選択")
back()
assert(closed == 1 and service.SelectedObject == beforeReveal, "B/丸でガチャを閉じて掲示板に復帰")
for _, prompt in rt.workspace.Lobby:GetDescendants() do
	if prompt:IsA("ProximityPrompt") then
		assert(prompt.GamepadKeyCode == roblox.Enum.KeyCode.ButtonA, "11/20の配置：施設はA/×で開く")
		if prompt:GetAttribute("Opens") == "board" then
			assert(prompt.HoldDuration == 0, "出撃入口だけ長押しを廃止")
		end
	end
end
commonUi.closePanels(ui)
activate(ui:FindFirstChild("Bar_board", true))
rt:run(18)
assert(
	p:GetAttribute("StudioBattle") == true and ctx.playerGui:FindFirstChild("Hud"),
	"1人出撃して戦場HUDまで進む: " .. table.concat(rt.errors, "\n")
)
-- 初戦のガイドは閉じてから操作する。
local help = ctx.playerGui:FindFirstChild("HelpModal", true)
if help then
	ctx.uis.InputBegan:Fire({ KeyCode = roblox.Enum.KeyCode.ButtonB, UserInputType = roblox.Enum.UserInputType.Gamepad1, Position = roblox.Vector3.zero }, true)
	rt:run(1)
end
assert(not nav.blocked(), "ロビーの窓が戦場の操作ロックとして残らない")
local net = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net)
net.event("Feed"):FireClient(p, { t = "result", reason = "time", money = 0, contribution = 0, rank = 1, kills = 0, damage = 0 })
rt:run(2)
assert(ctx.playerGui:FindFirstChild("MatchOutcome", true), "Battle shows the outcome immediately")
assert(not ctx.playerGui:FindFirstChild("ResultWindow", true), "Detailed results wait until the gathering")
net.event("Feed"):FireClient(p, { t = "rooms" })
rt:run(0.3)
activate(ctx.playerGui:FindFirstChild("RoomResultButton", true))
local result = ctx.playerGui:FindFirstChild("ResultWindow", true)
assert(result and service.SelectedObject and service.SelectedObject:IsDescendantOf(result), "Controller selects detailed results in gathering")
local timeReasonShown = false
for _, label in result:GetDescendants() do
	if label:IsA("TextLabel") and label.Text == "時間切れで城主が決定" then
		timeReasonShown = true
	end
end
assert(timeReasonShown, "Time-limit results must not say forfeit")
back()
assert(not result.Visible and not nav.blocked(), "Closing results restores movement")
activate(ctx.playerGui:FindFirstChild("ReopenResultBtn", true))
assert(result.Visible and service.SelectedObject:IsDescendantOf(result), "Controller can reopen results")
back()
assert(not ctx.playerGui:FindFirstChild("NextMatchButton", true), "Social exits use physical portals")
assert(ctx.playerGui:FindFirstChild("MatchRewardPopup", true) and not nav.blocked(), "Reward popup does not lock movement")
rt:run(6.5)
assert(not ctx.playerGui:FindFirstChild("MatchRewardPopup", true).Visible, "Reward popup automatically closes")
-- 実際に試合を終了させ、雑談室の共通編集画面から技を交換する。
local match = rt.requireInstance(rt.game.ServerScriptService.BattlePreview.MatchService)
assert(match.setRemaining(1))
rt:run(17)
assert(match.getPhase() == "rooms", "Server permits equipment edits in the gathering")
assert(ui.Enabled, "試合後に同じロビーの全機能へ復帰")
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
store.update(p, function(data)
	data.items.staff_wind = true
end)
rt:run(0.2)
local setButton = ui:FindFirstChild("Bar_loadout", true)
assert(setButton, "Gathering has a sets button")
local roomScreen = ui
activate(setButton)
assert(nav.blocked() and roomScreen:FindFirstChild("Shade"), "Room editor is a controller modal")
local slotButton = roomScreen:FindFirstChild("SystemSlot_active1", true)
activate(slotButton)
local thunder = roomScreen:FindFirstChild("SystemItem_staff_wind", true)
assert(thunder, "Gathering lists the owned skill")
activate(thunder)
local equipment = net.func("EquipmentRequest").OnServerInvoke(p, "getState")
assert(equipment.ok and equipment.profile.loadout.actives[1] == "staff_wind", "Room UI saves the selected skill to its slot")
back()
activate(ui:FindFirstChild("Bar_board", true))
rt:run(18)
assert(p:GetAttribute("StudioBattle") and not ui.Enabled, "ロビーから出撃して次の試合へ")
assert(not nav.blocked(), "装備編集が次の戦場の入力を塞がない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ パッドUI：初期職→掲示板→1人出撃→戦場→結果/再表示→雑談ルーム OK")
