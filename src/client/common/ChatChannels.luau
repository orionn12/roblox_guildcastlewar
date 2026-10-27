--!strict
local Players = game:GetService("Players")
local Chat = game:GetService("TextChatService")
local Locale = require(game:GetService("ReplicatedStorage").Shared.Locale)
local Channels = {}
local started = false
local Input = game:GetService("UserInputService")
local Ui = require(script.Parent.Ui)
function Channels.fit()
	local phone = Input.TouchEnabled and not Input.KeyboardEnabled and not Input.GamepadEnabled
	pcall(function()
		local window = Chat.ChatWindowConfiguration
		-- These are multipliers of Roblox's default window, not viewport fractions.
		window.WidthScale, window.HeightScale = if phone then 1 else 2, if phone then 1 else 1.3
		window.TextSize = if phone then 16 elseif Ui.isGamepad() then 26 else 22
		Chat.ChatInputBarConfiguration.TextSize = window.TextSize
		Chat.ChannelTabsConfiguration.TextSize = if phone then 16 else 22
		window.BackgroundTransparency = 0.12
	end)
end
function Channels.start()
	if started then
		return
	end
	started = true
	Channels.fit()
	Input.LastInputTypeChanged:Connect(Channels.fit)
	pcall(function()
		Chat.ChannelTabsConfiguration.Enabled = true
	end)
	local function apply(channel: Instance)
		if not channel:IsA("TextChannel") or not channel.Parent then
			return
		end
		local mode = channel:GetAttribute("ChatDestination")
		if not mode and (channel.Name == "RBXGeneral" or channel.Name == "Global") then
			for _, candidate in channel.Parent:GetChildren() do
				if candidate ~= channel and candidate:GetAttribute("ChatDestination") == "public" then
					if Chat.ChatInputBarConfiguration.TargetTextChannel == channel then
						Chat.ChatInputBarConfiguration.TargetTextChannel = candidate :: TextChannel
					end
					channel:Destroy()
					return
				end
			end
		end
		local kind = if channel:GetAttribute("GuildId")
			then "guild"
			elseif mode == "team" then "team"
			elseif mode == "public" or channel.Name == "RBXGeneral" or channel.Name == "Global" then "public"
			else nil
		if kind then
			channel.Name = Locale.t("chat.channel." .. kind)
			local target = Chat.ChatInputBarConfiguration.TargetTextChannel
			if kind == "public" and (not target or not target.Parent or target.Name == "RBXGeneral" or target.Name == "Global") then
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
			channel:GetAttributeChangedSignal("ChatDestination"):Connect(function()
				apply(channel)
			end)
			channel:GetAttributeChangedSignal("GuildId"):Connect(function()
				apply(channel)
			end)
		end)
	end
	mount()
	Chat.ChildAdded:Connect(function(item)
		if item.Name == "TextChannels" then
			mount()
		end
	end)
	-- Locale may be loaded after the first replicated channels.
	local function relabel()
		local folder = Chat:FindFirstChild("TextChannels")
		if folder then
			for _, channel in folder:GetChildren() do
				apply(channel)
			end
		end
	end
	Players.LocalPlayer:GetAttributeChangedSignal("Language"):Connect(relabel)
	require(script.Parent.ClientSettings).Changed:Connect(relabel)
end
return Channels
