--!strict
-- Three text destinations. Ally membership comes only from server-verified battle data.
local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local Store = require(script.Parent.PlayerStore)
local Communication = {}
local started = false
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
function Communication.canDeliver(mode: string, source: Player, target: Player): boolean
	if mode == "public" then
		return true
	end
	local a, b = Communication.allyId(source), Communication.allyId(target)
	return a ~= nil and a == b
end
function Communication.sync(player: Player)
	player:SetAttribute("VoiceAllyId", Communication.allyId(player))
end
function Communication.start()
	if started then
		return
	end
	started = true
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
	for _, definition in { { "Public", "public", "全体" }, { "Allies", "team", "味方" } } do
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
		table.insert(destinations, channel)
	end
	local function join(player: Player)
		Communication.sync(player)
		player:GetAttributeChangedSignal("AllyChatId"):Connect(function()
			Communication.sync(player)
		end)
		for _, channel in destinations do
			task.spawn(function()
				if not player.Parent then
					return
				end
				pcall(function()
					channel:AddUserAsync(player.UserId)
				end)
			end)
		end
	end
	Players.PlayerAdded:Connect(join)
	Store.Changed:Connect(Communication.sync)
	for _, player in Players:GetPlayers() do
		join(player)
	end
end
return Communication
