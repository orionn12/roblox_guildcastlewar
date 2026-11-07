--!strict
local Bridge = require(script.Parent.MatchBridge)
local Routing = {}
local verified = setmetatable({} :: { [Player]: number }, { __mode = "k" })
local function validUserId(id: any): boolean
	return type(id) == "number" and id > 0 and id < math.huge and id % 1 == 0
end
function Routing.inviter(player: Player): number?
	if verified[player] then
		return verified[player]
	end
	local ok, data: any = pcall(function()
		return player:GetJoinData()
	end)
	if not ok or type(data) ~= "table" then
		return nil
	end
	local id = Bridge.inviteLaunchOwner(data.LaunchData)
	-- 公式の共有リンク等はLaunchDataが無くても、サーバーのGetJoinDataに招待元が入る。
	-- 端末からの申告は使わず、友達確認・合流時の人数/所属確認を維持する。
	if not validUserId(id) then
		id = data.ReferredByPlayerId
	end
	if not validUserId(id) and data.SourceGameId == game.GameId and type(data.TeleportData) == "table" then
		id = data.TeleportData.friendInviter
	end
	if type(id) ~= "number" or not validUserId(id) or id == player.UserId then
		return nil
	end
	local success, friends = pcall(function()
		return player:IsFriendsWithAsync(id)
	end)
	if not success or not friends then
		return nil
	end
	verified[player] = id
	return id
end
function Routing.authorizePostLobby(player: Player, info: any): boolean
	local id = Routing.inviter(player)
	if not id or not info.members[tostring(id)] then
		return false
	end
	local updated = Bridge.admitPostFriend(info.privateServerId, id, player.UserId)
	if not updated or not updated.members[tostring(player.UserId)] then
		return false
	end
	info.members = updated.members
	return true
end
return Routing
