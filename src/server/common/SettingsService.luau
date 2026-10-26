--!strict
-- プレイヤーの設定（設計書 11.8 U-1）をロビー・戦場の両方で扱う。
-- 保存は PlayerStore の settings。クライアントには Player の属性 "Settings"（JSON）で渡す。

local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Settings = require(Shared.Settings)
local PlayerStore = require(script.Parent.PlayerStore)

local SettingsService = {}

local function publish(player: Player, data: PlayerStore.Data)
	local json = HttpService:JSONEncode(Settings.sanitize(data.settings))
	if player:GetAttribute("Settings") ~= json then
		player:SetAttribute("Settings", json)
	end
end

-- スマホの移動は「ぷにコン」式（指を置いた場所にスティックが出て、指についてくる。Roblox の DynamicThumbstick）
-- StarterPlayer の設定（project.json）と同じ。古い保存の場所や Studio の同期で設定が残らなくても、ここで必ずそろえる
local function setMovementMode(player: Player)
	pcall(function()
		player.DevTouchMovementMode = Enum.DevTouchMovementMode.DynamicThumbstick
	end)
end

function SettingsService.start()
	game:GetService("Players").PlayerAdded:Connect(setMovementMode)
	for _, p in game:GetService("Players"):GetPlayers() do
		setMovementMode(p)
	end
	PlayerStore.Changed:Connect(function(player: Player, data: PlayerStore.Data)
		publish(player, data)
	end)
	local limiter = Net.rateLimiter(2, 4)
	Net.event("SaveSettings").OnServerEvent:Connect(function(player: Player, input: any)
		if not limiter(player) or not PlayerStore.get(player) then
			return
		end
		local clean = Settings.sanitize(input)
		PlayerStore.update(player, function(d)
			d.settings = clean
		end)
	end)
end

return SettingsService
