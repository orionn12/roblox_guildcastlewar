--!strict
-- 文字チャットの送り先（設計書4.7・11/4 ユーザー決定）。
--  ・戦場：全体・味方の2つ。最初は味方。味方は試合の陣営（サーバーが決める）
--  ・ロビー：全体・ギルドの2つ。最初は全体。全体は、いまいる場所（大広間・各部屋・管理者の部屋）の全員。
--    ギルド/個別ルームは部屋の全員。ギルドは GuildChat が作る
local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local Store = require(script.Parent.PlayerStore)
local Communication = {}
local started = false
local inLobby = false
function Communication.allyId(player: Player): string?
	local lobby = workspace:FindFirstChild("Lobby")
	if lobby and lobby:GetAttribute("RoomKind") then
		return "room:" .. game.JobId
	end
	local current = player:GetAttribute("AllyChatId")
	if type(current) == "string" and current ~= "" then
		return current
	end
	local data = Store.get(player)
	local previous = data and data.lastBattleTeam
	return if previous and type(previous.id) == "string" and previous.id ~= "" then previous.id else nil
end
-- 味方チャットがあるか（戦場だけ。ロビーは全体・ギルドの2つ）
function Communication.hasAllies(): boolean
	return not inLobby
end
-- ロビーで同じ場所にいるか（ボイスと同じ範囲）。場所が分からないときは届けない
function Communication.samePlace(source: Player, target: Player): boolean
	if source == target then
		return true
	end
	local lobby = workspace:FindFirstChild("Lobby")
	if lobby and lobby:GetAttribute("RoomKind") then
		return true
	end
	local a, b = source:GetAttribute("LobbyZone"), target:GetAttribute("LobbyZone")
	return type(a) == "string" and a ~= "" and a == b
end
function Communication.canDeliver(mode: string, source: Player, target: Player): boolean
	if mode == "public" then
		return not inLobby or Communication.samePlace(source, target)
	end
	local a, b = Communication.allyId(source), Communication.allyId(target)
	return a ~= nil and a == b
end
function Communication.sync(player: Player)
	player:SetAttribute("VoiceAllyId", Communication.allyId(player))
end
-- 11/9 実機A：Robloxの標準タブは「最後に入ったチャンネルほど前（友達の次）」に並ぶ（名前の順ではない）。
-- ギルド・味方に入れたあとで全体へ入れ直し、タブを 全体→ギルド（ロビー）／全体→味方（戦場）にする（4.7・D-14）。
local publicChannel: TextChannel? = nil
local raising: { [number]: boolean } = {}
local raiseAgain: { [number]: boolean } = {}
function Communication.raisePublic(player: Player)
	local channel = publicChannel
	if not channel or not channel.Parent then
		return
	end
	local id = player.UserId
	if raising[id] then
		raiseAgain[id] = true
		return
	end
	raising[id] = true
	repeat
		raiseAgain[id] = nil
		for _, source in channel:GetChildren() do
			if source:IsA("TextSource") and source.UserId == id then
				source:Destroy()
			end
		end
		if player.Parent then
			pcall(function()
				channel:AddUserAsync(id)
			end)
		end
	until not raiseAgain[id] or not player.Parent
	raising[id] = nil
	raiseAgain[id] = nil
end
-- lobby=true：ロビーのプレイス（全体・ギルドの2つ。全体はいまいる場所の全員）
function Communication.start(lobby: boolean?)
	if started then
		return
	end
	started = true
	inLobby = lobby == true
	local loadModule = require :: any
	loadModule(script.Parent:FindFirstChild("GuildChat")).listenAllies()
	local channels = TextChatService:FindFirstChild("TextChannels")
	if not channels then
		channels = Instance.new("Folder")
		channels.Name, channels.Parent = "TextChannels", TextChatService
	end
	channels.ChildAdded:Connect(function(channel)
		if channel.Name == "RBXGeneral" or channel.Name == "Global" then
			task.defer(function()
				if channel.Parent then
					channel:Destroy()
				end
			end)
		end
	end)
	local legacy = channels:FindFirstChild("RBXGeneral") or channels:FindFirstChild("Global")
	if legacy then
		legacy:Destroy()
	end
	local destinations: { TextChannel } = {}
	local definitions: { { string } } = if inLobby
		then { { "Public", "public", "全体" } }
		else { { "Public", "public", "全体" }, { "Allies", "team", "味方" } }
	local stale = channels:FindFirstChild(if inLobby then "Allies" else "")
	if stale then
		stale:Destroy()
	end
	for _, definition in definitions do
		local channel = channels:FindFirstChild(definition[1]) :: TextChannel?
		if not channel then
			local created = Instance.new("TextChannel")
			created.Name, created.Parent = definition[1], channels
			channel = created
		end
		assert(channel, "chat channel")
		local mode = definition[2]
		channel:SetAttribute("ChatDestination", mode)
		channel:SetAttribute("ChatLabel", definition[3])
		-- 最初に選ばれている送り先：戦場は味方、ロビーは全体
		channel:SetAttribute("ChatDefault", mode == (if inLobby then "public" else "team"))
		channel.ShouldDeliverCallback = function(message: TextChatMessage, recipient: TextSource)
			local sender = message.TextSource
			if not sender then
				return true
			end
			local a, b = Players:GetPlayerByUserId(sender.UserId), Players:GetPlayerByUserId(recipient.UserId)
			local allowed = a ~= nil and b ~= nil and Communication.canDeliver(mode, a, b)
			if allowed and mode == "team" and a then
				local id = Communication.allyId(a)
				if id then
					local loadModule = require :: any
					loadModule(script.Parent:FindFirstChild("GuildChat")).relayAllies(message, id)
				end
			end
			return allowed
		end
		if mode == "public" then
			publicChannel = channel
		end
		table.insert(destinations, channel)
	end
	local function join(player: Player)
		Communication.sync(player)
		player:GetAttributeChangedSignal("AllyChatId"):Connect(function()
			Communication.sync(player)
		end)
		-- 全体以外（味方）に先に入れ、全体を最後にする（タブの順。raisePublic の説明）
		task.spawn(function()
			for _, channel in destinations do
				if channel ~= publicChannel and player.Parent then
					pcall(function()
						channel:AddUserAsync(player.UserId)
					end)
				end
			end
			if player.Parent then
				Communication.raisePublic(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(function(player)
		raising[player.UserId], raiseAgain[player.UserId] = nil, nil
	end)
	Store.Changed:Connect(Communication.sync)
	for _, player in Players:GetPlayers() do
		join(player)
	end
end
return Communication
