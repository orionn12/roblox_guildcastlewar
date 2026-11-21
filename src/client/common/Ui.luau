--!strict
-- UI の小さな部品集（ロビーと戦場で共通）。スマホで押しやすい大きさを基本にする。

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local LocalizationService = game:GetService("LocalizationService")

local Locale = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Locale"))
local ClientSettings = require(script.Parent.ClientSettings)
local InputMode = require(script.Parent.InputMode)
local PadHints = require(script.Parent.PadHints)
local Navigation = require(script.Parent.GamepadNavigation)

local Ui = {}

-- 画面の言語を、プレイヤーの Roblox の言語設定に合わせる（日本語以外は英語）
-- 設定で言語を選んでいたら、そちらを使う（設計書 11.8 U-1）。変えたときは開き直した画面から反映される
function Ui.setupLanguage(waitSeconds: number?)
	-- 11/19 ユーザー実機（Robloxは日本語・設定は英語）：保存した言語はサーバーが入室後に属性で届ける。
	-- 届く前に画面を作ると、作り直さない部品（招待/Plus/操作の案内/出撃の案内/入口の案内など）が日本語のまま残る。
	-- 本番では、画面を作る前に設定が届くのを少しだけ待つ（届かなければRobloxの言語のまま進む）。
	local player = Players.LocalPlayer
	if waitSeconds and player and player:GetAttribute("Settings") == nil and not RunService:IsStudio() then
		local arrived = Instance.new("BindableEvent")
		local finished = false
		local function finish()
			if not finished then
				finished = true
				arrived:Fire()
			end
		end
		local connection = player:GetAttributeChangedSignal("Settings"):Connect(finish)
		task.delay(waitSeconds, finish)
		if player:GetAttribute("Settings") == nil then
			arrived.Event:Wait()
		end
		finished = true
		connection:Disconnect()
	end
	ClientSettings.start()
	local function apply()
		local chosen = ClientSettings.get().language
		if chosen == "ja" or chosen == "en" then
			Locale.setLanguage(chosen)
			return
		end
		local ok, localeId = pcall(function()
			return LocalizationService.RobloxLocaleId
		end)
		Locale.setLanguage(Locale.fromLocaleId(if ok then localeId else nil))
	end
	apply()
	ClientSettings.Changed:Connect(apply)
end

-- 画面の大きさ（読めないとき・0 のときは 1280x720 とする。起動直後や模擬環境では読めないことがある）
function Ui.viewportSize(cam: Camera): Vector2
	local ok, size = pcall(function()
		return cam.ViewportSize
	end)
	if ok and size and size.X > 0 and size.Y > 0 then
		return size
	end
	return Vector2.new(1280, 720)
end

-- スマホは横持ちに固定する（画面は横持ち前提で作っている。設計書 11.8 U-2 の仮決定：縦持ちは対応しない）
local chatInitialized = false
function Ui.setupScreen()
	Navigation.start()
	if not Ui.playerGui():FindFirstChild("ControllerGuide") then
		local guide = Ui.screen("ControllerGuide", 1)
		local label = Ui.text(guide, PadHints.text("controls.padMenu"), {
			Name = "ControllerMenuHint",
			-- 11/18：右上は招待/Plus/地図が並ぶので、ロビーも戦場も左下に置く（一行チャットはこの右から）。
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 20, 1, -12),
			Size = UDim2.fromOffset(230, 100),
			TextSize = 14,
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Bottom,
			TextColor3 = Color3.fromRGB(195, 195, 195),
			BackgroundColor3 = Ui.Theme.bg,
			BackgroundTransparency = 1,
		})
		Ui.corner(label, 6)
		local textLimit = Instance.new("UITextSizeConstraint")
		textLimit.MinTextSize = 10
		textLimit.MaxTextSize = 14
		textLimit.Parent = label
		local function refreshGuide()
			guide.Enabled = true
			PadHints.render(
				label,
				if Ui.isGamepad() then "controls.padMenu" elseif Ui.isTouch() then "controls.touchMenu" else "controls.pcMenu",
				if Ui.isGamepad() then { Enum.KeyCode.ButtonY, Enum.KeyCode.ButtonA, Enum.KeyCode.ButtonB, Enum.KeyCode.ButtonX } else nil
			)
			label.Size = UDim2.fromOffset(if Ui.isTouch() then 165 else 230, if Ui.isTouch() then 48 else 100)
		end
		refreshGuide()
		InputMode.Changed:Connect(refreshGuide)
		ClientSettings.Changed:Connect(refreshGuide)
		task.spawn(function()
			while label.Parent do
				if Ui.isGamepad() then
					refreshGuide()
				end
				task.wait(0.5)
			end
		end)
	end
	pcall(function()
		local gui = Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
		gui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
	end)
	if not chatInitialized then
		chatInitialized = true
		task.spawn(function()
			for _ = 1, 5 do
				local ok = pcall(function()
					game:GetService("StarterGui"):SetCore("ChatActive", false)
				end)
				if ok then
					break
				end
				task.wait(0.5)
			end
		end)
	end
