--!strict
-- 実際のパッド型入力（processed=trueを含む）で、移動・照準・窓の復帰を検査する。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local E, V = roblox.Enum, roblox.Vector3
local platform = require("@lune/process").args[1] or "pc"
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game:GetService("ReplicatedStorage")
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local p = rt:addPlayer("Pad")
p:LoadCharacterAsync()
p.Character.HumanoidRootPart.Position = p.Character.HumanoidRootPart.CFrame.Position
local ctx = rt:createClient(p)
ctx.uis.GamepadEnabled = platform ~= "phone"
ctx.uis.TouchEnabled = platform == "phone"
ctx.uis.KeyboardEnabled = platform == "pc"
ctx.uis.MouseEnabled = platform == "pc"
ctx.uis.GetImageForKeyCode = function(_, key)
	return "rbxasset://pad/" .. platform .. "/" .. key.Name
end
ctx.uis.GetStringForKeyCode = function(_, key)
	local ps = {
		ButtonA = "ButtonCross",
		ButtonB = "ButtonCircle",
		ButtonX = "ButtonSquare",
		ButtonY = "ButtonTriangle",
	}
	local xbox = { ButtonL1 = "ButtonLB", ButtonR1 = "ButtonRB", ButtonL2 = "ButtonLT", ButtonR2 = "ButtonRT" }
	return if platform == "ps" then ps[key.Name] or key.Name else xbox[key.Name] or key.Name
end
ctx.uis.GetConnectedGamepads = function()
	return {}
end
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local mode = rt:require(ctx, rep.ClientCommon.InputMode)
local nav = rt:require(ctx, rep.ClientCommon.GamepadNavigation)
ui.setupScreen()
local cas = ctx.values.game:GetService("ContextActionService")
local bindings = {}
local originalBind = cas.BindActionAtPriority
cas.BindActionAtPriority = function(self, name, callback, ...)
	bindings[name] = callback
	originalBind(self, name, callback, ...)
end
local controls = rt:require(ctx, rep.ClientCommon.Controls)
local calls = {}
net.event("UseSkill").OnServerEvent:Connect(function(_, slot, payload)
	table.insert(calls, { slot = slot, payload = payload })
end)
controls.start()
net.event("SkillResult"):FireClient(p, { t = "loadout", actives = { "staff_fireball", "staff_ice", "gstaff_quake", "staff_purify" } })
rt:run(0.6)
local guiService = ctx.values.game:GetService("GuiService")
local function input(key, position)
	return { KeyCode = key, Position = position or V.zero, UserInputType = E.UserInputType.Gamepad1 }
end
local function press(key)
	local value = input(key)
	ctx.uis.InputBegan:Fire(value, true)
	ctx.uis.InputEnded:Fire(value, true)
	rt:run(0.6)
end
local function stick(key, value)
	ctx.uis.InputChanged:Fire(input(key, value), true)
	rt:run(0.2)
