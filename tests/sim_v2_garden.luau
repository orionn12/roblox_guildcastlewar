--!strict
local Runtime = require("./sim/Runtime")
local mapGen = require("../src/shared/MapGen")
local config = require("../src/shared/Config")
local R = require("@lune/roblox")
local fs = require("@lune/fs")
local previous = mapGen.defaultParams()
previous.height, previous.minDistance, previous.maxDistance = 12, 11, 22
local oldDistance, newDistance = 0, 0
for seed = 1, 500 do
	local old = mapGen.generate(seed, previous)
	local map = mapGen.generate(seed)
	assert(map.width == 9 and map.height == 8 and map.symbol.y == 8, "9 by 8 with the altar in the back row")
	assert(map.stats.routes >= 2 and map.stats.bridges >= 2 and #map.entrances > 0, "two routes and crossings")
	assert(map.stats.distance >= 8 and map.stats.distance <= 15, "path length within V2 bounds")
	oldDistance += old.stats.distance
	newDistance += map.stats.distance
end
assert(newDistance / oldDistance > 0.60 and newDistance / oldDistance < 0.75, "routes shortened in proportion to the depth")
print(string.format("500 seeds shortest route mean %.3f -> %.3f cells", oldDistance / 500, newDistance / 500))
assert(config.UniverseId == 10789224653, "V2 only")
local function prepare(name: string)
	local rt = Runtime.new()
	rt:mountProject(name .. ".project.json")
	for _, file in { "ApprovedSets", "MedievalFountain" } do
		for _, model in R.deserializeModel(fs.readFile("assets/models/" .. file .. ".rbxm")) do
			model.Parent = rt.game.ReplicatedStorage.ArtAssets
		end
	end
	return rt
end
local function garden(root: any, limit: number)
	local count = 0
	for _, p in root.LightGarden:GetDescendants() do
		if p:IsA("BasePart") then
			count += 1
			assert(p.Anchored and not p.CanQuery and not p.CanTouch and not p.CanCollide, p.Name)
		end
	end
	assert(count > 40 and count <= limit, tostring(count))
	assert(root.LightGarden:FindFirstChild("CompassStar") and root.LightGarden:FindFirstChild("GardenSilk"), "shared motifs")
	print(root:GetAttribute("RoomKind") or root.Name, count)
end
local battle = prepare("battle")
local navigation = battle.requireInstance(battle.game.ServerScriptService.Battle.BotNavigation)
local center = R.Vector3.new(0, 3, -300)
for i, delta in { { 10, -18 }, { -18, -18 }, { 18, 18 }, { -18, 0 }, { 18, 0 }, { 0, 18 } } do
	local pos = center + R.Vector3.new(delta[1], 0, delta[2])
	local goal = navigation.retreat(pos, pos + (pos - center).Unit * 8, center, 40, i)
	assert(
		(goal - pos).Magnitude > 3 and math.abs(goal.X) <= 16 and math.abs(goal.Z - center.Z) <= 16,
		"wall and corner retreat stays inside and makes progress"
	)
end
local open = center + R.Vector3.new(8, 0, 0)
assert(navigation.retreat(center, open, center, 40, 1) == open, "open retreat keeps its original destination")
local build = battle.requireInstance(battle.game.ServerScriptService.Battle.MapBuilder).build
local castle = build(mapGen.generate(42)).folder
-- 室内で巡回地点付近に残るケース。北西のマジシャンの位置を含め、四辺と角から歩いて移れること。
-- 角の柱は半幅1.5、兵士の半径は2。実際に立てる角の座標は中心から16まで。
for _, delta in { { -10, -10 }, { 10, -18 }, { 16, 16 }, { -16, -16 }, { -16, 16 }, { 16, -16 }, { -18, 0 }, { 18, 0 }, { 0, 18 }, { 0, -18 } } do
	local pos = center + R.Vector3.new(delta[1], 0, delta[2])
	local goal = navigation.safeGoal(pos, navigation.roomStep(pos, center, 40))
	assert((goal - pos).Magnitude >= 6 and math.abs(goal.X) <= 16 and math.abs(goal.Z - center.Z) <= 16, "room escape moves away inside the walls")
	local step = navigation.next({}, pos, goal, 6)
	assert(step and (step - pos).Magnitude > 2, "reachable path from room patrol position")
end
garden(castle, 960)
local faces = 0
for _, item in castle.Props.Keepheart:GetChildren() do
	if item.Name == "CrystalFacet" then
		faces += 1
		assert(item.Anchored and not item.CanCollide and not item.CanQuery and not item.CanTouch, "facets are purely decorative")
	end
end
assert(faces == 8 and castle.Props.Keepheart.CanCollide, "one solid core under eight facets")
local fountain = castle:FindFirstChild("FountainCollider", true)
assert(fountain.CanCollide and fountain.BasinMist.WaterGlints.Rate <= 14, "fountain preserves wall with limited particles")
assert(#battle.errors == 0, table.concat(battle.errors, "\n"))
local world = battle.requireInstance(battle.game.ServerScriptService.LobbyPreview.LobbyWorld)
garden(world.build(), 1050)
local personal = world.buildRoom({ kind = "private" })
garden(personal, 480)
local color = personal.Carpet.Color
local guild = world.buildRoom({ kind = "guild" })
garden(guild, 480)
assert(color ~= guild.Carpet.Color and guild:FindFirstChild("GuildRecordBoard"), "rooms have separate colors and retain the guild board")
assert(#battle.errors == 0, table.concat(battle.errors, "\n"))
print("PASS V2 castle dimensions, passages, non-interactive decorations, water and rooms")
