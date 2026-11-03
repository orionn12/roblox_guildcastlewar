--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Common = script.Parent.Parent.Common
local Bridge = require(Common.MatchBridge)
local Travel = require(Common.Travel)
local Debug = {}
local AdminLayout = require(Shared.AdminLayout)

function Debug.start()
	local accountLimit = Net.rateLimiter(0.1, 1)
	Net.func("TestAccount").OnServerInvoke = function(player: Player, action: any, confirmation: any)
		if player.UserId ~= Config.TestAccountOwnerUserId or not accountLimit(player) or player:GetAttribute("StudioBattle") then
			return false
		end
		local root = if player.Character then player.Character:FindFirstChild("HumanoidRootPart") else nil
		if not root or not root:IsA("BasePart") or (root.Position - AdminLayout.Account).Magnitude > 20 then
			return false
		end
		if (action ~= "reset" and action ~= "grant") or confirmation ~= action .. ":self" then
			return false
		end
		local store = require(Common.PlayerStore)
		local ok = store.testAccount(player, action)
		if ok then
			require(script.Parent.LobbyPractice).refresh(player)
			Net.event("TestAccountReset"):FireClient(player, action)
		end
		return ok, store.isMemoryOnly()
	end
	local function mark(player: Player)
		player:SetAttribute("PrivateDebugAccess", table.find(Config.AdminUserIds, player.UserId) ~= nil)
	end
	Players.PlayerAdded:Connect(mark)
	for _, player in Players:GetPlayers() do
		mark(player)
	end
	local limit = Net.rateLimiter(0.1, 1)
	Net.func("PrivateDebug").OnServerInvoke = function(player: Player, team: any, bots: any)
		if not table.find(Config.AdminUserIds, player.UserId) or not limit(player) then
			return false
		end
		if (team ~= "TEST_A" and team ~= "TEST_B") or typeof(bots) ~= "number" or bots ~= bots or bots < 0 or bots > 24 or bots % 1 ~= 0 then
			return false
		end
		if RunService:IsStudio() then
			workspace:SetAttribute("PrivateDebugOwner", tostring(player.UserId))
			workspace:SetAttribute("PrivateDebugTeam", team)
			workspace:SetAttribute("PrivateDebugBots", bots)
			require(script.Parent.StudioPreview).start()
			return true
		end
		local ok, result = pcall(function()
			local shared = Bridge.getMatch("admin_shared_test")
			if
				shared
				and shared.debugServerId
				and shared.debugOwner
				and table.find(Config.AdminUserIds, shared.debugOwner)
				and os.time() - shared.createdAt < 3600
			then
				shared.members[tostring(player.UserId)] = team
				Bridge.setMatch(shared.debugServerId, shared)
				Bridge.setMatch("admin_shared_test", shared)
				return Travel.toBattle({ player }, shared.accessCode)
			end
			local code, id = TeleportService:ReserveServer(Config.BattlePlaceId)
			Bridge.setMatch(id, {
				matchId = "debug_" .. id,
				accessCode = code,
				seed = math.random(1, 2 ^ 30),
				createdAt = os.time(),
				flags = {},
				members = { [tostring(player.UserId)] = team },
				mercenaries = {},
				debugOwner = player.UserId,
				debugServerId = id,
				debugBots = bots,
			})
			local saved = Bridge.getMatch(id)
			if not saved or saved.debugOwner ~= player.UserId then
				return false
			end
			Bridge.setMatch("admin_shared_test", saved)
			return Travel.toBattle({ player }, code)
		end)
		return ok and result == true
	end
end

return Debug
