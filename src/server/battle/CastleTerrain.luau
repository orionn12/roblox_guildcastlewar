--!strict
-- 城内の高台の階段と水路を、マス間の通れる辺と一致させる。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapGen = require(Shared.MapGen)
local MapGeometry = require(Shared.MapGeometry)
local EnvironmentalAudio = require(script.Parent.Parent.Common.EnvironmentalAudio)
local Terrain = {}
local STONE = Color3.fromRGB(104, 117, 132)
local PLATEAU_STONE = Color3.fromRGB(156, 146, 124)
local RAIL_STONE = Color3.fromRGB(182, 172, 150)

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame = name, size, cf
	p.Anchored = true
	p.Material = Enum.Material.Slate
	p.Color = color
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function stairs(parent: Instance, rails: Instance, foot: Vector3, direction: Vector3, height: number, length: number, width: number)
	local count = math.ceil(height / 0.5)
	local cf = CFrame.lookAt(foot, foot + direction)
	for i = 1, count do
		local h = height * i / count
		local step = part(parent, "StairStep", Vector3.new(width, h, length / count + 0.02), cf * CFrame.new(0, h / 2, -(i - 0.5) * length / count), STONE)
		step:SetAttribute("WalkableStair", true)
	end
	for _, side in { -1, 1 } do
		local a = cf * Vector3.new(side * (width / 2 + 0.15), 2.2, 0)
		local b = cf * Vector3.new(side * (width / 2 + 0.15), height + 2.2, -length)
		part(rails, "StairHandrail", Vector3.new(0.45, 0.45, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), STONE)
		for _, t in { 0, 1 } do
			local base = cf * Vector3.new(side * (width / 2 + 0.15), height * t, -length * t)
			part(rails, "StairRailPost", Vector3.new(0.55, 2.2, 0.55), CFrame.new(base + Vector3.new(0, 1.1, 0)), STONE)
		end
	end
end

function Terrain.platform(high: Instance, rails: Instance, pos: Vector3, approach: number)
	local height = 6
	local platform = part(high, "HighGround", Vector3.new(11, height, 11), CFrame.new(pos + Vector3.new(0, height / 2, 0)), STONE)
	platform:SetAttribute("HighGround", true)
	-- 階段は中央の十字通路を空けて四隅の区画内に収める。
	local foot = pos + Vector3.new(0, 0, -approach * 10.9)
	stairs(high, rails, foot, Vector3.new(0, 0, approach), height, 5.4, 5)
	for _, x in { -5.3, 5.3 } do
		part(rails, "PlatformRail", Vector3.new(0.5, 2.2, 11), CFrame.new(pos + Vector3.new(x, height + 1.1, 0)), STONE)
	end
	part(rails, "PlatformRail", Vector3.new(11, 2.2, 0.5), CFrame.new(pos + Vector3.new(0, height + 1.1, approach * 5.3)), STONE)
	for _, x in { -4.05, 4.05 } do
		part(rails, "PlatformRail", Vector3.new(2.4, 2.2, 0.5), CFrame.new(pos + Vector3.new(x, height + 1.1, -approach * 5.3)), STONE)
	end
end

-- 高台（2026-10-08 ユーザー指示：置物のような小さな台ではなく、もっと広く）。
-- マスまるごとを高さ 6 の石の広場にする。入口のある辺には内側へ下りる階段（狭い門は幅 8、開いた辺は幅 16 の大階段）。
-- 階段の両脇は高台の続き。開いた辺の崖には低い石の手すり（落ちないように。遠距離攻撃は越える）。
-- 外周の高台は城壁から7.5の余白を保つ。水路の両側の列には置かない（MapGen）。
local PLATEAU_HEIGHT = 6
local STAIR_DEPTH = 9
Terrain.PLATEAU_HEIGHT = PLATEAU_HEIGHT

