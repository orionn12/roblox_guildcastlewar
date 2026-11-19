--!strict
-- 試合参加者の名簿はサーバーがMemoryStoreに保存。クライアントの移動データを信用しない。
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Teams = game:GetService("Teams")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local LobbyLayout = require(Shared.LobbyLayout)
local Bridge = require(script.Parent.MatchBridge)
local Travel = require(script.Parent.Travel)
local PostLobby = {}
export type TeamInfo = {
	id: string,
	name: string,
	color: { number },
	room: number,
	flagGuildId: string?,
	mark: { symbol: number, bg: number, color: number, image: number? }?,
}
export type Info = { matchId: string, privateServerId: string, accessCode: string, members: { [string]: string }, teams: { TeamInfo } }
local current: Info? = nil
local storedTeams: { [string]: Team } = {}

function PostLobby.create(matchId: string, members: { [string]: string }, teams: { TeamInfo }): Info?
	if Config.LobbyPlaceId == 0 or RunService:IsStudio() then
		return nil
	end
	local ok, code, psid = pcall(function()
		return game:GetService("TeleportService"):ReserveServer(Config.LobbyPlaceId)
	end)
	if not ok or type(code) ~= "string" or type(psid) ~= "string" or psid == "" then
		return nil
	end
	local info: Info = { matchId = matchId, privateServerId = psid, accessCode = code, members = members, teams = teams }
	if not Bridge.setPostLobby(psid, info) then
		return nil
	end
	return info
end

function PostLobby.send(players: { Player }, info: Info, fromTest: boolean?): boolean
	local options = Instance.new("TeleportOptions")
	options.ReservedServerAccessCode = info.accessCode
	if fromTest then
		options:SetTeleportData({ fromTest = true })
	end
	return Travel.toPlace(players, Config.LobbyPlaceId, options)
end

function PostLobby.detect(attempts: number?): Info?
	if RunService:IsStudio() or game.PrivateServerId == "" then
		return nil
	end
	for attempt = 1, attempts or 1 do
		current = Bridge.getPostLobby(game.PrivateServerId)
		if current then
			break
		end
		if attempt < (attempts or 1) then
			task.wait(1)
		end
	end
	return current
end
function PostLobby.current(): Info?
	return current
end
function PostLobby.setForTest(info: Info?)
	current = info
end

function PostLobby.admit(player: Player): boolean
	local info = current
	if not info then
		return true
	end
	local gid = info.members[tostring(player.UserId)]
	if not gid and require(script.Parent.FriendRouting).authorizePostLobby(player, info) then
		gid = info.members[tostring(player.UserId)]
	end
	if not gid then
		-- 追従して来た部外者を、移動の再試行中も専用ロビーに残さない。
		player:Kick(Locale.t("kick.matchParticipantsOnly", nil, Locale.fromLocaleId(player.LocaleId)))
		return false
	end
	local t: TeamInfo? = nil
	for _, candidate in info.teams do
		if candidate.id == gid then
			t = candidate
			break
		end
	end
	if not t then
		player:Kick(Locale.t("kick.invalidLobbyTeam", nil, Locale.fromLocaleId(player.LocaleId)))
		return false
	end
	local teamInfo = t :: TeamInfo
	local team = storedTeams[gid]
	if not team then
		local created = Instance.new("Team")
		created.Name, created.AutoAssignable = teamInfo.name, false
		local colors = {
			"Bright red",
			"Bright blue",
			"Bright green",
			"Bright yellow",
			"Bright orange",
			"Bright violet",
			"Cyan",
			"Magenta",
			"Really red",
			"Really blue",
			"Earth green",
			"Gold",
			"Lavender",
			"Teal",
			"Maroon",
			"Brown",
		}
		created.TeamColor = BrickColor.new((colors[teamInfo.room] or "White") :: any)
		created.Parent = Teams
		storedTeams[gid] = created
		team = created
	end
	player.Team, player.Neutral = team, false
	player:SetAttribute("GuildId", gid)
	player:SetAttribute("AllyChatId", info.matchId .. ":" .. gid)
	player:SetAttribute("SocialRoom", true)
	player:SetAttribute("PostMatchLobby", true)
	player:SetAttribute("PostMatchRoom", teamInfo.room)
	player:SetAttribute("PostMatchId", info.matchId)
	local function position(character: Model)
		task.defer(function()
			character:WaitForChild("HumanoidRootPart", 10)
			if not character.Parent then
				return
			end
			local i = teamInfo.room
			local c = LobbyLayout.roomCenter(i) + Vector3.new(0, 4, 0)
			character:PivotTo(CFrame.new(c + Vector3.new((player.UserId % 5 - 2) * 2, 0, 2)))
		end)
	end
	player.CharacterAdded:Connect(position)
	if player.Character then
		position(player.Character)
	end
	return true
end

function PostLobby.start()
	if not current then
		return
	end
	Players.PlayerAdded:Connect(PostLobby.admit)
	for _, p in Players:GetPlayers() do
		PostLobby.admit(p)
	end
	task.spawn(function()
		while current do
			if #Players:GetPlayers() > 0 then
				Bridge.setPostLobby((current :: Info).privateServerId, current)
			end
			task.wait(60)
		end
	end)
end
return PostLobby
