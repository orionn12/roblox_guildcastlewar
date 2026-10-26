--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local fs = require("@lune/fs")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
for _, model in R.deserializeModel(fs.readFile("assets/models/ApprovedSets.rbxm")) do
	model.Parent = rt.game.ReplicatedStorage.ArtAssets
end
rt:runServerScript("Lobby")
local p = rt:addPlayer("FinishViewer")
rt:run(0.5)
local rep = rt.game.ReplicatedStorage
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
store.get(p).starterChosen, store.get(p).tutorialDone = true, true
local ctx = rt:createClient(p)
rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
rt:run(1)
local lobby = rt.workspace.Lobby
assert(
	not lobby:FindFirstChild("TownFountain", true) and not lobby:FindFirstChild("MedievalDoor", true),
	"training ring and white door decorations removed with the real asset pack loaded"
)
assert(not lobby:FindFirstChild("WingRoof", true) and not lobby:FindFirstChild("LobbyTower", true), "old castle skyline is gone")
local floor = lobby.CastleFloor
for _, name in { "OuterWall", "SortieBackWall", "HallMasonry", "MasonryCoping" } do
	local wall = lobby:FindFirstChild(name, true)
	assert(wall.Color == floor.Color and wall.MaterialVariant == floor.MaterialVariant, "visible interior stone surfaces share one finish")
end
assert(lobby.SortieBackWall.Size.Y >= 80 and lobby.SortieBackWall.CFrame.Position.Y == 40, "door is enclosed by the tall seamless wall")
local room = lobby.FlagRoom1
assert(
	room.DoorArch.Size.X == room.RoomPrivacyWall.Size.X and room.DoorArch.CFrame.Position.Y + room.DoorArch.Size.Y / 2 == 22,
	"entrance header meets the ceiling without an oversized white block"
)
local gui = ctx.playerGui.LobbyUi
assert(
	gui.MissionGuide.Size.Y.Offset >= 58 and ctx.playerGui.LobbyTopUi.StatusBar:FindFirstChildOfClass("TextLabel").TextSize >= 24,
	"desktop header and guide are enlarged"
)
assert(not gui.OperationsNotice.Visible, "empty operator notice occupies no visible space")
rep:SetAttribute("OperationsNoticeJa", "Notice preview")
rep:SetAttribute("OperationsNoticeEn", "Notice preview")
-- Lune's generic attribute signals are inert; use the same refresh via input-mode change.
ctx.uis.LastInputTypeChanged:Fire()
rt:run(0.1)
assert(gui.OperationsNotice.Visible and gui.OperationsNotice.Text:find("Notice preview", 1, true), "operator notice can be updated while connected")
rep:SetAttribute("OperationsNoticeJa", "")
rep:SetAttribute("OperationsNoticeEn", "")
ctx.uis.LastInputTypeChanged:Fire()
rt:run(0.1)
assert(not gui.OperationsNotice.Visible, "clearing the notice hides it again")
local chat = rt.game:GetService("TextChatService")
assert(chat.ChatWindowConfiguration.WidthScale > 0.69 and chat.ChatWindowConfiguration.HeightScale > 0.54, "chat frame grows as well as its font")
local late = R.Instance.new("TextChannel")
late.Name, late.Parent = "Global", chat.TextChannels
chat.TextChannels.ChildAdded:Fire(late) -- Lune parenting does not emit this engine lifecycle event.
rt:run(0.1)
assert(not late.Parent and not chat.TextChannels:FindFirstChild("Global"), "late engine Global does not create an extra tab")
local gauge = rt:require(ctx, rep.ClientCommon.SkillGauge)
local g = gauge.create(R.Instance.new("Frame"))
gauge.update(g, 1, true, true, 0)
local arc = g.segments[1]
assert(arc.piece.Size.Y.Scale < 0.01 and arc.halo.Thickness < 3 and arc.halo.Color.G > 0.99, "white glow no longer looks like a thick colored ring")
local size = arc.piece.Size
gauge.update(g, 1, true, true, 0.5)
assert(arc.piece.Size == size and arc.halo.Transparency < 0.15, "max remains brilliant without changing size or flashing dark")
local world = rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyWorld)
for _, kind in { "private", "guild" } do
	local reserved = world.buildRoom({ kind = kind })
	assert(not reserved:FindFirstChild("WallPlinth"), "raised mismatched seam strip is gone")
	assert(
		reserved.RoomWall.Color == reserved.StoneSurround.Color and reserved.RoomWall.MaterialVariant == reserved.StoneSurround.MaterialVariant,
		"reserved room walls join the surrounding cover in one finish"
	)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS continuous interior, removed ring, white thin gauge, enlarged header/chat and live optional notice")
