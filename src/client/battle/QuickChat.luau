--!strict
-- Battle-only settings; the shared chat row also serves the lobby.
local Common = game:GetService("ReplicatedStorage").ClientCommon
local Ui = require(Common.Ui)
local Layout = require(Common.BattleHudLayout)
local QuickChat = {}
function QuickChat.start()
	local gui = Ui.screen("BattleSettingsPanel", 8)
	local settingsGui = Ui.topbarScreen("BattleSettings", 4)
	if Layout.isConsole() then
		settingsGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	end
	local button = require(Common.SettingsPanel).button(gui, settingsGui, {
		AnchorPoint = if Layout.isConsole() then Vector2.new(1, 0) else Vector2.new(1, 0.5),
		Position = Layout.settingsPosition(),
		Size = Layout.helpSize(),
		TextSize = 18,
	})
	Layout.Changed:Connect(function()
		button.Position = Layout.settingsPosition()
		button.Size = Layout.helpSize()
	end)
end
return QuickChat
