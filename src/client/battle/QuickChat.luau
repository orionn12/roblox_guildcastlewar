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
	local function placeSettings()
		button.Position = Layout.settingsPosition()
		button.Size = Layout.helpSize()
	end
	Layout.Changed:Connect(placeSettings)
	-- Studio and the client can start with a small viewport before the map
	-- width changes. Follow the same resize signal as Hud's status and help.
	local view = workspace.CurrentCamera
	if view then
		view:GetPropertyChangedSignal("ViewportSize"):Connect(placeSettings)
	end
	placeSettings()
end
return QuickChat