function Terrain.plateau(high: Instance, rails: Instance, map: MapGen.Map, dims: MapGeometry.Dims, cx: number, cy: number)
	local S = dims.cellSize
	local H = PLATEAU_HEIGHT
	local cxw, czw = MapGeometry.cellCenter(dims, cx, cy)
	local center = Vector3.new(cxw, 0, czw)
	local inner = S / 2 - 1
	-- 各辺の範囲（ローカル。x：西が負、z：北が負）
	local west = -inner + (if cx == 1 then 7.5 else 0)
	local east = inner - (if cx == map.width then 7.5 else 0)
	local north, south = -inner, inner
	local function edgeOf(side: string): MapGen.EdgeType?
		if side == "north" then
			return if cy < map.height then MapGen.edge(map, cx, cy, cx, cy + 1) else nil
		elseif side == "south" then
			return if cy > 1 then MapGen.edge(map, cx, cy - 1, cx, cy) else nil
		elseif side == "west" then
			return if cx > 1 then MapGen.edge(map, cx - 1, cy, cx, cy) else nil
		else
			return if cx < map.width then MapGen.edge(map, cx, cy, cx + 1, cy) else nil
		end
	end
	local function block(name: string, x1: number, x2: number, z1: number, z2: number): Part?
		if x2 - x1 < 0.5 or z2 - z1 < 0.5 then
			return nil
		end
		local p = part(high, name, Vector3.new(x2 - x1, H, z2 - z1), CFrame.new(center + Vector3.new((x1 + x2) / 2, H / 2, (z1 + z2) / 2)), PLATEAU_STONE)
		p.Material = Enum.Material.Cobblestone
		p:SetAttribute("HighGround", true)
		return p
	end
	local function rail(x1: number, x2: number, z1: number, z2: number)
		if (map.seed + cx + cy) % 3 == 1 then
			return -- 開放型の高台は飛び降りられる。
		end
		local size = Vector3.new(math.max(x2 - x1, 0.5), 2.8, math.max(z2 - z1, 0.5))
		local cf = CFrame.new(center + Vector3.new((x1 + x2) / 2, H + 1.4, (z1 + z2) / 2))
		local parapet = part(rails, "PlatformRail", size, cf, RAIL_STONE)
		parapet.Material = Enum.Material.Cobblestone
		local blocker = part(rails, "PlatformRailBlocker", Vector3.new(size.X, 14, size.Z), cf + Vector3.new(0, 5.6, 0), RAIL_STONE)
		blocker.Transparency, blocker.CastShadow = 1, false
	end
	local sides = {
		north = edgeOf("north"),
		south = edgeOf("south"),
		west = edgeOf("west"),
		east = edgeOf("east"),
	}
	local dn = if sides.north then STAIR_DEPTH else 0
	local ds = if sides.south then STAIR_DEPTH else 0
	local dw = if sides.west then STAIR_DEPTH else 0
	local de = if sides.east then STAIR_DEPTH else 0
	local core = block("HighGround", west + dw, east - de, north + dn, south - ds)
	if core then
		core:SetAttribute("HighGroundCell", `{cx},{cy}`)
	end
	for side, t in sides do
		local w = if t == "open" then 16 else Config.Map.GateWidth
		local half = w / 2
		-- 階段（辺の線から内側へ上る）と、両脇の高台の続き
		if side == "north" or side == "south" then
			local sgn = if side == "north" then -1 else 1
			local edgeZ = sgn * S / 2
			stairs(high, rails, center + Vector3.new(0, 0, edgeZ), Vector3.new(0, 0, -sgn), H, STAIR_DEPTH + 1, w)
			local z1, z2 = if sgn < 0 then north else south - STAIR_DEPTH, if sgn < 0 then north + STAIR_DEPTH else south
			block("HighGroundWing", west, -half, z1, z2)
			block("HighGroundWing", half, east, z1, z2)
			if t == "open" then
				local zr = if sgn < 0 then north + 0.25 else south - 0.25
				rail(west, -half, zr - 0.25, zr + 0.25)
				rail(half, east, zr - 0.25, zr + 0.25)
			end
		else
			local sgn = if side == "west" then -1 else 1
			local edgeX = sgn * S / 2
			stairs(high, rails, center + Vector3.new(edgeX, 0, 0), Vector3.new(-sgn, 0, 0), H, STAIR_DEPTH + 1, w)
			local x1, x2 = if sgn < 0 then west else east - STAIR_DEPTH, if sgn < 0 then west + STAIR_DEPTH else east
			block("HighGroundWing", x1, x2, north, -half)
			block("HighGroundWing", x1, x2, half, south)
			if t == "open" then
				local xr = if sgn < 0 then west + 0.25 else east - 0.25
				rail(xr - 0.25, xr + 0.25, north, -half)
				rail(xr - 0.25, xr + 0.25, half, south)
			end
		end
	end
	-- 外周の列で城壁側をあけた分の崖にも手すり
	if cx == 1 then
		rail(west, west + 0.5, north, south)
	end
	if cx == map.width then
		rail(east - 0.5, east, north, south)
	end
