--!strict
-- MapGen の結果から城を組み立てる（設計書 4.6）。
-- 戦闘判定の部品に、中世の石造りの壁・門・塔・舗装の装飾を重ねる。
-- 決まりごと：マスの中心を通る十字（上下左右の通り道）には障害物を置かない。
--            （bot の移動と、門の位置をマスの辺の中央にそろえるため）

local CollectionService = game:GetService("CollectionService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapGen = require(Shared.MapGen)
local MapGeometry = require(Shared.MapGeometry)
local Rng = require(Shared.Rng)
local WorldText = require(Shared.WorldText)
local MedievalArt = require(script.Parent.Parent.Common.MedievalArt)
local CastleTerrain = require(script.Parent.CastleTerrain)

export type Built = {
	folder: Folder,
	dims: MapGeometry.Dims,
	startSpawns: { CFrame },
	ownerSpawns: { CFrame },
	symbol: BasePart,
	symbolPosition: Vector3,
	flagParts: { BasePart },
	flagLabels: { TextLabel },
	banners: { MedievalArt.Banner }, -- 城主の旗（象徴の横・四隅の塔）
}

local MapBuilder = {}

local COLORS = {
	floor = Color3.fromRGB(96, 92, 88),
	floorHall = Color3.fromRGB(120, 108, 92),
	floorStart = Color3.fromRGB(146, 134, 114), -- 出撃の間の石の床（#176：草の上から始めない）
	floorSymbol = Color3.fromRGB(50, 57, 69),
	wall = Color3.fromRGB(176, 168, 152),
	pillar = Color3.fromRGB(140, 132, 120),
	gate = Color3.fromRGB(120, 84, 52),
	high = Color3.fromRGB(150, 140, 120),
	crate = Color3.fromRGB(150, 110, 70),
	trim = Color3.fromRGB(220, 180, 70),
}

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function wall(parent: Instance, size: Vector3, cf: CFrame, color: Color3?): Part
	local p = part(parent, "Wall", size, cf, color or COLORS.wall, Enum.Material.Brick)
	CollectionService:AddTag(p, "CastleWall")
	return p
end

local function newFolder(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- 辺の壁（open = なし、gate = 狭い門、nil = 壁）
-- center：辺の中心、alongX：辺が x 方向に伸びるか
local function buildEdge(parent: Instance, edge: MapGen.EdgeType?, center: Vector3, alongX: boolean, S: number, H: number)
	local T = 2
	local function segment(offset: number, length: number)
		local pos = center + (if alongX then Vector3.new(offset, 0, 0) else Vector3.new(0, 0, offset))
		local size = if alongX then Vector3.new(length, H, T) else Vector3.new(T, H, length)
		wall(parent, size, CFrame.new(pos + Vector3.new(0, H / 2, 0)))
	end
	if edge == nil then
		segment(0, S)
	elseif edge == "gate" then
		local gw = Config.Map.GateWidth
		local side = (S - gw) / 2
		segment(-(gw / 2 + side / 2), side)
		segment(gw / 2 + side / 2, side)
		-- 門の上の梁と柱（見た目で「狭い門」と分かるように）
		local beamSize = if alongX then Vector3.new(gw + 2, 2, T + 1) else Vector3.new(T + 1, 2, gw + 2)
		part(parent, "GateBeam", beamSize, CFrame.new(center + Vector3.new(0, H + 1, 0)), COLORS.wall, Enum.Material.Cobblestone)
		for _, s in { -1, 1 } do
			local off = s * (gw / 2 + 0.75)
			local pos = center + (if alongX then Vector3.new(off, H / 2 + 1, 0) else Vector3.new(0, H / 2 + 1, off))
			part(
				parent,
				"GatePost",
				Vector3.new(1.5, H + 2, 1.5) + (if alongX then Vector3.new(0, 0, T) else Vector3.new(T, 0, 0)),
				CFrame.new(pos),
				COLORS.gate,
				Enum.Material.Wood
			)
		end
	end
end

-- 城のフラッグ（ラグナロクオンライン風の大旗。MedievalArt.banner）。表と裏の名前と、布を返す
local function makeFlag(parent: Instance, base: Vector3, scale: number): (MedievalArt.Banner, BasePart, { TextLabel })
	-- 布は南（出撃側）から見えるように、横向き（X 方向）に張る
	local banner = MedievalArt.banner(parent, CFrame.new(base), scale)
	MedievalArt.setBanner(banner, nil)
	for _, label in banner.names do
		WorldText.set(label, "world.vacant")
	end
	return banner, banner.cloth[1], banner.names
end

function MapBuilder.build(map: MapGen.Map): Built
	local old = workspace:FindFirstChild("Castle")
	if old then
		old:Destroy()
	end
	local root = newFolder(workspace, "Castle")
	root:SetAttribute("Seed", map.seed)
	local walls = newFolder(root, "Walls")
	local floors = newFolder(root, "Floors")
	local props = newFolder(root, "Props")
	-- 階段で登れる城内の高台。遠距離攻撃を通すため壁とは別のフォルダ。
	local highFolder = newFolder(root, "HighGrounds")

	local S = Config.Map.CellSize
	local H = Config.Map.WallHeight
	local dims: MapGeometry.Dims =
		{ width = map.width, height = map.height, cellSize = S, startDepth = Config.Map.StartDepth, plazaDepth = Config.Map.PlazaDepth }
	local W, Ht = map.width, map.height
	local minX, maxX, minZ, maxZ = MapGeometry.bounds(dims)
	local northZ = -map.height * S -- 最上段の北の端（ここより北が城主の復活広場）
	local rng = Rng.new(map.seed + 17)

	local function center(x: number, y: number): Vector3
		local cx, cz = MapGeometry.cellCenter(dims, x, y)
		return Vector3.new(cx, 0, cz)
	end

	-- 床
	for y = 1, Ht do
		for x = 1, W do
			local c = MapGen.cell(map, x, y) :: MapGen.Cell
			local color = if c.feature == "hall" then COLORS.floorHall elseif c.feature == "symbol" then COLORS.floorSymbol else COLORS.floor
			local material = if c.feature == "symbol" then Enum.Material.Marble else Enum.Material.Slate
			local f = part(floors, `Floor_{x}_{y}`, Vector3.new(S, 2, S), CFrame.new(center(x, y) - Vector3.new(0, 1, 0)), color, material)
			f:SetAttribute("CellX", x)
			f:SetAttribute("CellY", y)
			f:SetAttribute("Feature", c.feature)
		end
	end
	part(
		floors,
		"StartFloor",
		Vector3.new(maxX - minX, 2, Config.Map.StartDepth),
		CFrame.new(0, -1, Config.Map.StartDepth / 2),
		COLORS.floorStart,
		Enum.Material.Slate
	)
	-- 城の外側の地面（見た目用）
	part(
		floors,
		"Ground",
		Vector3.new((maxX - minX) + 700, 1, (maxZ - minZ) + 700),
		CFrame.new(0, -2.6, (maxZ + minZ) / 2),
		Color3.fromRGB(70, 110, 60),
		Enum.Material.Grass
	)

	-- 柵の窓（2026-10-20 会社決定で作り直し）：柵のマスごとに、閉じた壁を1つ選び、
	-- その壁の真ん中を低い柵にする。人は通れないが攻撃は通る＝柵越しに撃ち合える場所
	local fenceEdges: { [string]: { x: number, y: number } } = {}
	local fencePlans: { { center: Vector3, alongX: boolean, cell: string, span: number } } = {}
	local function usableNeighbor(x: number, y: number): boolean
		local c = MapGen.cell(map, x, y)
		return c ~= nil and c.feature ~= "highground" and c.feature ~= "symbol"
	end
	for y = 1, Ht do
		for x = 1, W do
			local c = MapGen.cell(map, x, y) :: MapGen.Cell
			if c.feature == "railed" then
				local steps: { { dx: number, dy: number, axis: string, ex: number, ey: number } } = {
					{ dx = 0, dy = 1, axis = "NS", ex = x, ey = y },
					{ dx = 1, dy = 0, axis = "EW", ex = x, ey = y },
					{ dx = 0, dy = -1, axis = "NS", ex = x, ey = y - 1 },
					{ dx = -1, dy = 0, axis = "EW", ex = x - 1, ey = y },
				}
				local chosen = 0
				local edgeLimit = 1 + (x + y + map.seed) % 3
				for _, step in steps do
					local nx, ny = x + step.dx, y + step.dy
					local key = `{step.axis}:{step.ex}:{step.ey}`
					if usableNeighbor(nx, ny) and MapGen.edge(map, x, y, nx, ny) == nil and not fenceEdges[key] then
						fenceEdges[key] = { x = x, y = y }
						chosen += 1
						if chosen >= edgeLimit then
							break
						end
					end
				end
			end
		end
	end
	local function buildFenceEdge(key: string, center: Vector3, alongX: boolean, height: number)
		-- 両側の壁（ブロック）はそのまま、真ん中だけ空けて柵を入れる
		local owner = fenceEdges[key]
		local span = S - ({ 4, 8, 2 })[(owner.x + owner.y + map.seed) % 3 + 1]
		local side = (S - span) / 2
		for _, sign in { -1, 1 } do
			local offset = sign * (span / 2 + side / 2)
			local pos = center + (if alongX then Vector3.new(offset, 0, 0) else Vector3.new(0, 0, offset))
			local size = if alongX then Vector3.new(side, height, 2) else Vector3.new(2, height, side)
			wall(walls, size, CFrame.new(pos + Vector3.new(0, height / 2, 0)))
		end
		table.insert(fencePlans, { center = center, alongX = alongX, cell = `{owner.x},{owner.y}`, span = span })
	end

	-- 辺（南北方向の辺：y と y+1 の間。y=0 はスタート地点との境目、y=Ht は北の外壁）
	for y = 0, Ht do
		for x = 1, W do
			local cx = (MapGeometry.cellCenter(dims, x, 1))
			local pos = Vector3.new(cx, 0, -y * S)
			local e: MapGen.EdgeType? = if y == Ht then nil else MapGen.edge(map, x, y, x, y + 1)
			local a, b = MapGen.cell(map, x, y), MapGen.cell(map, x, y + 1)
			local elevated = y > 0 and y < Ht and ((a and a.feature == "highground") or (b and b.feature == "highground"))
			local edgeHeight = if elevated and (x + y + map.seed) % 3 ~= 0 then CastleTerrain.PLATEAU_HEIGHT else H
			if fenceEdges[`NS:{x}:{y}`] then
				buildFenceEdge(`NS:{x}:{y}`, pos, true, edgeHeight)
			else
				buildEdge(walls, e, pos, true, S, edgeHeight)
			end
		end
	end
	-- 東西方向の辺
	for y = 1, Ht do
		for x = 0, W do
			local _, cz = MapGeometry.cellCenter(dims, 1, y)
			local bx = minX + x * S
			local e: MapGen.EdgeType? = if x == 0 or x == W then nil else MapGen.edge(map, x, y, x + 1, y)
			local a, b = MapGen.cell(map, x, y), MapGen.cell(map, x + 1, y)
			local elevated = x > 0 and x < W and ((a and a.feature == "highground") or (b and b.feature == "highground"))
			local edgeHeight = if elevated and (x + y + map.seed) % 3 ~= 0 then CastleTerrain.PLATEAU_HEIGHT else H
			if fenceEdges[`EW:{x}:{y}`] then
				buildFenceEdge(`EW:{x}:{y}`, Vector3.new(bx, 0, cz), false, edgeHeight)
			else
				buildEdge(walls, e, Vector3.new(bx, 0, cz), false, S, edgeHeight)
			end
		end
	end
	-- 角の柱
	for y = 0, Ht do
		for x = 0, W do
			part(walls, "Pillar", Vector3.new(3, H + 1, 3), CFrame.new(minX + x * S, (H + 1) / 2, -y * S), COLORS.pillar, Enum.Material.Cobblestone)
		end
	end
	-- スタート地点の囲い（出撃の間の壁）
	local sd = Config.Map.StartDepth
	wall(walls, Vector3.new(2, H, sd), CFrame.new(minX, H / 2, sd / 2))
	wall(walls, Vector3.new(2, H, sd), CFrame.new(maxX, H / 2, sd / 2))
	wall(walls, Vector3.new(maxX - minX + 2, H, 2), CFrame.new(0, H / 2, sd))
	-- 出撃の間（#176）：城の入口ごとに、奥の壁から入口まで赤い絨毯
	local hall = newFolder(root, "DeployHall")
	for _, ex in map.entrances do
		local cx = (MapGeometry.cellCenter(dims, ex, 1))
		local runner =
			part(hall, "DeployCarpet", Vector3.new(7, 0.12, sd - 4), CFrame.new(cx, 0.07, sd / 2 + 1), Color3.fromRGB(130, 28, 38), Enum.Material.Fabric)
		runner.CanCollide, runner.CanQuery = false, false
		for _, side in { -1, 1 } do
			local border = part(
				hall,
				"DeployCarpetBorder",
				Vector3.new(0.35, 0.14, sd - 4),
				CFrame.new(cx + side * 3.3, 0.08, sd / 2 + 1),
				Color3.fromRGB(185, 145, 67),
				Enum.Material.Fabric
			)
			border.CanCollide, border.CanQuery = false, false
		end
	end
	MedievalArt.deployHall(hall, minX, maxX, sd, H)

	-- マスの飾り（十字の通り道は空ける：四隅の区画だけに置く）
	local quadrants = { Vector2.new(1, 1), Vector2.new(-1, 1), Vector2.new(1, -1), Vector2.new(-1, -1) }
	local rails = CastleTerrain.build(root, highFolder, map, dims)
	-- 柵の窓の柵本体：腰の高さの低い柵（見た目）と、人だけを止める見えない壁。どちらも Railings に入れ、
	-- 攻撃の当たり判定（CombatService）は Railings を通り抜ける
	for _, plan in fencePlans do
		local along = plan.alongX
		local length = plan.span + 1
		local railSize = if along then Vector3.new(length, 0.35, 0.9) else Vector3.new(0.9, 0.35, length)
		for _, y in { 1.2, 2.6 } do
			local railPart =
				part(rails, "CorridorRail", railSize, CFrame.new(plan.center + Vector3.new(0, y, 0)), Color3.fromRGB(185, 177, 158), Enum.Material.Cobblestone)
			railPart:SetAttribute("RailedCell", plan.cell)
		end
		for i = -2, 2 do
			local offset = i * plan.span / 4
			local postPos = plan.center + (if along then Vector3.new(offset, 1.6, 0) else Vector3.new(0, 1.6, offset))
			local post = part(rails, "CorridorRailPost", Vector3.new(1.3, 3.2, 1.3), CFrame.new(postPos), COLORS.pillar, Enum.Material.Cobblestone)
			post:SetAttribute("RailedCell", plan.cell)
			for _, trim in { { name = "FenceFoot", y = 0.2, height = 0.45 }, { name = "FenceCrown", y = 3.3, height = 0.3 } } do
				local piece = part(
					rails,
					trim.name,
					Vector3.new(1.35, trim.height, 1.35),
					CFrame.new(postPos + Vector3.new(0, trim.y - 1.6, 0)),
					Color3.fromRGB(157, 140, 105),
					Enum.Material.Limestone
				)
				piece.CanCollide, piece.CanQuery, piece.CanTouch = false, false, false
			end
		end
		local blockerSize = if along then Vector3.new(length, 12, 1) else Vector3.new(1, 12, length)
		local blocker =
			part(rails, "CorridorRailBlocker", blockerSize, CFrame.new(plan.center + Vector3.new(0, 6, 0)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
		blocker.Transparency = 1
		blocker:SetAttribute("RailedCell", plan.cell)
	end
	local Q = S / 2 - 7 -- 四隅の区画の中心までの距離
	for y = 1, Ht do
		for x = 1, W do
			local c = MapGen.cell(map, x, y) :: MapGen.Cell
			local base = center(x, y)
			if c.feature == "highground" then
				-- マスまるごとの高台（入口ごとに階段。2026-10-08 ユーザー指示で広く）
				local _skip = rng:int(1, 4) -- 以前の四隅の選び方の乱数を消費して、ほかの飾りの並びを変えない
				CastleTerrain.plateau(highFolder, rails, map, dims, x, y)
			elseif c.feature == "hall" then
				for _, q in quadrants do
					if rng:chance(0.6) then
						local pos = base + Vector3.new(q.X * Q, 2, q.Y * Q)
						part(props, "Cover", Vector3.new(4, 4, 4), CFrame.new(pos), COLORS.pillar, Enum.Material.Cobblestone)
					end
				end
			elseif c.feature == "corridor" then
				local n = rng:int(0, 2)
				for _ = 1, n do
					local q = quadrants[rng:int(1, 4)]
					local pos = base + Vector3.new(q.X * (Q + rng:int(-2, 2)), 1.5, q.Y * (Q + rng:int(-2, 2)))
					part(
						props,
						"Crate",
						Vector3.new(3, 3, 3),
						CFrame.new(pos) * CFrame.Angles(0, math.rad(rng:int(0, 45)), 0),
						COLORS.crate,
						Enum.Material.WoodPlanks
					)
				end
			end
		end
	end

	-- 象徴の部屋
	local sc = center(map.symbol.x, map.symbol.y)
	local symbolPos = sc + Vector3.new(0, 5, 0)
	part(props, "Altar", Vector3.new(8, 1, 8), CFrame.new(sc + Vector3.new(0, 0.5, 0)), Color3.fromRGB(75, 83, 97), Enum.Material.Slate)
	local symbol = part(
		props,
		"Keepheart",
		Vector3.new(3.5, 5.2, 3.5),
		CFrame.new(symbolPos) * CFrame.Angles(0, math.rad(45), math.rad(35)),
		Color3.fromRGB(70, 205, 235),
		Enum.Material.Neon
	)
	-- 台座を縁取る金属と光柱は装飾のみ。戦闘の当たり判定・経路は変えない。
	for _, offset in { Vector3.new(0, 0.9, -3.7), Vector3.new(0, 0.9, 3.7), Vector3.new(-3.7, 0.9, 0), Vector3.new(3.7, 0.9, 0) } do
		local alongX = math.abs(offset.Z) > 0
		local edge = part(
			props,
			"AltarTrim",
			if alongX then Vector3.new(7.8, 0.18, 0.25) else Vector3.new(0.25, 0.18, 7.8),
			CFrame.new(sc + offset),
			COLORS.trim,
			Enum.Material.Metal
		)
		edge.CanCollide = false
		edge.CanQuery = false
	end
	local beam = part(
		props,
		"SymbolLightColumn",
		Vector3.new(17, 1.6, 1.6),
		CFrame.new(sc + Vector3.new(0, 10, 0)) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(70, 205, 235),
		Enum.Material.Neon
	)
	beam.Shape = Enum.PartType.Cylinder
	beam.Transparency = 0.88
	beam.CanCollide = false
	beam.CanTouch = false
	beam.CanQuery = false
	beam.CastShadow = false
	symbol.CanCollide = false
	symbol.CanQuery = false -- 象徴への当たりは CombatService が距離で判定する
	MedievalArt.symbolShrine(props, sc, S)
	CollectionService:AddTag(symbol, "Keepheart")
	local light = Instance.new("PointLight")
	light.Range = 20
	light.Brightness = 2
	light.Color = Color3.fromRGB(90, 210, 235)
	light.Parent = symbol

	-- 城主の復活広場（設計書 4.5）：象徴の部屋の北の門の先。攻め手が来る南とは反対側。
	-- The obsolete northern respawn chamber has been removed.

	local flagParts, flagLabels, banners = {}, {}, {}
	do
		local banner, cloth, labels = makeFlag(props, sc + Vector3.new(11, 0, -9), 1.15)
		table.insert(banners, banner)
		table.insert(flagParts, cloth)
		for _, label in labels do
			table.insert(flagLabels, label)
		end
	end
	for _, corner in { Vector3.new(minX, 0, northZ), Vector3.new(maxX, 0, northZ), Vector3.new(minX, 0, 0), Vector3.new(maxX, 0, 0) } do
		part(walls, "Tower", Vector3.new(8, H + 6, 8), CFrame.new(corner + Vector3.new(0, (H + 6) / 2, 0)), COLORS.pillar, Enum.Material.Cobblestone)
		local banner, cloth, labels = makeFlag(props, corner + Vector3.new(0, H + 22, 8), 0.9)
		table.insert(banners, banner)
		table.insert(flagParts, cloth)
		for _, label in labels do
			table.insert(flagLabels, label)
		end
	end

	-- 出撃・復活の地点
	local startSpawns = {}
	for i = 0, 11 do
		local lane = map.entrances[i % #map.entrances + 1]
		local cx = MapGeometry.cellCenter(dims, lane, 1)
		local row = math.floor(i / #map.entrances)
		local pos = Vector3.new(cx + (if row % 2 == 0 then -4 else 4), 3, 12 + row * 7)
		table.insert(startSpawns, CFrame.lookAt(pos, pos - Vector3.new(0, 0, 1)))
	end
	-- 城主の復活地点（2026-10-20 会社：象徴の北の小部屋だと城主が有利すぎるので、象徴から3マスほど横のマスへ）。
	-- 左右で3マス横がマップ内のほうを使う（両方あれば両方）。高台のマスは避けて2〜4マス横から選ぶ
	local ownerSpawns = {}
	local spawnCells: { number } = {}
	for _, side in { -1, 1 } do
		for _, offset in { 3, 2, 4 } do
			local x = map.symbol.x + side * offset
			local cell = if x >= 1 and x <= map.width then map.cells[(map.symbol.y - 1) * map.width + x] else nil
			if cell and cell.feature ~= "highground" and cell.feature ~= "symbol" then
				table.insert(spawnCells, x)
				break
			end
		end
	end
	if #spawnCells == 0 then
		table.insert(spawnCells, map.symbol.x)
	end
	for i = 0, 7 do
		local x = spawnCells[(i % #spawnCells) + 1]
		local cx, cz = MapGeometry.cellCenter(dims, x, map.symbol.y)
		local k = math.floor(i / #spawnCells)
		local pos = Vector3.new(cx + ((k % 2) * 2 - 1) * 4, 3, cz + (math.floor(k / 2) - 1) * 5)
		table.insert(ownerSpawns, CFrame.lookAt(pos, Vector3.new(sc.X, 3, sc.Z)))
	end

	do
		local base = ownerSpawns[1].Position + Vector3.new(10, -3, -8)
		local banner, cloth, labels = makeFlag(props, base, 0.55)
		banner.model.Name = "OwnerRespawnFlag"
		table.insert(banners, banner)
		table.insert(flagParts, cloth)
		for _, label in labels do
			table.insert(flagLabels, label)
		end
	end
	MedievalArt.castle(root)
	for _, wallPart in walls:GetChildren() do
		if wallPart:IsA("BasePart") and wallPart.Name == "Wall" and wallPart.Size.Y == CastleTerrain.PLATEAU_HEIGHT then
			for _, decoration in wallPart:GetChildren() do
				if decoration:IsA("BasePart") and (decoration.Name == "Merlon" or decoration.Name == "StoneCoping") then
					decoration:Destroy()
				end
			end
			local variant = (math.floor(wallPart.Position.X / S) + math.floor(wallPart.Position.Z / S) + map.seed) % 2
			if variant == 0 then
				local alongX = wallPart.Size.X > wallPart.Size.Z
				local rail = part(
					rails,
					"PlateauEdgeRail",
					if alongX then Vector3.new(wallPart.Size.X, 1.4, 0.45) else Vector3.new(0.45, 1.4, wallPart.Size.Z),
					CFrame.new(wallPart.Position + Vector3.new(0, CastleTerrain.PLATEAU_HEIGHT / 2 + 0.7, 0)),
					COLORS.pillar,
					Enum.Material.Cobblestone
				)
				rail:SetAttribute("HighGroundEdge", "railing")
				local blocker = part(
					rails,
					"PlateauEdgeBlocker",
					Vector3.new(rail.Size.X, 14, rail.Size.Z),
					rail.CFrame + Vector3.new(0, 5.5, 0),
					COLORS.pillar,
					Enum.Material.Cobblestone
				)
				blocker.Transparency, blocker.CastShadow = 1, false
			else
				wallPart:SetAttribute("HighGroundEdge", "open")
			end
		end
	end
	local style = require(script.Parent.Parent.Common.WorldStyle)
	style.battle(root)
	style.apply(root)
	return {
		folder = root,
		dims = dims,
		startSpawns = startSpawns,
		ownerSpawns = ownerSpawns,
		symbol = symbol,
		symbolPosition = symbolPos,
		flagParts = flagParts,
		flagLabels = flagLabels,
		banners = banners,
	}
end

return MapBuilder
