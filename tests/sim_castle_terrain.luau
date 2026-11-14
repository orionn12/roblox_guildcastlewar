--!strict
local Runtime = require("./sim/Runtime")
local MapGen = require("../src/shared/MapGen")
local MapGeometry = require("../src/shared/MapGeometry")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local builder = rt.requireInstance(rt.game:GetService("ServerScriptService").Battle.MapBuilder)
for seed = 1, 500 do
	local map = MapGen.generate(seed)
	assert(MapGen.check(map, MapGen.defaultParams()), "generation constraints")
	assert(map.stats.bridges >= 2, "two independent canal crossings")
	local railed = 0
	for _, cell in map.cells do
		if cell.feature == "railed" then
			railed += 1
			assert(
				cell.y > 1 and cell.y ~= math.floor(map.height / 2) and cell.y ~= math.floor(map.height / 2) + 1,
				"手すりの通路は出撃地点/水路に重ならない"
			)
		end
	end
	assert(railed >= 4 and railed <= 7, "手すりの専用通路がある")
end
for _, seed in { 1, 42, 777, 2024, 99999 } do
	local map = MapGen.generate(seed)
	local built = builder.build(map)
	local castle = built.folder
	assert(castle:GetAttribute("BridgeCount") == map.stats.bridges, "logical and physical bridges agree")
	local steps, platforms, bridges = 0, 0, 0
	for _, p in castle.HighGrounds:GetChildren() do
		if p.Name == "StairStep" then
			steps += 1
			assert(p.Size.X >= 5, "stairs accommodate a character")
		elseif p.Name == "HighGround" then
			platforms += 1
		elseif p.Name == "CanalBridge" then
			bridges += 1
			for _, barrier in castle.WaterBarriers:GetChildren() do
				local distance = math.abs(p.CFrame.Position.X - barrier.CFrame.Position.X)
				assert(distance >= (p.Size.X + barrier.Size.X) / 2 - 0.01, "water barrier leaves bridge open")
			end
		end
	end
	-- 城内の高台は入口ごとに12段。外周の城壁通路とその40段の階段は撤去。
	assert(platforms == map.stats.highGrounds, `high ground cells ({platforms} / {map.stats.highGrounds})`)
	assert(steps >= platforms * 2 * 12 and steps % 12 == 0, `each high ground has stairs at its entrances ({steps})`)
	for _, p in castle.HighGrounds:GetChildren() do
		if p.Name == "HighGround" then
			assert(p.Size.X >= 16 and p.Size.Z >= 16, "high ground is a wide plaza, not a small block")
		end
	end
	assert(bridges >= 2 and #castle.Railings:GetChildren() > 0, "bridges and protective rails exist")
	assert(not castle:FindFirstChild("WallWalk", true) and not castle:FindFirstChild("WallWalkRail", true), "outer wall walks and rails are removed")
	local half = map.width * built.dims.cellSize / 2
	local params = { FilterType = roblox.Enum.RaycastFilterType.Include, FilterDescendantsInstances = { castle.Walls } }
	for row = 1, map.height do
		for _, side in { -1, 1 } do
			for _, height in { 3, 8 } do
				local origin = roblox.Vector3.new(side * (half - 3), height, -(row - 0.5) * built.dims.cellSize)
				assert(
					rt.workspace:Raycast(origin, roblox.Vector3.new(side * 6, 0, 0), params),
					"outer wall closes the left/right boundary at ground and plateau height"
				)
			end
		end
	end
	-- #176：出撃は草の上ではなく出撃の間（石の床・入口ごとの赤い絨毯）から
	assert(castle.Floors.StartFloor.Material ~= roblox.Enum.Material.Grass, "出撃の間の床は石")
	local hall = castle:FindFirstChild("DeployHall")
	local carpets = 0
	for _, item in (if hall then hall:GetChildren() else {}) do
		if item.Name == "DeployCarpet" then
			carpets += 1
		end
	end
	assert(carpets == 0, "Battle entrances have no carpets")
	assert(hall:FindFirstChild("BrazierFire") and hall:FindFirstChild("HallBanner"), "出撃の間のかがり火と旗")
	for row = 1, map.height do
		for _, side in { -1, 1 } do
			local column = if side < 0 then 1 else map.width
			local cell = MapGen.cell(map, column, row)
			if cell and cell.feature == "highground" then
				local _, z = MapGeometry.cellCenter(built.dims, column, row)
				assert(
					rt.workspace:Raycast(
						roblox.Vector3.new(side * (half - 3), 10, z),
						roblox.Vector3.new(0, -6, 0),
						{ FilterDescendantsInstances = { castle.HighGrounds } }
					),
					"Outer plateaus meet the wall without a recessed gap"
				)
			end
		end
	end
	local water = castle.Water.CanalWater
	assert(not water.CanCollide and not water.CanQuery, "decorative water does not stop projectiles")
	local fenceWindows = 0
	for _, cell in map.cells do
		if cell.feature ~= "railed" then
			continue
		end
		local pieces = {}
		for _, rail in castle.Railings:GetChildren() do
			if rail:GetAttribute("RailedCell") == `{cell.x},{cell.y}` then
				table.insert(pieces, rail)
			end
		end
		-- 10/21: long fences can occupy several closed sides of a cell.
		local blockers, lowRails = 0, 0
		for _, piece in pieces do
			if piece.Name == "CorridorRailBlocker" then
				blockers += 1
				assert(piece.Transparency == 1 and piece.CanCollide, "人を止める見えない壁")
			elseif piece.Name == "CorridorRail" then
				lowRails += 1
				assert(piece.CFrame.Position.Y + piece.Size.Y / 2 <= 3.5, "柵は腰の高さまで（低い）")
				local yaw = math.abs(piece.Size.X - piece.Size.Z)
				assert(yaw > 1, "柵は斜めにしない（壁に沿う）")
				assert(math.max(piece.Size.X, piece.Size.Z) >= 32, "fence fills most of its wall span")
			end
		end
		-- 四方が開いたマスには閉じた壁がないので柵の窓を作らない
		assert(blockers >= 0 and blockers <= 3 and lowRails == blockers * 2, `up to three fenced sides, two rails per side ({blockers}/{lowRails})`)
		if blockers > 0 then
			fenceWindows += 1
		end
		local dims = built.dims
		local x, z = MapGeometry.cellCenter(dims, cell.x, cell.y)
		local params = { FilterType = roblox.Enum.RaycastFilterType.Include, FilterDescendantsInstances = pieces }
		for _, direction in { roblox.Vector3.new(1, 0, 0), roblox.Vector3.new(-1, 0, 0), roblox.Vector3.new(0, 0, 1), roblox.Vector3.new(0, 0, -1) } do
			assert(
				rt.workspace:Raycast(roblox.Vector3.new(x, 1, z), direction * (dims.cellSize / 2 - 2), params) == nil,
				"縦横の中心通路を閉じない（柵はマスの縁の壁にある）"
			)
		end
	end
	assert(fenceWindows >= 3, `柵越しに撃ち合える場所が城に3か所以上（{fenceWindows}）`)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 城500種の経路・橋、城内階段・外周通路撤去・左右の外壁、5種の実地形整合性 OK")
