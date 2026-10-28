--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local player = rt:addPlayer("RoomEdges")
player:LoadCharacterAsync()
rt:run(0.5)
local rep = rt.game.ReplicatedStorage
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
store.get(player).starterChosen, store.get(player).tutorialDone = true, true
local ctx = rt:createClient(player)
rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
rt:run(1)
local lobby = rt.workspace.Lobby
local function covered(x: number, z: number): boolean
	for _, p in lobby:GetDescendants() do
		if p:IsA("BasePart") and p.CFrame.Position.Y == 23 then
			local pos = p.CFrame.Position
			if math.abs(x - pos.X) <= p.Size.X / 2 and math.abs(z - pos.Z) <= p.Size.Z / 2 then
				return true
			end
		end
	end
	return false
end
for _, sign in { -1, 1 } do
	for _, z in { 287, 289, 295, 299, 301, 330, 361, 379 } do
		for _, x in { 65, 90, 95, 125, 161, 164 } do
			assert(covered(sign * x, z), "continuous ceiling behind final guild rooms and beside practice room")
		end
	end
end
-- Test solid wall coverage at player height, not only a roof hiding a cavity.
for _, sign in { -1, 1 } do
	for _, z in { 297, 299, 320, 360, 381 } do
		for _, x in { 41, 65, 100, 140, 165 } do
			local solid = false
			for _, part in lobby:GetDescendants() do
				if part:IsA("BasePart") and part.CanCollide then
					local at = part.CFrame:PointToObjectSpace(R.Vector3.new(sign * x, 4, z))
					if math.abs(at.X) <= part.Size.X / 2 and math.abs(at.Y) <= part.Size.Y / 2 and math.abs(at.Z) <= part.Size.Z / 2 then
						solid = true
						break
					end
				end
			end
			assert(solid, "Practice side wings and entrance corners cannot be entered")
		end
	end
end
assert(not lobby.PracticeRoom:FindFirstChild("RoomCeiling"), "shared practice room stays open")
local guide = ctx.playerGui.ControllerGuide.ControllerMenuHint
assert(select(2, guide.Text:gsub("\n", "")) == 3, "each desktop command has its own line")
assert(guide.Size.X.Scale == 0 and guide.Size.X.Offset <= 230, "commands use a dedicated narrow column")
local mission = ctx.playerGui.LobbyUi.MissionGuide
assert(mission.Size.X.Scale == 0 and not mission.TextScaled, "mission width follows measured text, not a wide fixed frame")
assert(mission.Size.X.Offset <= 1280 - 290, "mission leaves space for command column")
local chat = rt.game:GetService("TextChatService")
assert(chat.ChatWindowConfiguration.WidthScale == 2, "desktop chat uses an enlargement multiplier, not a viewport fraction")
assert(chat.ChatWindowConfiguration.HeightScale >= 1, "desktop messages no longer shrink vertically")
local camera = rt:require(ctx, rep.BattleClientModules.CameraController)
local body = player.Character.HumanoidRootPart
body.Anchored = true
local room = lobby.FlagRoom8
body.CFrame = R.CFrame.new(room:GetAttribute("CutawayCenter") + R.Vector3.new(0, 3, 20))
camera.setFocusImmediate(body.CFrame.Position)
rt:run(0.4)
for _, p in room:GetChildren() do
	if p.Name == "RoomRoofRim" then
		local ok, value = pcall(function()
			return p.LocalTransparencyModifier
		end)
		assert(not ok or value == 0, "roof above the room walls never fades at southern edge")
	end
end
local builder = rt.requireInstance(rt.game.ServerScriptService.BattlePreview.MapBuilder)
local gen = rt.requireInstance(rep.Shared.MapGen)
for _, seed in { 1, 42, 312202698 } do
	local built = builder.build(gen.generate(seed))
	local root = built.folder
	local water = root.Water.CanalWater
	local z = water.CFrame.Position.Z
	for _, wall in root.Walls:GetChildren() do
		if wall.Name == "Wall" then
			local pos = wall.CFrame.Position
			assert(pos.Z + wall.Size.Z / 2 <= z - 3.49 or pos.Z - wall.Size.Z / 2 >= z + 3.49, "wall faces stay outside the canal")
		end
	end
	assert(not root:FindFirstChild("SymbolLightColumn", true), "symbol light column removed")
	assert(not root.Props.SymbolShrine:FindFirstChild("BalustradeBase", true), "non-colliding fence behind symbol removed")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS continuous practice wings and roof rims, vertical controls, fitted mission, enlarged chat and clear canal across three seeds")
