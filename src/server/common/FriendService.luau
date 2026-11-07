--!strict
-- 招待の宛先・予約コードはサーバーだけが管理し、端末から受け取らない。
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Bridge = require(script.Parent.MatchBridge)
local Store = require(script.Parent.PlayerStore)
local Guilds = require(script.Parent.GuildStore)
local Travel = require(script.Parent.Travel)
local PostLobby = require(script.Parent.PostMatchLobby)
local Stats = require(script.Parent.Statistics)
local Service = {}
local preparedUntil: { [Player]: number } = {}
local busy: { [Player]: boolean } = {}
local lastPresence: { [number]: any } = {}
local beforeJoin: ((Player) -> ())? = nil
local Routing = require(script.Parent.FriendRouting)
Service.inviter = Routing.inviter
Service.authorizePostLobby = Routing.authorizePostLobby
function Service.routeToLobby(player: Player): boolean
	local id = Service.inviter(player)
	if not id then
		return false
	end
	local target = Bridge.getFriendPresence(id)
	if target and target.place == Config.BattlePlaceId then
		local match = Bridge.getMatch(target.privateId)
		local post = if match then Bridge.getPostLobby("match_" .. match.matchId) else nil
		if post and Service.authorizePostLobby(player, post) then
			local options = Instance.new("TeleportOptions")
			options.ReservedServerAccessCode = post.accessCode
			options:SetTeleportData({ friendInviter = id })
			return Travel.toPlace({ player }, Config.LobbyPlaceId, options)
		end
	end
	if game.PlaceId == Config.LobbyPlaceId and (not target or not target.lobbyJob) then
		return false
	end
	if target and target.lobbyJob == game.JobId then
		return false
	end
	local options = Instance.new("TeleportOptions")
	options:SetTeleportData({ friendInviter = id })
	if target and target.lobbyCode then
		local info = Bridge.getPostLobby(target.lobbyPrivateId)
		if not info or not Service.authorizePostLobby(player, info) then
			return false
		end
		options.ReservedServerAccessCode = target.lobbyCode
	elseif target and target.lobbyJob then
		options.ServerInstanceId = target.lobbyJob
	end
	return Travel.toPlace({ player }, Config.LobbyPlaceId, options)
end
local function publish(player: Player)
	if workspace:GetAttribute("PrivateDebugOwner") ~= nil then
		return
	end
	local old = lastPresence[player.UserId] or Bridge.getFriendPresence(player.UserId) or {}
	local data = Store.get(player)
	local inLobby = game.PlaceId == Config.LobbyPlaceId and not player:GetAttribute("StudioBattle")
	local lobby = workspace:FindFirstChild("Lobby")
	local socialRoom = lobby and lobby:GetAttribute("RoomKind") ~= nil
	local post = PostLobby.current()
	local record = {
		name = player.DisplayName,
		place = game.PlaceId,
		job = game.JobId,
		privateId = game.PrivateServerId,
		team = player:GetAttribute("GuildId"),
		guild = if data then data.guildId else "",
		updatedAt = os.time(),
		lobbyJob = if inLobby and not socialRoom then game.JobId else old.lobbyJob,
		lobbyCode = if inLobby and post then post.accessCode elseif inLobby then nil else old.lobbyCode,
		lobbyPrivateId = if inLobby and post then post.privateServerId elseif inLobby then nil else old.lobbyPrivateId,
	}
	lastPresence[player.UserId] = record
	Bridge.setFriendPresence(player.UserId, record)
