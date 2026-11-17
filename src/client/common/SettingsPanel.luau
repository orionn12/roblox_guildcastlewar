--!strict
-- 設定の画面（設計書 11.8 U-1 の仮決定）：カメラの距離・技ボタンの大きさ・効果音・言語。ロビーと戦場の両方で使う。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Settings = require(Shared.Settings)
local Ui = require(script.Parent.Ui)
local ClientSettings = require(script.Parent.ClientSettings)

local SettingsPanel = {}

local T = Ui.Theme
local L = Locale.t

function SettingsPanel.open(screen: ScreenGui)
	local conn: RBXScriptConnection? = nil
	local win, body = Ui.panel(screen, L("settings.title"), function()
		if conn then
			conn:Disconnect()
		end
	end)
	local titleLabel = win:FindFirstChild("PanelTitle", true) :: TextLabel?
	local list = Ui.scroll(body)
	Ui.list(list, 8)

	local function render()
		Ui.clear(list)
		if titleLabel then
			titleLabel.Text = L("settings.title")
		end
		local s = ClientSettings.get()
		if workspace:FindFirstChild("Lobby") and game:GetService("Players").LocalPlayer:GetAttribute("StudioBattle") ~= true then
			Ui.button(list, L("settings.quickPhrases"), function()
				require(script.Parent.QuickPhrasePanel).open(screen)
			end, { Name = "SettingsQuickPhrases", LayoutOrder = 997 })
		end
		local invite = require(script.Parent.FriendInviteClient)
		if invite.isAvailable() then
			Ui.button(list, L("friend.invite"), invite.open, { Name = "SettingsInvite", LayoutOrder = 999 })
		end
		Ui.button(list, L("ops.feedback"), function()
			require(script.Parent.OperationsPanel).feedback(screen)
		end, { Name = "SettingsFeedback", LayoutOrder = 1000 })
		Ui.button(list, L("profile.myMessage"), function()
			require(script.Parent.ProfileMessagePanel).open(screen)
		end, { Name = "SettingsProfileMessage", LayoutOrder = 998 })
		local order = 0
		local function stepper(name: string, value: string)
			order += 1
			local row = Ui.frame(list, { Size = UDim2.new(1, -8, 0, 44), BackgroundTransparency = 1, LayoutOrder = order })
			Ui.text(row, L("settings." .. name), { Size = UDim2.new(0.45, 0, 1, 0), TextSize = 16 })
			Ui.button(row, "−", function()
				ClientSettings.save(Settings.stepped(ClientSettings.get(), name, -1))
			end, { Name = name .. "Down", Position = UDim2.new(0.45, 0, 0, 2), Size = UDim2.fromOffset(40, 40), TextSize = 22 })
			Ui.text(row, value, {
				Name = name .. "Value",
				Position = UDim2.new(0.45, 44, 0, 0),
				Size = UDim2.new(0, 90, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Center,
				Font = T.bold,
				TextSize = 16,
			})
			Ui.button(row, "+", function()
				ClientSettings.save(Settings.stepped(ClientSettings.get(), name, 1))
			end, { Name = name .. "Up", Position = UDim2.new(0.45, 138, 0, 2), Size = UDim2.fromOffset(40, 40), TextSize = 22 })
		end
		local function percent(v: number): string
			return `{math.floor(v * 100 + 0.5)}%`
		end
		stepper("buttonScale", percent(s.buttonScale))
		stepper("volume", if s.volume <= 0 then L("settings.mute") else percent(s.volume))
		stepper("music", if s.music <= 0 then L("settings.mute") else percent(s.music))
		order += 1
		Ui.button(list, L("settings.postEffects") .. ": " .. L(if s.postEffects then "settings.on" else "settings.off"), function()
			local copy = table.clone(ClientSettings.get())
			copy.postEffects = not copy.postEffects
			ClientSettings.save(copy)
		end, { Name = "PostEffectsToggle", LayoutOrder = order, BackgroundColor3 = if s.postEffects then T.accent2 else T.panel2 })
		order += 1
		Ui.button(list, L("settings.routeGuide") .. ": " .. L(if s.routeGuide then "settings.on" else "settings.off"), function()
			local copy = table.clone(ClientSettings.get())
			copy.routeGuide = not copy.routeGuide
			ClientSettings.save(copy)
		end, { Name = "RouteGuideToggle", LayoutOrder = order, BackgroundColor3 = if s.routeGuide then T.accent2 else T.panel2 })

		order += 1
		local row = Ui.frame(list, { Size = UDim2.new(1, -8, 0, 44), BackgroundTransparency = 1, LayoutOrder = order })
		Ui.text(row, L("settings.language"), { Size = UDim2.new(0.45, 0, 1, 0), TextSize = 16 })
		for i, lang in Settings.Languages do
			Ui.button(row, L("settings.lang." .. lang), function()
				local copy = table.clone(ClientSettings.get())
				copy.language = lang
				ClientSettings.save(copy)
			end, {
				Name = "Lang_" .. lang,
				Position = UDim2.new(0.45, (i - 1) * 92, 0, 2),
				Size = UDim2.fromOffset(86, 40),
				TextSize = 14,
				BackgroundColor3 = if s.language == lang then T.accent else T.panel2,
				TextColor3 = if s.language == lang then Color3.new(0, 0, 0) else T.text,
			})
		end
		order += 1
		Ui.text(list, L("settings.note"), {
			TextSize = 13,
			TextColor3 = T.subtext,
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
		})
		require(script.Parent.VoiceClient).buttons(list, order + 1)
	end
	render()
	conn = ClientSettings.Changed:Connect(render)
end

-- 画面の隅に置く ⚙ ボタン
function SettingsPanel.button(screen: ScreenGui, parent: Instance, props: { [string]: any }): TextButton
	local b = Ui.button(parent, "", function()
		Ui.closePanels(screen)
		SettingsPanel.open(screen)
	end, props)
	b.Name = "SettingsButton"
	local icon = require(script.Parent.Illustration).add(b, "settings")
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.fromScale(0.8, 0.8)
	return b
end

return SettingsPanel
