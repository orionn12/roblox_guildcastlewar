--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
for _, model in R.deserializeModel(require("@lune/fs").readFile("assets/models/MedievalFountain.rbxm")) do
	model.Parent = rt.game.ReplicatedStorage.ArtAssets
end
local rep = rt.game.ReplicatedStorage
rt.requireInstance(rep.Shared.Net).setup()
local world = rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyWorld)
local lobby = world.build()
local room = lobby.FlagRoom1
local rims, area = {}, room.RoomCeiling.Size.X * room.RoomCeiling.Size.Z
for _, p in room:GetChildren() do
	if p.Name == "RoomRoofRim" then
		table.insert(rims, p)
		area += p.Size.X * p.Size.Z
		assert(p.Color == room.RoomCeiling.Color and p.MaterialVariant == room.RoomCeiling.MaterialVariant, "roof edges keep the same stone finish")
	end
end
assert(#rims == 4 and area == 72 * 48, "inner opening plus permanent roof edges completely cover the room and walls")
local player = rt:addPlayer("RoofViewer")
player:LoadCharacterAsync()
local ctx = rt:createClient(player)
local camera = rt:require(ctx, rep.BattleClientModules.CameraController)
local center = room:GetAttribute("Center")
local body = player.Character.HumanoidRootPart
body.Anchored = true
body.CFrame = R.CFrame.new(-95, 3, center.Z)
camera.setFocusImmediate(body.CFrame.Position)
camera.start()
rt:run(0.3)
assert(room.RoomCeiling.LocalTransparencyModifier == 0, "standing in the entrance no longer removes the whole room roof")
body.CFrame = R.CFrame.new(room:GetAttribute("CutawayCenter") + R.Vector3.new(0, 3, 0))
camera.setFocusImmediate(body.CFrame.Position)
rt:run(0.3)
assert(room.RoomCeiling.LocalTransparencyModifier == 1 and lobby.FlagRoom2.RoomCeiling.LocalTransparencyModifier == 0, "only the occupied interior opens")
for _, rim in rims do
	local ok, transparency = pcall(function()
		return rim.LocalTransparencyModifier
	end)
	assert(not ok or transparency < 1, "the roof above walls is retained")
end
local castle = rt.requireInstance(rt.game.ServerScriptService.BattlePreview.MapBuilder)
-- Lobby preview project places battle server modules under ServerScriptService.
local map = rt.requireInstance(rep.Shared.MapGen).generate(312202698)
local built = castle.build(map)
local root = built.folder
assert(not root:FindFirstChild("HallRoofBeam", true), "no wooden hall ceiling beams remain")
local bridge = root.Railings:FindFirstChild("BridgeRail", true)
local fence = root.Railings:FindFirstChild("CorridorRailPost", true)
assert(bridge and fence and bridge.MaterialVariant == "CastleFlagstone" and bridge.Color == fence.Color, "normal rails match the restored bridge finish")
assert(bridge.Color.R < 0.9, "the pure-white rail finish is gone")
local fountain = root:FindFirstChild("CastleFountain", true)
assert(fountain and not fountain:FindFirstChild("FlowingWaterJet", true), "stationary water column has been removed")
local flow = rt:require(ctx, rep.ClientCommon.FountainFlow)
flow.start()
flow.update(0.1)
local drops = fountain.AnimatedFountainWater:GetChildren()
assert(#drops >= 24 and #drops <= 72, "bounded water pool, including a lighter mobile layout")
local before = drops[1].CFrame.Position
flow.update(0.4)
assert((drops[1].CFrame.Position - before).Magnitude > 0.1, "water really moves rather than displaying a static object")
assert(flow.position(1, 0).Y < flow.position(0, 0).Y and flow.position(0.2, 0).Y > 0, "water rises, arcs outward, and falls back into the basin")
for _, p in drops do
	assert(not p.CanCollide and not p.CanQuery, "animated water never changes combat collision")
end
for _, part in fountain:GetDescendants() do
	if part:IsA("BasePart") then
		assert(not part.CanCollide and not part.CanQuery, "#356: 飾りの噴水は移動と攻撃を妨げない")
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS retained roof edges, entrance cutaway, restored stone rails, removed ceiling beams and genuinely moving fountain water")
