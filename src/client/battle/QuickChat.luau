--!strict
-- 定型文チャット（設計書 11.8 U-7 の仮決定）。
-- 💬 ボタン（PC は T キー）で定型文の一覧を開き、押すと味方にだけ届く。
-- 標準の味方チャットへ送り、通常と同じフィルター・配送・吹き出し表示を使う。

local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))
local ClientCommon = game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon")
local Controls = require(ClientCommon.Controls)
local ClientSettings = require(ClientCommon.ClientSettings)
local SettingsPanel = require(ClientCommon.SettingsPanel)

local Chat = game:GetService("TextChatService")
local Layout = require(ClientCommon.BattleHudLayout)
local QuickChat = {}

local T = Ui.Theme
local L = Locale.t

local gui: ScreenGui
local toggle: TextButton
local menu: Frame? = nil

local function closeMenu()
	if menu then
		menu:Destroy()
		menu = nil
	end
end

local lastSent = -math.huge
local sending = false
local function phraseText(index: number): string
	local custom = ClientSettings.get().quickPhrases[index]
	return if custom and custom ~= "" then custom else L("quick." .. Config.Communication.QuickPhrases[index])
end

local function send(index: number)
	closeMenu()
	local phrase = Config.Communication.QuickPhrases[index]
	if not phrase or sending or os.clock() - lastSent < Config.Communication.QuickChatCooldownSeconds then
		return
	end
	local channels = Chat:FindFirstChild("TextChannels")
	local channel: TextChannel? = nil
	for _, candidate in if channels then channels:GetChildren() else {} do
		if candidate:IsA("TextChannel") and candidate:GetAttribute("ChatDestination") == "team" then
			channel = candidate
			break
		end
	end
	if not channel then
		Ui.toast("common.network", "error")
		return
	end
	sending = true
	lastSent = os.clock()
	task.spawn(function()
		local ok, message = pcall(function()
			Chat.ChatInputBarConfiguration.TargetTextChannel = channel
			return channel:SendAsync(phraseText(index))
		end)
		sending = false
		if not ok or (message and message.Status ~= Enum.TextChatMessageStatus.Success and message.Status ~= Enum.TextChatMessageStatus.Sending) then
			Ui.toast("common.network", "error")
		end
	end)
end

local function openMenu()
	if menu then
		closeMenu()
		return
	end
	local phrases = Config.Communication.QuickPhrases
	local cols, w, h, gap = 2, 118, 36, 6
	local rows = math.ceil(#phrases / cols)
	local m = Ui.frame(gui, {
		Name = "QuickMenu",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(toggle.Position.X.Scale, toggle.Position.X.Offset, toggle.Position.Y.Scale, toggle.Position.Y.Offset - toggle.Size.Y.Offset - gap),
		Size = UDim2.fromOffset(cols * w + (cols + 1) * gap, rows * h + (rows + 1) * gap),
		BackgroundColor3 = T.bg,
		BackgroundTransparency = 0.1,
	})
	Ui.corner(m, 8)
	for i, _key in phrases do
		local col = (i - 1) % cols
		local row = math.floor((i - 1) / cols)
		Ui.button(m, phraseText(i), function()
			send(i)
		end, {
			Name = "Quick" .. i,
			Position = UDim2.fromOffset(gap + col * (w + gap), gap + row * (h + gap)),
			Size = UDim2.fromOffset(w, h),
			TextSize = 14,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
	end
	menu = m
	Ui.modal(m, closeMenu)
	-- 開きっぱなしにしない
	task.delay(6, function()
		if menu == m and not Ui.isGamepad() then
			closeMenu()
		end
	end)
end

function QuickChat.start()
	gui = Ui.screen("QuickChat", 4)
	-- スマホ：技ボタン（右下 3 列）のすぐ左。PC：右下の隅
	toggle = Ui.button(gui, L("quick.button"), openMenu, {
		Name = "QuickChatButton",
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(48, 48),
		TextSize = 22,
	})
	Ui.corner(toggle, 24)
	-- 設定は操作ガイドの左。両方とも同じ上部安全領域を使う。
	local settingsGui = Ui.topbarScreen("BattleSettings", 4)
	if Layout.isConsole() then
		settingsGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	end
	SettingsPanel.button(gui, settingsGui, {
		AnchorPoint = if Layout.isConsole() then Vector2.new(1, 0) else Vector2.new(1, 0.5),
		Position = Layout.settingsPosition(),
		Size = Layout.helpSize(),
		TextSize = 18,
	})
	local function place()
		-- 技ボタンの左（PC も技ボタンは右下。2026-10-08）
		local x = -(Controls.touchClusterWidth() + Config.Presentation.BattleUi.QuickChatGap)
		toggle.Position = UDim2.new(1, x, 1, if Ui.isTouch() then -12 else -14)
	end
	place()
	ClientSettings.Changed:Connect(place)
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(place)
	UserInputService.LastInputTypeChanged:Connect(place)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or Ui.inputBlocked() then
			return
		end
		if input.KeyCode == Enum.KeyCode.T or input.KeyCode == Enum.KeyCode.DPadDown then
			openMenu()
		end
	end)
end

return QuickChat
