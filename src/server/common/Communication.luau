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
-- 全体には、味方（戦場）・ギルド（ロビー）に入れたあとで入れ、タブを 全体→味方／全体→ギルド にする（4.7・D-14）。
-- 一度入れた全体から外して入れ直すと、そのクライアントは全体へ送れなくなった（11/9 実機A）ので、入れ直しはしない。
local publicChannel: TextChannel? = nil
function Communication.joinPublic(player: Player)
	local channel = publicChannel
	if not channel or not channel.Parent or not player.Parent then
		return
	end
	for _, source in channel:GetChildren() do
		if source:IsA("TextSource") and source.UserId == player.UserId then
			return
		end
	end
	pcall(function()
		channel:AddUserAsync(player.UserId)
	end)
end
-- ロビーでギルドの判定が来ないときも、この秒数のあとには全体に入れる
Communication.PublicJoinFallbackSeconds = 15
-- 戦場で、味方に入れてから全体に入れるまでの間（タブを 全体→味方 にする）
Communication.PublicJoinDelaySeconds = 2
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
		-- 全体以外（味方）に先に入れ、全体を最後にする（タブの順。joinPublic の説明）
		task.spawn(function()
			for _, channel in destinations do
				if channel ~= publicChannel and player.Parent then
					pcall(function()
						channel:AddUserAsync(player.UserId)
					end)
				end
			end
			if inLobby then
				-- ロビーは GuildChat.sync がギルドに入れたあとで全体に入れる。来なければ一定時間後に入れる
				task.delay(Communication.PublicJoinFallbackSeconds, Communication.joinPublic, player)
			else
				-- 11/13 実機A/B（戦場v160）：味方の直後に全体へ入れると、タブが「味方→全体」になることがあった
				-- （ほぼ同時だと最後に入った順が保証されない）。少し間をあけて全体を最後にする。
				task.delay(Communication.PublicJoinDelaySeconds, Communication.joinPublic, player)
			end
		end)
	end
	Players.PlayerAdded:Connect(join)
	Store.Changed:Connect(Communication.sync)
	for _, player in Players:GetPlayers() do
		join(player)
	end
end
return Communication
