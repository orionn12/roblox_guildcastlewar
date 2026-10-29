--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local fs = require("@lune/fs")
local rt = Runtime.new({ live = true, jobId = "castle-refresh" })
rt:mountProject("lobby.project.json")
local rep = rt.game.ReplicatedStorage
for _, path in { "ApprovedSets", "CastleMaterials", "CastleNature", "CastleFurniture", "CastleFurnitureDetailed", "MedievalFountain" } do
	for _, model in R.deserializeModel(fs.readFile("assets/models/" .. path .. ".rbxm")) do
		model.Parent = rep.ArtAssets
	end
end
rt:runServerScript("Lobby")
rt:run(1)
assert(#rt.errors == 0, table.concat(rt.errors, string.char(10)))
local lobby = rt.workspace.Lobby
assert(lobby.RedCarpet.CFrame.Position.Z + lobby.RedCarpet.Size.Z / 2 >= 300, "continuous carpet reaches the relocated training room")
local adminLayout = rt.requireInstance(rep.Shared.AdminLayout)
assert(math.abs(adminLayout.HallDoor.X) > lobby.RedCarpet.Size.X / 2 + 3, "portal is beside the carpet, not over it")
for _, p in lobby:GetDescendants() do
	assert(
		p.Name ~= "RoofBeam" and p.Name ~= "RoomCeilingBeam" and p.Name ~= "TallWindow" and p.Name ~= "WindowArchStone",
		"removed ceiling timbers and wall ornaments"
	)
end
for i = 1, 16 do
	local roof = lobby["FlagRoom" .. i].RoomCeiling
	assert(
		roof.Size.X == 64 and roof.Size.Z == 44 and lobby["FlagRoom" .. i]:FindFirstChild("RoomRoofRim"),
		"inner cover opens while the roof over the walls remains"
	)
	assert(roof.Material == lobby.CastleFloor.Material and roof.Color == lobby.CastleFloor.Color, "roof matches masonry")
end
local player = rt:addPlayer("CastleViewer")
player:LoadCharacterAsync()
local ctx = rt:createClient(player)
local controller = rt:require(ctx, rep.BattleClientModules.CameraController)
local layout = rt.requireInstance(rep.Shared.LobbyLayout)
local root = player.Character.HumanoidRootPart
root.Anchored = true
local position = layout.roomCenter(1) + R.Vector3.new(0, 3, 0)
root.CFrame = R.CFrame.new(position)
controller.setFocusImmediate(position)
controller.start()
rt:run(0.4, 0.05)
assert(lobby.FlagRoom1.RoomCeiling.LocalTransparencyModifier == 1, "occupied room opens fully")
assert(lobby.FlagRoom2.RoomCeiling.LocalTransparencyModifier == 0, "adjacent room stays covered")
root.CFrame = R.CFrame.new(0, 3, 0)
controller.setFocusImmediate(R.Vector3.new(0, 3, 0))
rt:run(0.4, 0.05)
assert(lobby.FlagRoom1.RoomCeiling.LocalTransparencyModifier == 0, "leaving restores the full stone cover")
local gaugeModule = rt:require(ctx, rep.ClientCommon.SkillGauge)
local gui = R.Instance.new("Frame")
local gauge = gaugeModule.create(gui)
gaugeModule.update(gauge, 1, true, true, 0)
local segment = gauge.segments[1]
local size, thick, halo, color = segment.piece.Size, segment.glow.Thickness, segment.halo.Thickness, segment.piece.BackgroundColor3
gaugeModule.update(gauge, 1, true, true, 200)
assert(
	segment.piece.Size == size and segment.glow.Thickness == thick and segment.halo.Thickness == halo and segment.piece.BackgroundColor3 == color,
	"full gauge never pulses, changes width or cycles rainbow hues"
)
assert(color.G > 0.7 and color.R > color.B, "full red gauge has a white-hot red core")
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local state = rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient.State)
local travel = rt:require(ctx, rep.ClientCommon.TravelScreen)
travel.start()
state.profile, state.board = {}, {}
local net = rt.requireInstance(rep.Shared.Net)
local succeeds, calls = false, 0
net.func("LobbyRequest").OnServerInvoke = function(_, action)
	assert(action == "sortie" and travel.visible(), "hint is visible before the server request begins")
	calls += 1
	return { ok = succeeds }
end
local screen = ui.screen("DepartureTimingTest")
rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient.BoardPanel).open(screen)
local depart = screen:FindFirstChild("SortieButton", true)
assert(depart, "departure button exists")
rt:click(depart)
assert(calls == 1 and not travel.visible(), "failed departure dismisses the hint")
succeeds = true
rt:click(depart)
local hint = player.PlayerGui:FindFirstChild("TravelHint")
assert(calls == 2 and hint, "successful request retains its hint")
net.event("TravelScreen"):FireClient(player, true)
assert(player.PlayerGui:FindFirstChild("TravelHint") == hint, "server confirmation does not replace or flicker the hint")
local castle = R.Instance.new("Folder")
castle.Name, castle.Parent = "Castle", rt.workspace
net.event("BattleState"):FireClient(player, { phase = "running" })
assert(not travel.visible(), "battle scene readiness dismisses the loading art, including Studio's local preview")
castle:Destroy()
local world = rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyWorld)
lobby:Destroy()
player.UserId = 3844597244
for _, kind in { "guild", "private" } do
	local room = world.buildRoom({ kind = kind })
	player.Character:PivotTo(R.CFrame.new(adminLayout.doorFor(kind)))
	assert(not rt:invokeServer("AdminRoom", player, "enter"), "even an admin cannot enter management from a reserved room")
	rt:run(0.6)
	assert(not room:FindFirstChild("DoorLintel") and not room:FindFirstChild("RoofBeam"), "reserved room has no exterior doorway or ceiling timber")
	assert(room.Ground.Material == room.RoomFloor.Material and room.Ground.Color == room.RoomFloor.Color, "outside is stone, not grass")
	assert(
		room.RoomCollisionCeiling.CanCollide and room.RoomCollisionCeiling.Transparency == 1,
		"invisible ceiling prevents jumping over the sealed walls using furniture"
	)
	for _, direction in { R.Vector3.new(0, 0, 100), R.Vector3.new(0, 0, -100), R.Vector3.new(100, 0, 0), R.Vector3.new(-100, 0, 0) } do
		local hit = rt.workspace:Raycast(R.Vector3.new(0, 5, 0), direction, { FilterDescendantsInstances = { room } })
		assert(hit and hit.Instance.CanCollide, "all four exits are sealed in " .. kind)
	end
	room:Destroy()
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS castle refresh: stone rooms, isolated cutaway, fixed gauge and immediate departure/failure recovery")
