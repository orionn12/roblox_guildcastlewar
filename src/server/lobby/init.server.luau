--!strict
-- ロビープレイスのサーバー起動。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Locale = require(Shared.Locale)
Net.setup() -- make remotes available before slow module/API startup

local Common = game:GetService("ServerScriptService"):WaitForChild("Common")
require(Common.OperationsService).start()
require(script.AdminRoom).start()
require(Common.SeatService).start()
local PlayerStore = require(Common.PlayerStore)
local Travel = require(Common.Travel)
local SettingsService = require(Common.SettingsService)

local LobbyWorld = require(script.LobbyWorld)
local LobbyService = require(script.LobbyService)
local Matchmaker = require(script.Matchmaker)
local Monetization = require(script.Monetization)
local LobbyPractice = require(script.LobbyPractice)
local AdminCommands = require(script.AdminCommands)
local RoomService = require(script.RoomService)

Net.setup()
require(Common.VoiceService).start(true) -- ロビーは、いまいる場所の全員と話せる（4.7）
-- ロビーの部屋の中の会話を部屋の外へ漏らさない（#174）
require(script.LobbyZones).start()
-- ロビーの予約サーバーは「ルーム」（設計書 4.13）。広場の代わりにルームの建物を建てる
local PostLobby = require(Common.PostMatchLobby)
local postLobby = PostLobby.detect()
local room = if postLobby then nil else RoomService.detect()
if not room and not postLobby then
	postLobby = PostLobby.detect(3)
end
local lobbyRoot = if room then LobbyWorld.buildRoom(room) else LobbyWorld.build()
if postLobby then
	LobbyWorld.setFlagRooms(postLobby.teams)
end
PlayerStore.start()
require(Common.Communication).start(true) -- ロビーは全体・ギルドの2つ（4.7）
PostLobby.start()
require(Common.GuildInvite).start(function(player, guildId)
	LobbyService.pushProfile(player)
	if guildId then
		LobbyService.pushGuildMembers(guildId)
	end
end)
Travel.start()
-- 保存済み名簿を取得できなかった予約ロビーは、一般ロビーとして開放しない。
if not room and not postLobby and not game:GetService("RunService"):IsStudio() and game.PrivateServerId ~= "" then
	local function leaveUnknownReservation(player: Player)
		if not Travel.toLobby({ player }) then
			player:Kick(Locale.t("kick.reservedLobbyUnavailable", nil, Locale.fromLocaleId(player.LocaleId)))
		end
	end
	game:GetService("Players").PlayerAdded:Connect(leaveUnknownReservation)
	for _, player in game:GetService("Players"):GetPlayers() do
		task.spawn(leaveUnknownReservation, player)
	end
end
SettingsService.start()
require(Common.ProfileMirror).start()
require(Common.GuildPresence).start(PlayerStore.get, PlayerStore.Changed) -- ギルドの一覧の在席と最後のログイン（#374）
Monetization.start()
Matchmaker.start()
LobbyService.start()
require(Common.FriendService).start(function(player)
	Matchmaker.leaveFlag(player)
end)
require(Common.Statistics).start()
if not room then
	LobbyPractice.start(lobbyRoot)
end
AdminCommands.start()
RoomService.start()
require(script.PrivateDebug).start()

require(Common.EquipmentService).start(function(player)
	if not player:GetAttribute("StudioBattle") then
		return true
	end
	local preview = game:GetService("ServerScriptService"):FindFirstChild("BattlePreview")
	return preview ~= nil and require(preview.MatchService).getPhase() == "rooms"
end)