end

Ui.Theme = {
	bg = Color3.fromRGB(37, 29, 23),
	panel = Color3.fromRGB(57, 43, 31),
	panel2 = Color3.fromRGB(74, 57, 41),
	accent = Color3.fromRGB(204, 171, 105),
	accent2 = Color3.fromRGB(121, 143, 108),
	good = Color3.fromRGB(90, 200, 120),
	bad = Color3.fromRGB(230, 90, 90),
	text = Color3.fromRGB(242, 229, 199),
	subtext = Color3.fromRGB(193, 175, 146),
	font = Enum.Font.GothamMedium,
	bold = Enum.Font.GothamBold,
}

local T = Ui.Theme

function Ui.isTouch(): boolean
	return InputMode.get() == "touch"
end

function Ui.isGamepad(): boolean
	return InputMode.get() == "gamepad"
end

-- 入力機器を替えても、スマホの寸法/配置はスマホのままにする。
function Ui.layoutTouch(): boolean
	local input = game:GetService("UserInputService")
	return Ui.isTouch() or (input.TouchEnabled and (not input.KeyboardEnabled or Ui.viewportSize(workspace.CurrentCamera :: Camera).Y <= 600))
end

Ui.modal = Navigation.modal
Ui.inputBlocked = Navigation.blocked

function Ui.playerGui(): PlayerGui
	return Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
end

function Ui.screen(name: string, order: number?): ScreenGui
	local existing = Ui.playerGui():FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
	local g = Instance.new("ScreenGui")
	g.Name = name
	g.ResetOnSpawn = false
	g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	g.DisplayOrder = order or 0
	g.AutoLocalize = false -- 文字は Locale で翻訳済み（Roblox の自動翻訳を重ねない）
	g.Parent = Ui.playerGui()
	-- Scale text, not the full-screen overlay: scaling Shade moves its centre
	-- outside the viewport and also makes modal hit targets disagree with layout.
	local function refreshText(child: Instance)
		if not (child:IsA("TextLabel") or child:IsA("TextButton") or child:IsA("TextBox")) then
			return
		end
		local textObject = child :: any
		local stored = child:GetAttribute("ControllerBaseTextSize")
		local original: number = if typeof(stored) == "number" then stored else textObject.TextSize
		if typeof(stored) ~= "number" then
			child:SetAttribute("ControllerBaseTextSize", original)
		end
		local compact = g.Name == "ControllerGuide"
		textObject.TextSize = if Ui.isGamepad() and not compact then math.max(22, math.floor(original * 1.65 + 0.5)) else original
		-- The default one-line label needs room for the larger glyphs too.
		local baseHeight = child:GetAttribute("ControllerBaseLabelHeight")
		local size = textObject.Size
		if not compact and child:IsA("TextLabel") and size.Y.Scale == 0 and (size.Y.Offset == 22 or typeof(baseHeight) == "number") then
			local height: number = if typeof(baseHeight) == "number" then baseHeight else size.Y.Offset
			child:SetAttribute("ControllerBaseLabelHeight", height)
			textObject.Size =
				UDim2.new(size.X.Scale, size.X.Offset, 0, if Ui.isGamepad() then math.max(height, math.ceil(textObject.TextSize * 1.25)) else height)
		end
		local limit = child:FindFirstChildOfClass("UITextSizeConstraint")
		if limit and not compact then
			local base = limit:GetAttribute("ControllerBaseMax")
			local maxSize: number = if typeof(base) == "number" then base else limit.MaxTextSize
			limit:SetAttribute("ControllerBaseMax", maxSize)
			limit.MaxTextSize = if Ui.isGamepad() then math.max(22, math.floor(maxSize * 1.65)) else maxSize
		end
	end
	local function refreshScale()
		local ok, children = pcall(function()
			return g:GetDescendants()
		end)
		if not ok then
			return
		end
		for _, child in children do
			refreshText(child)
		end
	end
	g.DescendantAdded:Connect(function(child)
		refreshText(child)
		if child:IsA("UITextSizeConstraint") and child.Parent then
			refreshText(child.Parent)
		end
	end)
	local inputConnection = InputMode.Changed:Connect(refreshScale)
	g.Destroying:Connect(function()
		inputConnection:Disconnect()
	end)
	return g
