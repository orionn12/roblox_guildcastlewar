--!strict
local Players = game:GetService("Players")
local Chat = game:GetService("TextChatService")
local Locale = require(game:GetService("ReplicatedStorage").Shared.Locale)
local Channels = {}
local started = false
function Channels.start()
	if started then
		return
	end
	started = true
	pcall(function()
		Chat.ChannelTabsConfiguration.Enabled = true
	end)
	local function apply(channel: Instance)
		if not channel:IsA("TextChannel") then
			return
		end
		local mode = channel:GetAttribute("ChatDestination")
		local kind = if channel:GetAttribute("GuildId") then "guild" elseif mode == "team" then "team" elseif mode == "public" then "public" else nil
		if kind then
			channel.Name = Locale.t("chat.channel." .. kind)
			if kind == "public" and not Chat.ChatInputBarConfiguration.TargetTextChannel then
				Chat.ChatInputBarConfiguration.TargetTextChannel = channel
			end
		end
	end
	local function mount()
		local folder = Chat:FindFirstChild("TextChannels")
		if not folder then
			return
		end
		for _, channel in folder:GetChildren() do
			apply(channel)
		end
		folder.ChildAdded:Connect(function(channel)
			task.defer(apply, channel)
		end)
	end
	mount()
	Chat.ChildAdded:Connect(function(item)
		if item.Name == "TextChannels" then
			mount()
		end
	end)
	-- Locale may be loaded after the first replicated channels.
	Players.LocalPlayer:GetAttributeChangedSignal("Language"):Connect(function()
		local folder = Chat:FindFirstChild("TextChannels")
		if folder then
			for _, channel in folder:GetChildren() do
				apply(channel)
			end
		end
	end)
end
return Channels
