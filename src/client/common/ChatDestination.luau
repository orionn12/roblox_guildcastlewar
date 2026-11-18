--!strict
-- Both native tabs and the compact row share Roblox's target channel.
local Chat = game:GetService("TextChatService")
local Players = game:GetService("Players")
local Destination = {}
function Destination.kind(channel: TextChannel?): string?
	if not channel then
		return nil
	end
	local mode = channel:GetAttribute("ChatDestination")
	return if channel:GetAttribute("GuildId") then "guild" elseif typeof(mode) == "string" then mode else nil
end
function Destination.options(): { TextChannel }
	local result = {}
	local lobby = workspace:FindFirstChild("Lobby") and not Players.LocalPlayer:GetAttribute("StudioBattle")
	local folder = Chat:FindFirstChild("TextChannels")
	local kinds: { string } = if lobby then { "public", "guild" } else { "team", "public" }
	for _, kind in kinds do
		for _, item in if folder then folder:GetChildren() else {} do
			if item:IsA("TextChannel") and Destination.kind(item) == kind then
				table.insert(result, item)
				break
			end
		end
	end
	return result
end
function Destination.target(): TextChannel?
	local current = Chat.ChatInputBarConfiguration.TargetTextChannel
	-- Preserve native friend/whisper selection too; never silently send it to All.
	if current and current.Parent then
		return current
	end
	return Destination.options()[1]
end
function Destination.cycle()
	local options = Destination.options()
	local current = Destination.target()
	local index = if current then table.find(options, current) or 0 else 0
	if #options > 0 then
		Chat.ChatInputBarConfiguration.TargetTextChannel = options[index % #options + 1]
	end
end
return Destination