end

-- 画面の一番上の帯（Roblox のメニューボタンが並ぶ行）に置く画面。左右の Roblox のボタンを避けた範囲に収まる
-- （2026-10-08 ユーザー指示：ステータス・残り時間を画面の上部へ）
function Ui.topbarScreen(name: string, order: number?): ScreenGui
	local g = Ui.screen(name, order)
	pcall(function()
		g.ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets
	end)
	-- 11/19 ユーザー実機：出撃直後は上の帯の高さがまだ決まらず、画面全体が帯とみなされて
	-- 帯の中央にそろえた地図・残り時間などが画面の中ほどに出た。帯の高さが決まるまで隠す。
	-- （ゲーム機は帯の画面を別の安全領域に替えるので対象外。大きさが読めない環境では何もしない）
	-- 隠すのは最初だけ。帯の高さが一度決まったら見張りをやめ、ほかの処理の表示切り替えには触れない。
	local hidden = false
	local connections: { RBXScriptConnection } = {}
	local function guard(force: boolean?)
		pcall(function()
			local height = g.AbsoluteSize.Y
			if height <= 0 and not force then
				return -- まだ並べていない（大きさ0）。決まるまで待つ。
			end
			local settled = force == true or g.ScreenInsets ~= Enum.ScreenInsets.TopbarSafeInsets or GuiService:IsTenFootInterface() or height <= 120
			if not settled then
				if not hidden and g.Enabled then
					hidden = true
					g.Enabled = false
				end
				return
			end
			if hidden then
				hidden = false
				g.Enabled = true
			end
			for _, connection in connections do
				connection:Disconnect()
			end
			table.clear(connections)
		end)
	end
	pcall(function()
		table.insert(
			connections,
			g:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
				guard()
			end)
		)
		table.insert(
			connections,
			g:GetPropertyChangedSignal("ScreenInsets"):Connect(function()
				guard()
			end)
		)
	end)
	guard()
	-- 10秒たっても帯の高さが決まらない端末では、隠したままにせず元に戻す。
	task.delay(10, function()
		if #connections > 0 then
			guard(true)
		end
	end)
	return g
end

function Ui.corner(inst: Instance, radius: number?): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = inst
	return c
end

