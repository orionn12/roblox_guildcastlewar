--!strict
-- 頭上からの勧誘。本人同意、所属/空き枠、同じサーバー、場所をサーバーで検査する。
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local PlayerStore = require(script.Parent.PlayerStore)
local GuildStore = require(script.Parent.GuildStore)
local GuildChat = require(script.Parent.GuildChat)
local Invite = {}
type Offer = { actor: Player, target: Player, guildId: string, expires: number }
local offers: { [string]: Offer } = {}
local busy: { [Player]: boolean } = {}
local started = false
local profileChanged: ((Player, string?) -> ())? = nil
local function result(ok: boolean, key: string, args: { [string]: any }?)
	return { ok = ok, message = { key = key, args = args } }
end
local function social(p: Player): boolean
	return p.Parent ~= nil and (workspace:FindFirstChild("Lobby") ~= nil or p:GetAttribute("SocialRoom") == true)
end
local function clean()
	local t = os.clock()
	for token, offer in offers do
		if t >= offer.expires or not offer.actor.Parent or not offer.target.Parent then
			offers[token] = nil
		end
	end
end
local function send(actor: Player, payload: any)
	if not social(actor) or typeof(payload) ~= "number" or payload ~= math.floor(payload) or payload <= 0 then
		return result(false, "invite.invalid")
	end
	local target = Players:GetPlayerByUserId(payload)
	if not target or target == actor or not social(target) then
		return result(false, "invite.invalid")
	end
	local a, b = actor.Character, target.Character
	local ar = a and a:FindFirstChild("HumanoidRootPart")
	local br = b and b:FindFirstChild("HumanoidRootPart")
	if not ar or not br or not ar:IsA("BasePart") or not br:IsA("BasePart") or (ar.Position - br.Position).Magnitude > 64 then
		return result(false, "invite.tooFar")
	end
	local data = PlayerStore.get(actor)
	local gid = data and data.guildId
	local guild = if gid and gid ~= "" then GuildStore.get(gid) else nil
	if not guild or guild.dissolved or not GuildStore.role(guild, actor.UserId) then
		return result(false, "invite.noGuild")
	end
	local count = 0
	for _, offer in offers do
		if offer.target == target then
			count += 1
			if offer.guildId == gid then
				return result(false, "invite.pending")
			end
		end
	end
	if count >= 3 then
		return result(false, "invite.pending")
	end
	local token = HttpService:GenerateGUID(false)
	offers[token] = { actor = actor, target = target, guildId = gid :: string, expires = os.clock() + 60 }
	Net.event("GuildInviteOffer"):FireClient(target, { token = token, guildName = guild.name, actorName = actor.DisplayName })
	return result(true, "invite.sent")
end
local function answer(target: Player, payload: any)
	if typeof(payload) ~= "table" or typeof(payload.token) ~= "string" or #payload.token > 64 or typeof(payload.accept) ~= "boolean" then
		return result(false, "invite.invalid")
	end
	local offer = offers[payload.token]
	if not offer or offer.target ~= target or not social(target) or not social(offer.actor) then
		return result(false, "invite.expired")
	end
	if not payload.accept then
		offers[payload.token] = nil
		return result(true, "invite.declined")
	end
	local data = PlayerStore.get(target)
	if not data then
		return result(false, "common.loading")
	end
	if table.find(data.guildIds, offer.guildId) then
		return result(false, "guild.alreadyMember")
	end
	if #data.guildIds + #data.pendingGuilds >= Config.Guild.MaxGuildsPerPlayer and not table.find(data.pendingGuilds, offer.guildId) then
		return result(false, "guild.slotsReserved")
	end
	-- 保存処理が待っている間に退出しても、次回の既存所属同期が承認を拾えるよう先に予約する。
	local reservedHere = not table.find(data.pendingGuilds, offer.guildId)
	if reservedHere then
		PlayerStore.update(target, function(d)
			table.insert(d.pendingGuilds, offer.guildId)
			d.pendingGuild = d.pendingGuilds[1] or ""
		end)
	end
	local ok, why, joined = GuildStore.acceptInvite(offer.guildId, offer.actor.UserId, target.UserId, target.DisplayName)
	if not ok then
		if reservedHere then
			PlayerStore.update(target, function(d)
				local index = table.find(d.pendingGuilds, offer.guildId)
				if index then
					table.remove(d.pendingGuilds, index)
				end
				d.pendingGuild = d.pendingGuilds[1] or ""
			end)
		end
		return result(false, why or "common.network")
	end
	offers[payload.token] = nil
	PlayerStore.update(target, function(d)
		if joined then
			if not table.find(d.guildIds, offer.guildId) then
				table.insert(d.guildIds, offer.guildId)
			end
			local idx = table.find(d.pendingGuilds, offer.guildId)
			if idx then
				table.remove(d.pendingGuilds, idx)
			end
			d.pendingGuild = d.pendingGuilds[1] or ""
			if d.guildId == "" then
				d.guildId = offer.guildId
			end
		else
			if not table.find(d.pendingGuilds, offer.guildId) then
				table.insert(d.pendingGuilds, offer.guildId)
			end
			d.pendingGuild = d.pendingGuilds[1] or ""
		end
	end)
	local current = PlayerStore.get(target)
	if joined and current then
		GuildChat.sync(target, { current.guildId })
		local g = GuildStore.get(current.guildId)
		task.spawn(GuildChat.syncAlliance, target, if g then g.allianceId else nil)
	end
	-- ロビーでは既存プロフィールとギルド側の一覧を配信。戦場のチームは加入しても変えない。
	if profileChanged then
		task.spawn(profileChanged, target, offer.guildId)
	end
	return result(true, if joined then "invite.joined" else "invite.requested")
end
function Invite.start(onProfileChanged: ((Player, string?) -> ())?)
	if started then
		return
	end
	started = true
	profileChanged = onProfileChanged
	local limit = Net.rateLimiter(0.5, 3)
	Net.func("GuildInvite").OnServerInvoke = function(player: Player, action: any, payload: any)
		if not limit(player) or busy[player] then
			return result(false, "common.tooFast")
		end
		clean()
		if action ~= "send" and action ~= "answer" then
			return result(false, "invite.invalid")
		end
		busy[player] = true
		local ok, value = pcall(function()
			return if action == "send" then send(player, payload) else answer(player, payload)
		end)
		busy[player] = nil
		if not ok then
			warn("[GuildInvite] request failed:", value)
		end
		return if ok then value else result(false, "common.network")
	end
	Players.PlayerRemoving:Connect(function(player)
		busy[player] = nil
		for token, offer in offers do
			if offer.target == player or offer.actor == player then
				offers[token] = nil
			end
		end
	end)
end
return Invite
