--!strict
-- 複製直後は羊皮紙、共通モジュール到着後は自作ヒントの絵を表示する。
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local gui = Instance.new("ScreenGui")
gui.Name, gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.DisplayOrder = "JourneyLoading", true, false, 999
local paper = Instance.new("Frame")
paper.Size, paper.BackgroundColor3, paper.BorderSizePixel = UDim2.fromScale(1, 1), Color3.fromRGB(221, 203, 164), 0
paper.Parent = gui
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
ReplicatedFirst:RemoveDefaultLoadingScreen()
task.delay(15, function()
	if gui.Parent then
		gui:Destroy()
	end
end)
local common = game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon")
require(common.Ui).setupLanguage()
local screen = require(common.TravelScreen)
screen.start()
-- 1回の移動で説明の絵は1枚だけ（#461）。戦場では引き継いだ絵だけを使い、新しく選ばない。
if not screen.visible() and screen.shouldShowOnJoin() then
	screen.show()
end
if screen.visible() then
	gui:Destroy()
end
if not game:IsLoaded() then
	game.Loaded:Wait()
end
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local expected = if game.PlaceId == Config.BattlePlaceId then "Castle" else "Lobby"
workspace:WaitForChild(expected, 30)
task.wait(0.3)
screen.clear()
if gui.Parent then
	gui:Destroy()
end
