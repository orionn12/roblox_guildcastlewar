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
-- 12/4ユーザー（#466）：Robloxの標準の体力のバー（ダメージを受けたとき右上に出る）も使わない。自分のHPは頭上のバーで見せる
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	StarterGui:SetCore("ResetButtonCallback", false)
end)

-- 保存した言語が届くまで最大6秒待ってから画面を作る（11/19 ユーザー実機）。
Ui.setupLanguage(6)
Ui.setupScreen()
require(ClientCommon.FriendInviteClient).start()
-- 操作の案内は Ui.setupScreen で左下に置く（右上は残り時間とミニマップ）。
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
require(script.DecoyTags).start() -- 12/1（#455）囮人形を兵士と見分ける札
QuickChat.start()
ChatSetup.start()
SymbolPointer.start()
require(script.SymbolShatter).start() -- 12/2（#459）象徴の破壊と再構築の演出
Controls.start()
require(script.DebugPanel).start()
