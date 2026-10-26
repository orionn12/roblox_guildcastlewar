--!strict
-- ギルドチャット（設計書 4.9）：選択中のギルドのメンバーだけ。ロビーでも戦場でも同じ。
-- 確認済みの所属にだけ許可する。チャンネルの名前はタブに出るので「Guild」にし、どのギルドかは属性 GuildId で見分ける。
local TextChatService = game:GetService("TextChatService")
local Players = game:GetService("Players")
local PlayerStore = require(script.Parent.PlayerStore)
local Net = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Net"))
local GuildChat = {}
local ChatPolicy = require(game:GetService("ReplicatedStorage").Shared.ChatPolicy)
local verified: { [number]: { [string]: boolean } } = {}
local allianceOf: { [number]: string? } = {}

-- サーバーを越える文字チャット（設計書 4.9・#123。2026-10-07 会社決定）。
-- ギルド・同盟のチャンネルに送られた文を、フィルタを通してから MessagingService で全サーバーへ流す。
-- 受け取ったサーバーは、そのギルド（同盟）の人の画面のチャンネルに「別の場所から」として出す（CrossChat）。
local TOPIC = "GuildChat_v1"
local MAX_TEXT = 200
local relayed: { [string]: boolean } = {} -- 流した文の ID（受け取る人の数だけ呼ばれるので1回に絞る）
local relayedCount = 0
local lastSend: { [number]: number } = {}
local subscribed = false

local function publish(kind: string, id: string, sender: number, text: string)
	local player = Players:GetPlayerByUserId(sender)
	if not player then
		return
	end
	local now = os.clock()
	if now - (lastSend[sender] or -10) < 1 then
		return -- 1人1秒に1回まで（MessagingService の回数の上限を守る）
	end
	lastSend[sender] = now
	local ok, filtered = pcall(function()
		local result = game:GetService("TextService"):FilterStringAsync(string.sub(text, 1, MAX_TEXT), sender, Enum.TextFilterContext.PublicChat)
		return result:GetNonChatStringForBroadcastAsync()
	end)
	if not ok or type(filtered) ~= "string" or filtered == "" then
		return -- フィルタを通せなかった文は流さない
	end
	pcall(function()
		game:GetService("MessagingService"):PublishAsync(TOPIC, { k = kind, id = id, n = player.DisplayName, u = sender, t = filtered, j = game.JobId })
	end)
end

local function relayOnce(message: TextChatMessage, kind: string, id: string)
	local sender: TextSource? = message.TextSource
	local key = message.MessageId
	if not sender or type(key) ~= "string" or key == "" or relayed[key] then
		return
	end
	relayedCount += 1
	if relayedCount > 500 then
		table.clear(relayed)
		relayedCount = 0
	end
	relayed[key] = true
	task.spawn(publish, kind, id, sender.UserId, message.Text)
end

-- 別のサーバーから届いた文を、このサーバーにいる同じギルド（同盟）の人へ渡す
function GuildChat.onRemote(data: any)
	if type(data) ~= "table" or data.j == game.JobId or type(data.id) ~= "string" or type(data.t) ~= "string" then
		return
	end
	local payload = { k = if data.k == "a" then "a" else "g", id = data.id, n = tostring(data.n or "?"), t = string.sub(data.t, 1, MAX_TEXT) }
	for _, player in Players:GetPlayers() do
		local uid = player.UserId
		local member = if payload.k == "a" then allianceOf[uid] == data.id else (verified[uid] ~= nil and verified[uid][data.id] == true)
		if member then
			Net.event("CrossChat"):FireClient(player, payload)
		end
	end
end

local function ensureSubscribed()
	if subscribed then
		return
	end
	subscribed = true
	task.spawn(function()
		pcall(function()
			game:GetService("MessagingService"):SubscribeAsync(TOPIC, function(message: any)
				GuildChat.onRemote(message.Data)
			end)
		end)
	end)
end

local function allowed(userId: number, guildId: string): boolean
	local access = verified[userId]
	if not access or not access[guildId] then
		return false
	end
	local player = Players:GetPlayerByUserId(userId)
	local data = if player then PlayerStore.get(player) else nil
	return data ~= nil and table.find(data.guildIds, guildId) ~= nil
end

-- データ変更時は権限の削除だけを行う。追加は所属確認後のsyncに限定する。
function GuildChat.prune(player: Player)
	local channels = TextChatService:FindFirstChild("TextChannels")
	if not channels then
		return
	end
	for _, channel in channels:GetChildren() do
		local gid = channel:GetAttribute("GuildId")
		if channel:IsA("TextChannel") and type(gid) == "string" then
			if not allowed(player.UserId, gid) then
				local access = verified[player.UserId]
				if access then
					access[gid] = nil
				end
				for _, source in channel:GetChildren() do
					if source:IsA("TextSource") and source.UserId == player.UserId then
						source:Destroy()
					end
				end
				-- 誰もいなくなったチャンネルは消す（長く動くロビーで、来たギルドの数だけ増え続けないように）
				local anyone = false
				for _, source in channel:GetChildren() do
					if source:IsA("TextSource") then
						anyone = true
						break
					end
				end
				if not anyone then
					channel:Destroy()
				end
			end
		end
	end
