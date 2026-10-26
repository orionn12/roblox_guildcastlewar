--!strict
local TeleportService = game:GetService("TeleportService")
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Bridge = require(script.Parent.MatchBridge)
local Travel = require(script.Parent.Travel)
local Next = {}
local busy: { [string]: boolean } = {}
function Next.go(player: Player, key: string, team: any, allowed: { [string]: boolean }): (boolean, string)
	if not allowed[tostring(player.UserId)] then
		return false, "common.invalid"
	end
	if Config.LobbyPlaceId == 0 or RunService:IsStudio() then
		return false, "notify.noTeleportInStudio"
	end
	if busy[key] then
		return false, "common.tooFast"
	end
	busy[key] = true
	local ok, r = pcall(function()
		local room = Bridge.getRoom(key)
		if not room then
			local code, psid = TeleportService:ReserveServer(Config.LobbyPlaceId)
			room = Bridge.claimRoom({
				kind = "party",
				key = key,
				accessCode = code,
				privateServerId = psid,
				createdAt = os.time(),
				allowed = table.clone(allowed),
				team = team,
			}, Bridge.PRIVATE_ROOM_TTL)
		end
		if not room or room.kind ~= "party" or not room.allowed or not room.allowed[tostring(player.UserId)] then
			return false
		end
		local registered = Bridge.roomInfo(room.privateServerId)
		if not registered or registered.key ~= key then
			return false
		end
		local options = Instance.new("TeleportOptions")
		options.ReservedServerAccessCode = room.accessCode
		return Travel.toPlace({ player }, Config.LobbyPlaceId, options)
	end)
	busy[key] = nil
	if not ok then
		warn("[NextMatch] transfer failed:", r)
	end
	return ok and r == true, if ok and r == true then "rooms.nextJoining" else "room.failed"
end
return Next