function Ui.stroke(inst: Instance, color: Color3?, thickness: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color or Color3.fromRGB(0, 0, 0)
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = inst
	return s
end

function Ui.padding(inst: Instance, px: number)
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.Parent = inst
end

function Ui.list(inst: Instance, gap: number?, horizontal: boolean?): UIListLayout
	local l = Instance.new("UIListLayout")
	l.Padding = UDim.new(0, gap or 6)
	l.FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Parent = inst
	return l
end

function Ui.frame(parent: Instance, props: { [string]: any }?): Frame
	local f = Instance.new("Frame")
	f.BackgroundColor3 = T.panel
	f.BorderSizePixel = 0
	local given: { [string]: any } = props or {}
	for k, v in given do
		(f :: any)[k] = v
	end
	f.Parent = parent
	return f
end

function Ui.text(parent: Instance, text: string, props: { [string]: any }?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = T.font
	l.TextColor3 = T.text
	l.TextSize = 16
	l.Text = text
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = UDim2.new(1, 0, 0, 22)
	local given: { [string]: any } = props or {}
	for k, v in given do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

function Ui.button(parent: Instance, text: string, onClick: () -> (), props: { [string]: any }?): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = T.panel2
	b.AutoButtonColor = true
	b.Font = T.bold
	b.TextColor3 = T.text
	b.TextSize = 16
	b.Text = text
	b.Size = UDim2.new(1, 0, 0, 40)
	b.BorderSizePixel = 0
	b.Selectable = true
	local given: { [string]: any } = props or {}
	for k, v in given do
		(b :: any)[k] = v
	end
	Ui.corner(b, 8)
	b.Parent = parent
	b.Activated:Connect(onClick)
	return b
end

function Ui.scroll(parent: Instance, props: { [string]: any }?): ScrollingFrame
	local s = Instance.new("ScrollingFrame")
	s.BackgroundTransparency = 1
	s.BorderSizePixel = 0
	s.ScrollBarThickness = 6
	s.AutomaticCanvasSize = Enum.AutomaticSize.Y
	s.CanvasSize = UDim2.new()
	s.Size = UDim2.fromScale(1, 1)
	local given: { [string]: any } = props or {}
	for k, v in given do
		(s :: any)[k] = v
	end
	s.Parent = parent
	return s
end

function Ui.clear(inst: Instance)
	for _, c in inst:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") and not c:IsA("UIGridLayout") and not c:IsA("UICorner") then
			c:Destroy()
		end
	end
end

-- 開いている窓の閉じる関数（画面ごと）。別の窓を開くときに前の窓をきちんと閉じるため
local openPanels: { [ScreenGui]: { () -> () } } = {}

-- D-9（11/4 3者合意）：標準チャット欄（CoreGui）は窓より手前に描かれ、掲示板の「出撃する」などを隠す。
-- 中央の窓を開いている間だけ閉じ、最後の窓を閉じたら開く前の状態へ1回だけ戻す。チャット欄の大きさは変えない。
local chatHolds = 0
local chatWasActive = false
function Ui.holdChat(): () -> ()
	chatHolds += 1
	if chatHolds == 1 then
		local ok, active = pcall(function()
			return game:GetService("StarterGui"):GetCore("ChatActive")
		end)
		chatWasActive = ok and active == true
		pcall(function()
			game:GetService("StarterGui"):SetCore("ChatActive", false)
		end)
	end
	local released = false
	return function()
		if released then
			return
		end
		released = true
		chatHolds -= 1
		if chatHolds == 0 and chatWasActive then
			chatWasActive = false
			pcall(function()
				game:GetService("StarterGui"):SetCore("ChatActive", true)
			end)
		end
	end
end
function Ui.chatHoldCount(): number
	return chatHolds
end

-- screen で開いている窓をすべて閉じる（それぞれの onClose も呼ぶ）
function Ui.closePanels(screen: ScreenGui)
	local list = openPanels[screen]
	openPanels[screen] = nil
	if list then
		for _, close in list do
			close()
		end
	end
end

-- 画面の中央に出す窓。戻り値：窓、中身を入れる枠、閉じる関数
function Ui.panel(screen: ScreenGui, title: string, onClose: (() -> ())?, closable: boolean?): (Frame, Frame, () -> ())
	local shade = Instance.new("TextButton")
	shade.Name = "Shade"
	shade.Text = ""
	shade.AutoButtonColor = false
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BackgroundTransparency = 0.45
	shade.Size = UDim2.fromScale(1, 1)
	shade.ZIndex = 10
	shade.Selectable = false
	shade.Parent = screen
	local releaseChat = Ui.holdChat()
	-- 閉じる関数を通らずに消された場合（画面ごと消えたなど）も、チャット欄を戻す
	shade.Destroying:Connect(releaseChat)
	local win = Ui.frame(shade, {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		-- ScreenGuiの安全領域内で中央に置く。上端の余白を二重に差し引かない。
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.94, 0, 0.88, 0),
		BackgroundColor3 = T.bg,
		ZIndex = 11,
	})
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = if Ui.isGamepad() then Vector2.new(960, 760) else Vector2.new(720, 640)
	local alive = true
	local sizeConnection = InputMode.Changed:Connect(function()
		if not alive then
			return
		end
		pcall(function()
			limit.MaxSize = if Ui.isGamepad() then Vector2.new(960, 760) else Vector2.new(720, 640)
		end)
	end)
	win.Destroying:Connect(function()
		alive = false
		sizeConnection:Disconnect()
	end)
	limit.Parent = win
	Ui.corner(win, 12)
	Ui.stroke(win, T.accent, 2)
	local grain = Instance.new("UIGradient")
	grain.Color = ColorSequence.new(Color3.fromRGB(255, 246, 224), Color3.fromRGB(170, 155, 132))
	grain.Rotation = 90
	grain.Parent = win
	local header = Ui.frame(win, { Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = T.panel, ZIndex = 11 })
	Ui.corner(header, 12)
	-- 古い木枠と真鍮の縁取り。装飾は入力を取らず、本文の余白を保つ。
	Ui.frame(header, {
		Name = "BrassRule",
		Position = UDim2.new(0, 14, 1, -2),
		Size = UDim2.new(1, -28, 0, 1),
		BackgroundColor3 = T.accent,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ZIndex = 12,
	})
	Ui.text(header, title, {
		Name = "PanelTitle",
		Font = T.bold,
		TextSize = 20,
		Position = UDim2.new(0, 14, 0, 0),
		Size = UDim2.new(1, -70, 1, 0),
		ZIndex = 12,
	})
	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		local panels = openPanels[screen]
		local index = if panels then table.find(panels, close) else nil
		if panels and index then
			table.remove(panels, index)
		end
		local selected = GuiService.SelectedObject
		if selected then
			local ok, inside = pcall(function()
				return selected:IsDescendantOf(shade)
			end)
			if not ok or inside then
				GuiService.SelectedObject = nil
			end
		end
		shade:Destroy()
		releaseChat()
		if onClose then
			onClose()
		end
	end
	openPanels[screen] = openPanels[screen] or {}
	table.insert(openPanels[screen], close)
	if closable ~= false then
		Ui.button(header, "×", close, {
			Name = "PanelClose",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -6, 0.5, 0),
			Size = UDim2.new(0, 40, 0, 36),
			BackgroundColor3 = T.bad,
			ZIndex = 12,
		})
	end
	local body = Ui.frame(win, {
		Name = "Body",
		Position = UDim2.new(0, 10, 0, 52),
		Size = UDim2.new(1, -20, 1, -62),
		BackgroundTransparency = 1,
		ZIndex = 11,
	})
	Navigation.modal(win, if closable ~= false then close else nil)
	return win, body, close
