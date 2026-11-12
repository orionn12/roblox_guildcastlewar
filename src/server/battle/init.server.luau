--!strict
-- 戦場プレイスのサーバー起動。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
Net.setup() -- make remotes available before slow module/API startup

local Common = game:GetService("ServerScriptService"):WaitForChild("Common")
require(Common.OperationsService).start()
require(Common.SeatService).start()
local PlayerStore = require(Common.PlayerStore)
local Travel = require(Common.Travel)
local SettingsService = require(Common.SettingsService)

local MatchService = require(script.MatchService)
local PinService = require(script.PinService)
local BotService = require(script.BotService)
local DebugCommands = require(script.DebugCommands)

Net.setup()
require(Common.VoiceService).start()
PlayerStore.start()
require(Common.Communication).start()
require(Common.Monetization).start()
require(Common.GuildInvite).start()
Travel.start()
SettingsService.start()
require(Common.ProfileMirror).start()
require(Common.GuildPresence).start(PlayerStore.get, PlayerStore.Changed) -- ギルドの一覧の在席と最後のログイン（#374）
require(Common.GuardLog).start()
PinService.start()
MatchService.start()
require(Common.FriendService).start()
require(Common.Statistics).start()
require(Common.EquipmentService).start(function()
	return MatchService.getPhase() == "rooms"
end)
BotService.start()
DebugCommands.start()
