--!strict
-- 定型文チャット（設計書 11.8 U-7 の仮決定）。
-- 💬 ボタン（PC は T キー）で定型文の一覧を開き、押すと味方にだけ届く。
-- 受け取った側は告知欄に 1 行出し、送った人の頭上に 3 秒だけ吹き出しを出す（文言は受け取った側の言語）。

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))
local Hud = require(script.Parent.Hud)
local ClientCommon = game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon")
local Controls = require(ClientCommon.Controls)
local ClientSettings = require(ClientCommon.ClientSettings)
local SettingsPanel = require(ClientCommon.SettingsPanel)
local Fx = require(ClientCommon.Fx)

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

local function send(index: number)
	Net.event("QuickChat"):FireServer(index)
	closeMenu()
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
	for i, key in phrases do
		local col = (i - 1) % cols
		local row = math.floor((i - 1) / cols)
		Ui.button(m, L("quick." .. key), function()
			send(i)
		end, {
			Name = "Quick" .. i,
			Position = UDim2.fromOffset(gap + col * (w + gap), gap + row * (h + gap)),
			Size = UDim2.fromOffset(w, h),
			TextSize = 14,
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

local function bubble(userId: number, text: string)
	local sender = Players:GetPlayerByUserId(userId)
	local character = sender and sender.Character
	local head = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
	if not character or not head then
		return
	end
	local old = character:FindFirstChild("QuickBubble")
	if old then
		old:Destroy()
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "QuickBubble"
	bb.Adornee = head :: BasePart
	bb.Size = UDim2.fromOffset(140, 30)
	bb.StudsOffset = Vector3.new(0, 1.2, 0)
	bb.SizeOffset = Vector2.new(0, 4.4) -- 札（約90ピクセル上まで）のさらに上
	bb.MaxDistance = 120
	bb.AlwaysOnTop = true
	local label = Ui.text(bb, text, {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0.15,
		BackgroundColor3 = Color3.new(1, 1, 1),
		TextColor3 = Color3.new(0, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		Font = T.bold,
	})
	Ui.corner(label, 8)
	bb.Parent = character
	task.delay(Config.Communication.QuickBubbleSeconds, function()
		if bb.Parent then
			bb:Destroy()
		end
	end)
end

function QuickChat.start()
	gui = Ui.screen("QuickChat", 4)
	local touch = Ui.isTouch()
	-- スマホ：技ボタン（右下 3 列）のすぐ左。PC：右下の隅
	toggle = Ui.button(gui, L("quick.button"), openMenu, {
		Name = "QuickChatButton",
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(48, 48),
		TextSize = 22,
	})
	Ui.corner(toggle, 24)
	-- 設定（⚙）は 💬 の上
	local gear = SettingsPanel.button(gui, gui, { AnchorPoint = Vector2.new(1, 1), Size = UDim2.fromOffset(48, 48), TextSize = 22 })
	Ui.corner(gear, 24)
	local function place()
		-- 技ボタンの左（PC も技ボタンは右下。2026-10-08）
		local x = -(Controls.touchClusterWidth() + 10)
		toggle.Position = UDim2.new(1, x, 1, if touch then -12 else -14)
		gear.Position = UDim2.new(1, x, 1, if touch then -66 else -68)
	end
	place()
	ClientSettings.Changed:Connect(place)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or Ui.inputBlocked() then
			return
		end
		if input.KeyCode == Enum.KeyCode.T or input.KeyCode == Enum.KeyCode.DPadDown then
			openMenu()
		end
	end)
	Net.event("QuickChat").OnClientEvent:Connect(function(d: { [string]: any })
		if typeof(d) ~= "table" or typeof(d.phrase) ~= "string" then
			return
		end
		local text = L("quick." .. d.phrase)
		Hud.addFeed(L("quick.line", { name = d.from, text = text }), T.accent)
		bubble(d.userId, text)
		Fx.play("rbxasset://sounds/electronicpingshort.wav", 0.6, 1.1)
	end)
end

return QuickChat