end

-- 右上のお知らせ
local toastGui: ScreenGui? = nil
local toastHolder: Frame? = nil

-- 表の中身の「指紋」（JSON）。描き直すかどうかの判定に使う。作れなければ毎回違う値
function Ui.signature(value: any): string
	local ok, encoded = pcall(function()
		return game:GetService("HttpService"):JSONEncode(value)
	end)
	return if ok then encoded else tostring(os.clock())
end

-- 画面の中身を、関係する情報（signature）が変わったときだけ描き直す関数を返す。
-- 描き直してもスクロール位置は保つ（中身を作り直すと Roblox は先頭に戻してしまうため）
function Ui.refresher(list: GuiObject, signature: () -> string, render: () -> ()): () -> ()
	local last: string? = nil
	return function()
		local sig = signature()
		if sig == last then
			return
		end
		last = sig
		local scrolling = if list:IsA("ScrollingFrame") then list :: ScrollingFrame else nil
		local pos = if scrolling then scrolling.CanvasPosition else Vector2.zero
		render()
		if scrolling then
			scrolling.CanvasPosition = pos
		end
		task.defer(function()
			if scrolling and scrolling.Parent then
				scrolling.CanvasPosition = pos
			end
		end)
	end
end

-- はい／いいえの確認（最前面）。message は文字かサーバーのメッセージ。はいなら onYes を呼ぶ
function Ui.confirm(message: any, yesKey: string, noKey: string, onYes: () -> ())
	local text = if typeof(message) == "string" and not Locale.has(message) then message else Locale.msg(message)
	local gui = Ui.screen("Confirm", 60)
	local shade = Instance.new("TextButton")
	shade.Name = "ConfirmShade"
	shade.Text = ""
	shade.AutoButtonColor = false
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	shade.BackgroundTransparency = 0.45
	shade.Size = UDim2.fromScale(1, 1)
	shade.Selectable = false
	shade.Parent = gui
	local releaseChat = Ui.holdChat() -- D-9：確認の間も標準チャット欄を閉じる
	shade.Destroying:Connect(releaseChat)
	local box = Ui.frame(shade, {
		Name = "ConfirmBox",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(380, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = T.bg,
	})
	Ui.corner(box, 12)
	Ui.stroke(box, T.accent, 2)
	Ui.padding(box, 14)
	Ui.list(box, 10)
	Ui.text(box, text, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 16, TextWrapped = true, LayoutOrder = 1 })
	local row = Ui.frame(box, { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = 2 })
	local function close()
		releaseChat()
		gui:Destroy()
	end
	Ui.button(row, Locale.t(noKey), close, { Name = "ConfirmNo", Size = UDim2.new(0.48, 0, 1, 0), BackgroundColor3 = T.panel2 })
	Ui.button(row, Locale.t(yesKey), function()
		close()
		onYes()
	end, {
		Name = "ConfirmYes",
		Position = UDim2.new(0.52, 0, 0, 0),
		Size = UDim2.new(0.48, 0, 1, 0),
		BackgroundColor3 = T.accent,
		TextColor3 = Color3.new(0, 0, 0),
	})
	Navigation.modal(box, close)