end

-- 中央の縦横の通路はつなぎ、両側の低い手すりで脇の区画を仕切る。
function Terrain.railed(rails: Folder, map: MapGen.Map, dims: MapGeometry.Dims, cx: number, cy: number)
	local x, z = MapGeometry.cellCenter(dims, cx, cy)
	local ns = (if MapGen.edge(map, cx, cy, cx, cy + 1) then 1 else 0) + (if MapGen.edge(map, cx, cy, cx, cy - 1) then 1 else 0)
	local ew = (if MapGen.edge(map, cx, cy, cx + 1, cy) then 1 else 0) + (if MapGen.edge(map, cx, cy, cx - 1, cy) then 1 else 0)
	local cf = CFrame.new(x, 0, z) * CFrame.Angles(0, if ew > ns then math.pi / 2 else 0, 0)
	local reach = dims.cellSize * 0.28
	for _, side in { -1, 1 } do
		-- Long diagonal fences occupy opposite quarters, preserving the central
		-- cross used by all map edges and bot paths. Both ends remain accessible.
		local fenceCF = cf * CFrame.new(side * dims.cellSize / 4, 0, side * dims.cellSize / 4) * CFrame.Angles(0, math.pi / 4, 0)
		local rail = part(rails, "CorridorRail", Vector3.new(1.1, 2.5, reach * 2), fenceCF * CFrame.new(0, 1.25, 0), RAIL_STONE)
		rail.Material = Enum.Material.Cobblestone
		rail:SetAttribute("RailedCell", `{cx},{cy}`)
		local cap = part(rails, "StoneBalustradeCap", Vector3.new(1.5, 0.4, reach * 2 + 0.5), fenceCF * CFrame.new(0, 2.7, 0), PLATEAU_STONE)
		cap.Material = Enum.Material.Slate

		-- A continuous collider prevents stepping, climbing or sprinting over the fence.
		local blocker = part(rails, "CorridorRailBlocker", Vector3.new(0.8, 12, reach * 2), fenceCF * CFrame.new(0, 6, 0), RAIL_STONE)
		blocker.Transparency = 1
		blocker:SetAttribute("RailedCell", `{cx},{cy}`)
		for _, endZ in { -reach, reach } do
			local post = part(rails, "CorridorRailPost", Vector3.new(1.7, 3.4, 1.7), fenceCF * CFrame.new(0, 1.7, endZ), PLATEAU_STONE)
			post.Material = Enum.Material.Cobblestone
		end
	end
end