end
function Service.join(player: Player): (boolean, string?)
	local id = Service.inviter(player)
	local target = if id then Bridge.getFriendPresence(id) else nil
	local data = Store.get(player)
	if not data or not data.starterChosen then
		return false, "common.loading"
	end
	if not target or not id then
		return false, "battle.notFound"
	end
	if target.place ~= Config.BattlePlaceId then
		return Service.routeToLobby(player), "friend.joinFailed"
	end
	local battle = Bridge.getMatch(target.privateId)
	if not battle or battle.debugOwner then
		return false, "battle.notFound"
	end
	local team = target.team
	if type(team) ~= "string" or not battle.flags[team] then
		return false, "battle.notFound"
	end
	local live = nil
	for _, row in Bridge.listBattles() do
		if row.privateServerId == target.privateId then
			live = row
			break
		end
	end
	if not live or live.remainingSeconds <= 0 then
		local post = Bridge.getPostLobby("match_" .. battle.matchId)
		if post and Service.authorizePostLobby(player, post) then
			local options = Instance.new("TeleportOptions")
			options.ReservedServerAccessCode = post.accessCode
			options:SetTeleportData({ friendInviter = id })
			return Travel.toPlace({ player }, Config.LobbyPlaceId, options), nil
		end
		return false, "battle.notFound"
	end
	if live.totalPlayers >= Config.Server.MaxPlayers or (live.flags[team] or 0) >= Config.Match.MaxPerTeam then
		return false, "friend.full"
	end
	local member = false
	if type(target.guild) == "string" and target.guild ~= "" then
		local guild = Guilds.get(target.guild)
		member = guild ~= nil and guild.members[tostring(player.UserId)] ~= nil
	end
	if member then
		Store.update(player, function(d)
			d.guildId = target.guild
		end)
	end
	if beforeJoin then
		beforeJoin(player)
	end
	Bridge.setTicket(player.UserId, {
		privateServerId = target.privateId,
		guildId = team,
		guildName = battle.flags[team].name,
		color = battle.flags[team].color,
		mercenary = not member,
		chosen = true,
		inviterId = id,
		temporary = battle.flags[team].temporary,
	})
	local options = Instance.new("TeleportOptions")
	options.ReservedServerAccessCode = battle.accessCode
	options:SetTeleportData({ friendInviter = id })
	local ok = Travel.toPlace({ player }, Config.BattlePlaceId, options)
	if ok then
		Stats.add("invite.InviteJoined")
	end
	return ok, if ok then nil else "battle.teleportFailed"
end
function Service.start(leaveFlag: ((Player) -> ())?)
	beforeJoin = leaveFlag
	local limiter = Net.rateLimiter(0.5, 3)
	Net.func("FriendInvite").OnServerInvoke = function(player: Player, action: any)
		if busy[player] or not limiter(player) then
			return { ok = false, message = "common.busy" }
		end
		busy[player] = true
		local success, result = pcall(function(): any
			if action == "preparePrompt" then
				local launch = Bridge.createInviteLaunch(player.UserId)
				if launch then
					preparedUntil[player] = os.clock() + 60
				else
					preparedUntil[player] = nil
				end
				return { ok = launch ~= nil, launchData = launch }
			elseif action == "promptOpened" then
				if (preparedUntil[player] or 0) <= os.clock() then
					return { ok = false, message = "common.invalid" }
				end
				preparedUntil[player] = nil
				Stats.add("invite.PromptOpened")
				return { ok = true }
			elseif action == "info" then
				local id = Service.inviter(player)
				local target = if id then Bridge.getFriendPresence(id) else nil
				local data = Store.get(player)
				local canJoin = target and (target.place == Config.BattlePlaceId or (target.lobbyJob ~= nil and target.lobbyJob ~= game.JobId))
				return {
					ok = true,
					target = if canJoin and data and data.starterChosen then { name = target.name, battle = target.place == Config.BattlePlaceId } else nil,
				}
			elseif action == "join" then
				local ok, message = Service.join(player)
				return { ok = ok, message = message }
			end
			return { ok = false, message = "common.invalid" }
		end)
		busy[player] = nil
		return if success then result else { ok = false, message = "friend.joinFailed" }
	end
	local function arrived(player: Player)
		local inviter = Service.inviter(player)
		for _ = 1, 10 do
			if inviter or not player.Parent then
				break
			end
			task.wait(1)
			inviter = Service.inviter(player)
		end
		if inviter then
			local ok, data: any = pcall(function()
				return player:GetJoinData()
			end)
			if ok and data.SourceGameId ~= game.GameId then
				Stats.add("invite.InviteArrived")
			end
			if game.PlaceId == Config.LobbyPlaceId then
				Service.routeToLobby(player)
			end
		end
	end
	Players.PlayerAdded:Connect(function(player)
		task.defer(arrived, player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		preparedUntil[player], busy[player], lastPresence[player.UserId] = nil, nil, nil
	end)
	for _, p in Players:GetPlayers() do
		task.defer(arrived, p)
	end
	task.spawn(function()
		while true do
			for _, p in Players:GetPlayers() do
				publish(p)
			end
			task.wait(10)
		end
	end)
end
return Service