end

-- text は文字、またはサーバーからのメッセージ（キーか { key, args }）
function Ui.toast(message: any, kind: string?)
	local text = if typeof(message) == "string" and not Locale.has(message) then message else Locale.msg(message)
	if not toastGui or not toastGui.Parent then
		toastGui = Ui.screen("Toasts", 50)
		local holder = Ui.frame(toastGui :: ScreenGui, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 70),
			Size = UDim2.new(0.9, 0, 0, 200),
			BackgroundTransparency = 1,
		})
		local l = Ui.list(holder, 4)
		l.HorizontalAlignment = Enum.HorizontalAlignment.Center
		toastHolder = holder
	end
	-- 種類：error（赤）/ good（緑）/ warning（橙：敵になる・注意など）/ それ以外（info など。灰）
	local color = if kind == "error" then T.bad elseif kind == "good" then T.good elseif kind == "warning" then Color3.fromRGB(196, 120, 30) else T.panel2
	local f = Ui.frame(toastHolder :: Frame, {
		Size = UDim2.new(0, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = color,
		BackgroundTransparency = 0.1,
	})
	Ui.corner(f, 8)
	Ui.padding(f, 8)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(520, 200)
	limit.Parent = f
	Ui.text(f, text, {
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.new(0, 0, 0, 0),
		TextSize = 16,
		Font = T.bold,
	})
	task.delay(4, function()
		if f.Parent then
			TweenService:Create(f, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
			task.wait(0.4)
			f:Destroy()
		end
	end)
end

-- 画面上の点が指す地面の位置（高さ height の水平面）
function Ui.screenToGround(pos: Vector2, height: number): Vector3?
	local camera = workspace.CurrentCamera
	local ray = camera:ViewportPointToRay(pos.X, pos.Y)
	if math.abs(ray.Direction.Y) < 1e-4 then
		return nil
	end
	local t = (height - ray.Origin.Y) / ray.Direction.Y
	if t < 0 then
		return nil
	end
	return ray.Origin + ray.Direction * t
end

function Ui.rgb(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

function Ui.formatTime(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

return Ui
