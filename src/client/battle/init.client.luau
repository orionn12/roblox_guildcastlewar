--!strict
-- 戦場プレイスのクライアント起動。

local StarterGui = game:GetService("StarterGui")

local ClientCommon = game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon")
local Ui = require(ClientCommon.Ui)
local WorldLocalizer = require(ClientCommon.WorldLocalizer)
local Controls = require(ClientCommon.Controls)
local Fx = require(ClientCommon.Fx)
local CameraController = require(script.CameraController)
local Minimap = require(script.Minimap)
local Hud = require(script.Hud)
local GuildTags = require(script.GuildTags)
local QuickChat = require(script.QuickChat)
local ChatSetup = require(script.ChatSetup)
local SymbolPointer = require(script.SymbolPointer)

-- 既定のプレイヤー一覧・リセットボタンは使わない（チャットは残す）
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	StarterGui:SetCore("ResetButtonCallback", false)
end)

Ui.setupLanguage()
Ui.setupScreen()
require(ClientCommon.FriendInviteClient).start()
-- 戦場では右上に残り時間とミニマップがあるので、操作の案内は左下へ（右上だとミニマップに重なる）
do
	local guide = Ui.playerGui():FindFirstChild("ControllerGuide")
	local label = guide and guide:FindFirstChild("ControllerMenuHint") :: TextLabel?
	if label then
		label.AnchorPoint = Vector2.new(0, 1)
		label.Position = UDim2.new(0, 20, 1, -12)
		label.Size = UDim2.fromOffset(230, 100)
		label.TextXAlignment = Enum.TextXAlignment.Left
	end
end
require(ClientCommon.SeatControls).start()
WorldLocalizer.start()
require(ClientCommon.TravelScreen).start()
Fx.start()
CameraController.start()
require(ClientCommon.WorldEffects).start()
require(ClientCommon.WaterMotion).start()
require(ClientCommon.CrossChat).start()
require(ClientCommon.VoiceClient).start()
require(ClientCommon.GuildInviteClient).start()
require(ClientCommon.Music).start("battle")
Minimap.start()
Hud.start()
GuildTags.start()
require(ClientCommon.StealthView).start()
QuickChat.start()
ChatSetup.start()
SymbolPointer.start()
Controls.start()
require(script.DebugPanel).start()
