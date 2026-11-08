assert(game.PlaceId == 0 and game.GameId == 0, "local review only")
local p = game.Players.LocalPlayer
local gui = p:WaitForChild("PlayerGui"):WaitForChild("ChatDestinationUi", 30)
assert(gui, "chat UI missing")
local bar = gui:WaitForChild("Destinations")
local names = { "ChatTab_public", "ChatTab_team", "ChatTab_guild" }
local count = 0
for _, child in bar:GetChildren() do
	if child:IsA("TextButton") then
		count += 1
	end
end
assert(count == 3, "exactly three destination buttons")
local previous = -1
for _, name in names do
	local b = bar:WaitForChild(name, 20)
	assert(b and b:IsA("TextButton"), "chat tab missing")
	assert(b.Position.X.Scale > previous, "destination order")
	previous = b.Position.X.Scale
end
local chat = game:GetService("TextChatService")
assert(chat.ChannelTabsConfiguration.Enabled and chat.BubbleChatConfiguration.Enabled, "native tabs kept (experience chat entry) and bubbles enabled")
game.ReplicatedStorage:WaitForChild("NativeReviewReport"):FireServer({ count = count, names = table.concat(names, ",") })
