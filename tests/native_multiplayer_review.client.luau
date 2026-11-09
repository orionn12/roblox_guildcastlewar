assert(game.PlaceId == 0 and game.GameId == 0, "local review only")
local p = game.Players.LocalPlayer
p:WaitForChild("PlayerGui")
task.wait(3)
-- 11/9（D-14）：送り先はRobloxの標準タブだけで選ぶ。ゲームの送り先ボタンは出さない
local noButtons = p.PlayerGui:FindFirstChild("ChatDestinationUi") == nil
local chat = game:GetService("TextChatService")
assert(chat.ChannelTabsConfiguration.Enabled and chat.BubbleChatConfiguration.Enabled, "native tabs kept (experience chat entry) and bubbles enabled")
game.ReplicatedStorage:WaitForChild("NativeReviewReport"):FireServer({ noButtons = noButtons })