function Terrain.build(folder: Folder, high: Folder, map: MapGen.Map, dims: MapGeometry.Dims): Folder
	local rails = Instance.new("Folder")
	rails.Name, rails.Parent = "Railings", folder
	local barriers = Instance.new("Folder")
	barriers.Name, barriers.Parent = "WaterBarriers", folder
	local water = Instance.new("Folder")
	water.Name, water.Parent = "Water", folder
	local S = dims.cellSize
	local z = -math.floor(map.height / 2) * S
	local row = math.floor(map.height / 2)
	local volume = part(water, "CanalWater", Vector3.new(map.width * S - 4, 0.12, 5.5), CFrame.new(0, 0.18, z), Color3.fromRGB(54, 117, 139))
	require(script.Parent.Parent.Common.CastleWater).decorate(volume)
	volume.CanCollide, volume.CanQuery, volume.CanTouch = false, false, false
	EnvironmentalAudio.water(volume, volume.Size.X)
	local bridges = 0
	for x = 1, map.width do
		local cx = select(1, MapGeometry.cellCenter(dims, x, row))
		local crossing = MapGen.edge(map, x, row, x, row + 1) ~= nil
		local gap = if crossing then Config.Map.GateWidth else 0
		if crossing then
			bridges += 1
			local bridge = part(high, "CanalBridge", Vector3.new(gap, 0.5, 8), CFrame.new(cx, 0.25, z), STONE)
			bridge:SetAttribute("Bridge", true)
			for _, side in { -1, 1 } do
				part(rails, "BridgeRail", Vector3.new(0.45, 2.5, 8), CFrame.new(cx + side * (gap / 2 + 0.25), 1.75, z), STONE)
			end
		end
		for _, side in { -1, 1 } do
			-- With no wall walk, the canal banks close all the way to the outer walls.
			local width = (S - gap) / 2
			local bx = cx + side * (gap / 2 + width / 2)
			local block = part(barriers, "CanalBarrier", Vector3.new(width, 12, 5.5), CFrame.new(bx, 6, z), STONE)
			block.Transparency = 1
			block.CastShadow = false
			for _, bank in { -1, 1 } do
				part(rails, "CanalBank", Vector3.new(width, 2.5, 0.5), CFrame.new(bx, 1.25, z + bank * 3), STONE)
			end
		end
	end
	folder:SetAttribute("BridgeCount", bridges)
	folder:SetAttribute("CanalRow", row)
	-- The outer wall walks and their stairs were removed after an out-of-bounds fall report.

	return rails
end

-- Keep continuous wall faces and posts out of the visible canal.
-- 2026-10-28 会社 #347：水路に柱だけ立っているところ・縦の城壁が水路を横切るところの水につかった柱はなくす。
-- 縦の壁は岸で止まり、水路とくっついた状態（通れなくてよい）。
function Terrain.clearCanalWalls(walls: Instance, canalZ: number)
	local north, south = canalZ - 3.5, canalZ + 3.5
	for _, p in walls:GetChildren() do
		if not p:IsA("BasePart") or (p.Name ~= "Wall" and p.Name ~= "Pillar") then
			continue
		end
		local pos = p.CFrame.Position
		local z1, z2 = pos.Z - p.Size.Z / 2, pos.Z + p.Size.Z / 2
		if z2 <= north or z1 >= south then
			continue
		end
		if p.Name == "Pillar" then
			-- 外周の壁の上の柱（いちばん西と東）は外壁の角なので残す
			if not p:GetAttribute("OuterCorner") then
				p:Destroy()
			end
			continue
		end
		p:SetAttribute("CanalAdjusted", true)
		if p.Size.X >= p.Size.Z then
			-- The canal and its barriers already partition this edge. No parallel wall.
			p:Destroy()
		else
			-- Perpendicular walls terminate cleanly at their respective banks.
			if pos.Z < canalZ then
				z2 = north
			else
				z1 = south
			end
			if z2 > z1 then
				p.Size = Vector3.new(p.Size.X, p.Size.Y, z2 - z1)
				p.CFrame = CFrame.new(pos.X, pos.Y, (z1 + z2) / 2)
			else
				p:Destroy()
			end
		end
	end
end

return Terrain
