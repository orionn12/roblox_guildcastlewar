--!strict
-- プレイヤーの設定（設計書 11.8 U-1）をロビー・戦場の両方で扱う。
-- 保存は PlayerStore の settings。クライアントには Player の属性 "Settings"（JSON）で渡す。

local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Settings = require(Shared.Settings)
local PlayerStore = require(script.Parent.PlayerStore)

local SettingsService = {}
local lastPrivate: { [Player]: string } = setmetatable({}, { __mode = "k" }) :: any

local function publish(player: Player, data: PlayerStore.Data)
	player:SetAttribute("ProfileMessage", PlayerStore.publicProfile(player.UserId).message)
	local clean = Settings.sanitize(data.settings)
	local privateJson = HttpService:JSONEncode(clean.quickPhrases)
	if lastPrivate[player] ~= privateJson then
		lastPrivate[player] = privateJson
		Net.event("PrivateSettings"):FireClient(player, clean.quickPhrases)
	end
	local visible = table.clone(clean) :: any
	visible.quickPhrases = nil
	local json = HttpService:JSONEncode(visible)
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
	local readLimit = Net.rateLimiter(1, 4)
	Net.func("QuickPhraseSettings").OnServerInvoke = function(player: Player)
		local data = PlayerStore.get(player)
		if not readLimit(player) or not data then
			return nil
		end
		return Settings.sanitize(data.settings).quickPhrases
	end
	local messageLimit = Net.rateLimiter(0.2, 2)
	local editing: { [Player]: boolean } = {}
	Net.func("PlayerMessage").OnServerInvoke = function(player: Player, action: any, input: any)
		local current = PlayerStore.get(player)
		if not current then
			return { ok = false, key = "common.loading" }
		end
		if action == "get" then
			return { ok = true, text = PlayerStore.publicProfile(player.UserId).message }
		end
		if action ~= "set" or type(input) ~= "string" then
			return { ok = false, key = "common.invalid" }
		end
		if not messageLimit(player) or editing[player] then
			return { ok = false, key = "common.tooFast" }
		end
		local text = string.match(input, "^%s*(.-)%s*$") or ""
		local length = utf8.len(text)
		if not length or length > require(Shared.Config).ProfileMessageMaxLength or string.find(text, "[%c]") then
			return { ok = false, key = "profile.messageTooLong" }
		end
		editing[player] = true
		local filtered, result = true, ""
		if text ~= "" then
			filtered, result = require(script.Parent.TextFilter).forBroadcast(text, player.UserId, true)
		end
		local latest = PlayerStore.get(player)
		if not filtered or not latest or latest ~= current or not player.Parent then
			editing[player] = nil
			return { ok = false, key = if filtered then "common.loading" else result }
		end
		local old = PlayerStore.publicProfile(player.UserId).message
		local saved = PlayerStore.setMessage(player, result)
		editing[player] = nil
		return { ok = saved, text = if saved then result else old, key = if saved then "profile.messageSaved" else "common.network" }
	end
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