end
-- CASがUISより先に呼ばれても、最初の倒し込みを機器切替で消さない。
rt:pressKey(E.KeyCode.Tab)
local firstStick = input(E.KeyCode.Thumbstick1, V.new(1, 0, 0))
bindings.GuildPadSticks("GuildPadSticks", E.UserInputState.Change, firstStick)
ctx.uis.InputChanged:Fire(firstStick, true)
rt:run(0.2)
assert(p.Character.Humanoid:GetAttribute("__simMoveDirection").X > 0.9, "最初のパッド入力は処理順に依存しない")
stick(E.KeyCode.Thumbstick1, V.new(0, 1, 0))
assert(mode.get() == "gamepad" and ui.isGamepad(), "PCでもパッドを使ったら機器判定が切り替わる")
assert(p.Character.Humanoid:GetAttribute("__simMoveDirection").Z < -0.9, "左スティックは画面上の北へ移動")
stick(E.KeyCode.Thumbstick1, V.new(0.1, 0.1, 0))
assert(p.Character.Humanoid:GetAttribute("__simMoveDirection").Magnitude == 0, "ドリフトを抑える")
stick(E.KeyCode.Thumbstick2, V.new(0.8, 0, 0))
for slot, key in { E.KeyCode.ButtonL1, E.KeyCode.ButtonR1, E.KeyCode.ButtonL2, E.KeyCode.ButtonR2 } do
	press(key)
	assert(calls[#calls].slot == slot and calls[#calls].payload.dir.X > 0.99, "処理済みパッド入力でも4枠と右照準が対応")
end
local target = calls[3].payload.target
local weapon = rt.requireInstance(rep.Shared.Data.Weapons).byId.gstaff_quake
assert(
	target and math.abs((target - p.Character.HumanoidRootPart.Position).Magnitude - weapon.range) < 0.01,
	"範囲技はスティック倒し込み量に依存せず指定射程の固定距離"
)
stick(E.KeyCode.Thumbstick2, V.zero)
press(E.KeyCode.ButtonL1)
assert(calls[#calls].payload.dir.X > 0.99, "右スティックを離しても最後の照準を保持")
local icon = ctx.playerGui:FindFirstChild("PadKeyIcon", true)
assert(icon and icon.Visible and string.find(icon.Image, platform, 1, true), "機器が返すパッドアイコンを表示")
assert(icon.Parent.Visible, "タッチで開始しても、接続したパッドの操作札が表示される")

local hints = rt:require(ctx, rep.ClientCommon.PadHints)
local composeHint = hints.text("chat.padComposeSend")
assert(composeHint:find(if platform == "ps" then "□" else "X", 1, true), "接続機器だけのチャットボタン名")
assert(not composeHint:find("/", 1, true) and not composeHint:find("{", 1, true), "他機種のボタン名と未展開引数を残さない")
assert(hints.text("hint.pad"):find(if platform == "ps" then "L1/R1/L2/R2" else "LB/RB/LT/RT", 1, true), "肩の案内も接続機器の表記だけを使う")
assert(ui.layoutTouch() == (platform == "phone"), "パッドへ切り替えても画面配置は元の端末のまま")
if platform == "phone" then
	local viewport = rt.workspace.CurrentCamera.ViewportSize
	rt.workspace.CurrentCamera.ViewportSize = roblox.Vector2.new(733, 391)
	ctx.uis.KeyboardEnabled = true
	assert(ui.layoutTouch(), "スマホ寸法はキーボード併用・Studioエミュレーターでも維持")
	ctx.uis.KeyboardEnabled = false
	rt.workspace.CurrentCamera.ViewportSize = viewport
end
local guideIcon = ctx.playerGui:FindFirstChild("HintIcon_ButtonX", true)
assert(
	guideIcon and guideIcon.Image:find(platform, 1, true) and not guideIcon.Active and not guideIcon.Selectable,
	"案内の純正パッド画像は機器別・操作対象外"
)
local screen = ui.screen("PadMenus", 10)
local board = ui.button(screen, "Board", function() end, { Name = "Bar_board" })
press(E.KeyCode.ButtonY)
assert(guiService.SelectedObject == board and nav.blocked(), "Y/三角でロビーや戦場のメニュー選択を開始")
local before = #calls
press(E.KeyCode.ButtonR2)
stick(E.KeyCode.Thumbstick1, V.new(1, 0, 0))
assert(#calls == before and p.Character.Humanoid:GetAttribute("__simMoveDirection").Magnitude == 0, "選択中は技と移動を抑止")
press(E.KeyCode.ButtonB)
assert(not guiService.SelectedObject and not nav.blocked(), "B/丸でメニューから戦闘へ戻る")

local win, body, close = ui.panel(screen, "Mandatory", nil, false)
local mandatory = ui.button(body, "Choose", function() end)
rt:run(0.3)
assert(guiService.SelectedObject == mandatory, "必須職業選択に最初のカーソルが入る")
press(E.KeyCode.ButtonB)
assert(win.Parent, "必須選択を戻るで消して行き詰まらせない")
mandatory:Destroy()
local replacement = ui.button(body, "Replacement", function() end)
rt:run(0.3)
assert(guiService.SelectedObject == replacement, "一覧の再描画で選択を失わない")
ui.confirm("confirm", "common.ok", "common.cancel", function()
	error("意図せず承認した")
end)
rt:run(0.3)
assert(guiService.SelectedObject.Name == "ConfirmNo", "破壊的な確認の初期選択はいいえ")
press(E.KeyCode.ButtonB)
assert(not ctx.playerGui:FindFirstChild("Confirm") and guiService.SelectedObject == replacement, "上の確認だけ閉じ、下の選択を復元")
close()
rt:run(0.3)
assert(not nav.blocked(), "閉じた窓の入力ロックを解除")

-- PCで説明を開いたままキーボード/別窓へ切り替え、パッドで閉じる。
press(E.KeyCode.ButtonY)
local previousSelection = guiService.SelectedObject
assert(previousSelection ~= nil, "説明を開く前のメニュー選択")
local switched = ui.frame(screen, {})
ui.button(switched, "Close", function() end)
nav.modal(switched, function()
	-- この隔離枠では、親が消える前に来るネイティブのDestroyingを明示配送する。
	switched.Destroying:Fire()
	switched:Destroy()
end)
rt:run(0.3)
ctx.uis.InputBegan:Fire({ KeyCode = E.KeyCode.Q, UserInputType = E.UserInputType.Keyboard }, true)
rt:run(0.1)
press(E.KeyCode.ButtonB)
rt:run(0.3)
assert(not switched.Parent and guiService.SelectedObject == nil and not nav.blocked(), "入力切替後に窓を閉じても古い選択を復元しない")

local resultScreen = ui.screen("ResultPriority", 30)
local result = ui.frame(resultScreen, {})
local resultButton = ui.button(result, "Result", function() end)
nav.modal(result, function()
	result.Visible = false
end)
local lower = ui.frame(screen, {})
local lowerButton = ui.button(lower, "Help", function() end)
nav.modal(lower, function()
	lower:Destroy()
end)
rt:run(0.3)
assert(guiService.SelectedObject == resultButton, "後から登録した説明より手前の結果画面を選ぶ")
press(E.KeyCode.ButtonB)
assert(not result.Visible and guiService.SelectedObject == lowerButton, "結果を閉じると下の窓へ戻る")
result.Visible = true
rt:run(0.3)
assert(guiService.SelectedObject == resultButton, "結果の再表示で選択を戻す")
press(E.KeyCode.ButtonB)
press(E.KeyCode.ButtonB)
resultScreen:Destroy()
rt:run(0.3)
assert(not nav.blocked(), "結果と説明を閉じた後も歩ける")

-- 11/20ユーザー決定：Xで入力、画面キーボード確定で送信。左右はピンに戻す。
local chat = rt.game:GetService("TextChatService")
local channels = roblox.Instance.new("Folder")
channels.Name, channels.Parent = "TextChannels", chat
local channel = roblox.Instance.new("TextChannel")
channel.Name, channel.Parent = "PadTeam", chat.TextChannels
channel:SetAttribute("ChatDestination", "team")
chat.ChatInputBarConfiguration.TargetTextChannel = channel
local composerScreen = ui.screen("PadChatTest")
rt:require(ctx, rep.ClientCommon.ChatComposer).start(composerScreen)
rt:run(0.3)
local box = composerScreen.ChatComposer.ChatInput
press(E.KeyCode.ButtonL3)
press(E.KeyCode.ButtonR3)
assert(not box:IsFocused(), "L3/R3は入力を開始しない")
press(E.KeyCode.ButtonY)
guiService.SelectedObject = box
press(E.KeyCode.ButtonX)
assert(box:IsFocused(), "Xで入力を開始")
box.Text = "controller chat"
press(E.KeyCode.DPadRight)
assert(#rt.chatSends == 0, "画面キーボード内の右は送信に使わない")
guiService.SelectedObject = box
-- PCは画面キーボードが出ず、BでもエンジンがFocusLostを発火しない。
press(E.KeyCode.ButtonB)
assert(not box:IsFocused(), "processed扱いのBでも入力欄自身のフォーカスを解除")
assert(guiService.SelectedObject == nil and not ui.inputBlocked(), "取消したら選択も入力ロックも解除")
press(E.KeyCode.DPadRight)
rt:run(0.1)
assert(#rt.chatSends == 0 and box.Text == "controller chat", "取消と右では送信せず下書きを残す")
press(E.KeyCode.ButtonX)
assert(box:IsFocused(), "入力欄が選択されたままでもXで下書きへ戻る")
box.ReturnPressedFromOnScreenKeyboard:Fire()
assert(
	not box:IsFocused() and guiService.SelectedObject == nil and not ui.inputBlocked(),
	"画面キーボードの確定でもフォーカスと操作ロックを解除"
)
box.FocusLost:Fire(true)
rt:setFocus(box, false)
rt:run(0.1)
assert(#rt.chatSends == 1 and rt.chatSends[1].text == "controller chat" and box.Text == "", "Xで再編集して確定すると1通だけ送信")
guiService.SelectedObject = nil
press(E.KeyCode.ButtonX)
box.Text = "keyboard confirmed"
box.ReturnPressedFromOnScreenKeyboard:Fire()
box.FocusLost:Fire(true)
rt:setFocus(box, false)
rt:run(0.1)
assert(#rt.chatSends == 2 and rt.chatSends[2].text == "keyboard confirmed", "画面キーボード確定とFocusLostが両方来ても重複しない")
local modal = ui.frame(composerScreen, { Name = "ChatBlocker" })
ui.modal(modal)
box.Text = "do not send"
press(E.KeyCode.DPadRight)
press(E.KeyCode.DPadLeft)
press(E.KeyCode.ButtonX)
rt:run(0.1)
assert(#rt.chatSends == 2 and not box:IsFocused(), "別のメニューのXや左右を奪わず誤送信しない")
modal:Destroy()
box.Text = ""
guiService.SelectedObject = nil

local value = input(E.KeyCode.Thumbstick1, V.new(1, 0, 0))
ctx.uis.InputChanged:Fire(value, true)
rt:run(0.2)
ctx.uis.WindowFocusReleased:Fire()
rt:run(0.2)
assert(p.Character.Humanoid:GetAttribute("__simMoveDirection").Magnitude == 0, "画面を離れたらスティック残留を解除")
ctx.uis.GamepadDisconnected:Fire(E.UserInputType.Gamepad1)
rt:run(0.2)
assert(mode.get() ~= "gamepad", "切断後はキーボード/タッチへ戻る")
rt:pressKey(E.KeyCode.Q)
assert(calls[#calls].slot == 1, "PCキーボードへ戻った後も技を使える")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ " .. platform .. " パッド移動・4技・範囲照準・メニュー・確認復帰・切断 OK")
