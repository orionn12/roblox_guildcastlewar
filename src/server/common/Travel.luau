--!strict
-- ロビー ⇔ 戦場のテレポート。送る前にデータを保存してロックを外す。

local TeleportService = game:GetService("TeleportService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local PlayerStore = require(script.Parent.PlayerStore)

local Travel = {}
local failure = Instance.new("BindableEvent")
Travel.Failed = failure.Event
local Net = require(Shared.Net)

local function reportFailure(player: Player, placeId: number)
	if player.Parent then
		Net.event("TravelScreen"):FireClient(player, false)
		Net.event("Notify"):FireClient(player, { key = "battle.teleportFailed" }, "error")
		failure:Fire(player, placeId)
	end
end

local retries: { [Player]: number } = {}
local departing: { [Player]: boolean } = {}

local function restore(player: Player)
	if departing[player] and player.Parent and not PlayerStore.get(player) then
		PlayerStore.load(player)
	end
	departing[player] = nil
end

local function send(players: { Player }, placeId: number, options: TeleportOptions?, isRetry: boolean?)
	if not isRetry then
		-- 新しく送るときは、やり直しの回数を数え直す（#83：前の失敗の回数を持ち越さない）
		for _, p in players do
			retries[p] = nil
		end
	end
	if placeId == 0 or RunService:IsStudio() then
		warn("[Travel] Studio または PlaceId 未設定のためテレポートしません:", placeId)
		return false
	end
	for _, p in players do
		if departing[p] then
			return false
		end
	end
	for _, p in players do
		departing[p] = true
		Net.event("TravelScreen"):FireClient(p, true, placeId)
	end
	for _, p in players do
		if not PlayerStore.release(p) then
			for _, released in players do
				restore(released)
				reportFailure(released, placeId)
			end
			return false
		end
	end
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(placeId, players, options)
	end)
	if not ok then
		warn("[Travel] テレポート失敗:", err)
		for _, p in players do
			restore(p)
			reportFailure(p, placeId)
		end
	end
	return ok
end

function Travel.toBattle(players: { Player }, accessCode: string): boolean
	local options = Instance.new("TeleportOptions")
	options.ReservedServerAccessCode = accessCode
	return send(players, Config.BattlePlaceId, options)
end

-- fromTest：管理者の部屋の専用テスト入口から行ったテストの試合から戻る（ロビーで管理者の部屋へ通す。2026-10-20 会社）
function Travel.toLobby(players: { Player }, fromTest: boolean?): boolean
	local options: TeleportOptions? = nil
	if fromTest then
		local made = Instance.new("TeleportOptions")
		made:SetTeleportData({ fromTest = true })
		options = made
	end
	return send(players, Config.LobbyPlaceId, options)
end

-- 予約サーバーなど、行き先を指定して送る（ルーム。設計書 4.13）
function Travel.toPlace(players: { Player }, placeId: number, options: TeleportOptions?): boolean
	return send(players, placeId, options)
end

-- 失敗したテレポートを 3 回までやり直す
function Travel.start()
	TeleportService.TeleportInitFailed:Connect(function(player, result, message, placeId, options)
		local n = (retries[player] or 0) + 1
		retries[player] = n
		warn("[Travel] テレポート失敗", player.Name, result, message)
		restore(player)
		if n <= 3 and result ~= Enum.TeleportResult.Unauthorized then
			task.wait(2 * n)
			if player.Parent then
				send({ player }, placeId, options, true)
			end
		else
			reportFailure(player, placeId)
			if placeId == Config.LobbyPlaceId and options and options.ReservedServerAccessCode ~= "" then
				send({ player }, Config.LobbyPlaceId, nil)
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		departing[player] = nil
		retries[player] = nil
	end)
end

return Travel