end

-- そのギルドのチャンネル（なければ nil）
function GuildChat.channelOf(guildId: string): TextChannel?
	local channels = TextChatService:FindFirstChild("TextChannels")
	if not channels then
		return nil
	end
	for _, c in channels:GetChildren() do
		if c:IsA("TextChannel") and c:GetAttribute("GuildId") == guildId then
			return c
		end
	end
	return nil
end

-- guildIds：チャットに入れるギルド（選択中のギルドだけを渡す。無所属なら空）
function GuildChat.sync(player: Player, guildIds: { string })
	ensureSubscribed()
	local access: { [string]: boolean } = {}
	for _, gid in guildIds do
		access[gid] = true
	end
	verified[player.UserId] = access
	local main = guildIds[1]
	player:SetAttribute("VoiceGuildId", if main and allowed(player.UserId, main) then main else nil)
	GuildChat.prune(player)
	local channels = TextChatService:FindFirstChild("TextChannels")
	if not channels then
		return
	end
	for _, gid in guildIds do
		if not allowed(player.UserId, gid) then
			continue
		end
		local channel = GuildChat.channelOf(gid)
		if not channel then
			local made = Instance.new("TextChannel")
			made.Name = "Guild" -- チャットのタブに出る名前
			made:SetAttribute("GuildId", gid)
			made.Parent = channels
			channel = made
		end
		assert(channel, "guild channel")
		channel.ShouldDeliverCallback = function(message: TextChatMessage, recipient: TextSource)
			local sender: TextSource? = message.TextSource
			if not sender then
				return false
			end
			local ok = allowed(sender.UserId, gid)
			if ok then
				relayOnce(message, "g", gid)
			end
			return ok and ChatPolicy.canDeliver("guild", { guild = gid }, { guild = if allowed(recipient.UserId, gid) then gid else nil })
		end
		local found = false
		for _, source in channel:GetChildren() do
			if source:IsA("TextSource") and source.UserId == player.UserId then
				found = true
				break
			end
		end
		if not found then
			local ok, source = pcall(function()
				return channel:AddUserAsync(player.UserId)
			end)
			if ok and source and not allowed(player.UserId, gid) then
				-- API待機中に脱退した場合は、遅れて追加された参加者も削除する。
				source:Destroy()
			end
		end
	end
end

function GuildChat.remove(player: Player)
	verified[player.UserId] = nil
	GuildChat.prune(player)
	GuildChat.syncAlliance(player, nil)
end

-- 同盟チャット（設計書 4.9）：選択中のギルドが同じ同盟に入っている人だけ（傭兵は含まない）。
-- チャンネルの名前はタブに出るので「Alliance」、どの同盟かは属性 AllianceId で見分ける
local function allianceChannel(allianceId: string): TextChannel?
	local channels = TextChatService:FindFirstChild("TextChannels")
	if not channels then
		return nil
	end
	for _, c in channels:GetChildren() do
		if c:IsA("TextChannel") and c:GetAttribute("AllianceId") == allianceId then
			return c
		end
	end
	return nil
end

-- allianceId：選択中のギルドの同盟（なければ nil。抜けた・切り替えた・同盟がなくなったときも nil を渡す）
function GuildChat.syncAlliance(player: Player, allianceId: string?)
	local userId = player.UserId
	local before = allianceOf[userId]
	allianceOf[userId] = allianceId
	player:SetAttribute("VoiceAllianceId", allianceId)
	-- 前の同盟のチャンネルから外す（誰もいなくなったら消す）
	if before and before ~= allianceId then
		local old = allianceChannel(before)
		if old then
			for _, source in old:GetChildren() do
				if source:IsA("TextSource") and source.UserId == userId then
					source:Destroy()
				end
			end
			local anyone = false
			for _, source in old:GetChildren() do
				if source:IsA("TextSource") then
					anyone = true
				end
			end
			if not anyone then
				old:Destroy()
			end
		end
	end
	if not allianceId then
		return
	end
	local channels = TextChatService:FindFirstChild("TextChannels")
	if not channels then
		return
	end
	local channel = allianceChannel(allianceId)
	if not channel then
		local made = Instance.new("TextChannel")
		made.Name = "Alliance" -- チャットのタブに出る名前
		made:SetAttribute("AllianceId", allianceId)
		made.Parent = channels
		channel = made
	end
	assert(channel, "alliance channel")
	local id = allianceId
	channel.ShouldDeliverCallback = function(message: TextChatMessage, recipient: TextSource)
		local sender: TextSource? = message.TextSource
		if not sender then
			return false
		end
		local ok = allianceOf[sender.UserId] == id
		if ok then
			relayOnce(message, "a", id)
		end
		return ok and ChatPolicy.canDeliver("alliance", { alliance = id }, { alliance = allianceOf[recipient.UserId] })
	end
	for _, source in channel:GetChildren() do
		if source:IsA("TextSource") and source.UserId == userId then
			return
		end
	end
	local ok, source = pcall(function()
		return channel:AddUserAsync(userId)
	end)
	if ok and source and allianceOf[userId] ~= id then
		source:Destroy() -- 追加を待っている間に同盟から外れた
	end
end

return GuildChat
