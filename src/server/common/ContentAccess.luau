--!strict
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local Access = {}
function Access.test(player: Player?): boolean
	if not player or not table.find(Config.AdminUserIds, player.UserId) or tonumber(workspace:GetAttribute("PrivateDebugOwner")) ~= player.UserId then
		return false
	end
	return game.PrivateServerId ~= "" or (game:GetService("RunService"):IsStudio() and player:GetAttribute("StudioBattle") == true)
end
return Access
