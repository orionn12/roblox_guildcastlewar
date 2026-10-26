--!strict
-- オリジナルの木組み建築・街の装飾。装飾は判定を持たず通路を妨げない。
local Art = {}
local ArtAssets = require(script.Parent.ArtAssets)
local wood = Color3.fromRGB(71, 46, 31)
local stone = Color3.fromRGB(165, 151, 124)

function Art.part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame = name, size, cf
	p.Color, p.Material = color, material or Enum.Material.Wood
	p.Anchored = true
	p.CanCollide, p.CanTouch, p.CanQuery = false, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

function Art.lantern(parent: Instance, cf: CFrame)
	Art.part(parent, "LanternBracket", Vector3.new(0.4, 2, 0.4), cf * CFrame.new(0, 0.5, 0), wood)
	local glass = Art.part(parent, "LanternGlow", Vector3.new(0.8, 1.2, 0.8), cf, Color3.fromRGB(255, 200, 103), Enum.Material.Neon)
	glass.Transparency = 0.25
	for _, y in { -0.65, 0.65 } do
		Art.part(parent, "LanternIron", Vector3.new(1.2, 0.2, 1.2), cf * CFrame.new(0, y, 0), Color3.fromRGB(46, 43, 36), Enum.Material.Metal)
	end
	local l = Instance.new("PointLight")
	l.Color, l.Range, l.Brightness = glass.Color, 13, 0.65
	l.Shadows = false
	l.Parent = glass
end

local PLASTERS = {
	Color3.fromRGB(229, 216, 186),
	Color3.fromRGB(222, 205, 170),
	Color3.fromRGB(232, 222, 199),
	Color3.fromRGB(214, 196, 160),
}
local TIMBER = Color3.fromRGB(54, 37, 27)
local SHUTTER = Color3.fromRGB(72, 99, 74) -- 緑の窓枠（2.2）
local STONE_WALL = Color3.fromRGB(150, 139, 118)
local IRON = Color3.fromRGB(46, 43, 38)
local GLASS = Color3.fromRGB(204, 176, 112)
local FLOWERS = { Color3.fromRGB(186, 70, 62), Color3.fromRGB(226, 182, 74), Color3.fromRGB(176, 104, 160), Color3.fromRGB(236, 230, 214) }

-- 位置から決まる「ばらつき」（同じ家は毎回同じ見た目にする）
local function vary(cf: CFrame, n: number): number
	local p = cf.Position
	return math.floor(math.abs(p.X * 7.13 + p.Z * 3.71 + n * 11.3)) % 997
end

local function shapedBall(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Art.part(parent, name, size, cf, color, material)
	p.Shape = Enum.PartType.Ball
	return p
end

-- 窓（cf は壁の面の窓の中心。ローカルの +Z が外）。鎧戸と花箱は任意
local function window(parent: Instance, cf: CFrame, w: number, h: number, shutters: boolean, flowerBox: boolean, seed: number)
	Art.part(parent, "WindowFrame", Vector3.new(w + 0.7, h + 0.7, 0.35), cf, TIMBER)
	Art.part(parent, "WindowGlass", Vector3.new(w, h, 0.42), cf, GLASS, Enum.Material.Glass)
	Art.part(parent, "WindowMullion", Vector3.new(0.18, h, 0.5), cf, TIMBER)
	Art.part(parent, "WindowTransom", Vector3.new(w, 0.18, 0.5), cf * CFrame.new(0, h * 0.18, 0), TIMBER)
	Art.part(parent, "WindowSill", Vector3.new(w + 1.1, 0.3, 0.8), cf * CFrame.new(0, -h / 2 - 0.45, 0.25), STONE_WALL, Enum.Material.Sandstone)
	if shutters then
		for _, s in { -1, 1 } do
			local sh = Art.part(
				parent,
				"Shutter",
				Vector3.new(w * 0.5, h + 0.3, 0.22),
				cf * CFrame.new(s * (w * 0.75 + 0.4), 0, 0.12),
				SHUTTER,
				Enum.Material.WoodPlanks
			)
			sh.CastShadow = false
		end
	end
	if flowerBox then
		Art.part(
			parent,
			"FlowerBox",
			Vector3.new(w + 0.6, 0.7, 0.9),
			cf * CFrame.new(0, -h / 2 - 0.95, 0.55),
			Color3.fromRGB(92, 60, 38),
			Enum.Material.WoodPlanks
		)
		for i = -1, 1 do
			local leaf = shapedBall(
				parent,
				"FlowerLeaves",
				Vector3.new(1, 0.8, 0.8),
				cf * CFrame.new(i * w / 3, -h / 2 - 0.45, 0.6),
				Color3.fromRGB(86, 118, 58),
				Enum.Material.Grass
			)
			leaf.CastShadow = false
			local b = shapedBall(
				parent,
				"Blossom",
				Vector3.new(0.55, 0.55, 0.55),
				cf * CFrame.new(i * w / 3, -h / 2 - 0.1, 0.75),
				FLOWERS[(seed + i + 2) % #FLOWERS + 1]
			)
			b.CastShadow = false
		end
	end
end

-- 木組み（漆喰の面の上の黒い木）。w×h の面、cf は面の中心（+Z が外）
local function timberFace(parent: Instance, cf: CFrame, w: number, h: number, braces: boolean)
	for _, x in { -w / 2, w / 2 } do
		Art.part(parent, "TimberPost", Vector3.new(0.7, h, 0.5), cf * CFrame.new(x, 0, 0.1), TIMBER)
	end
	for _, y in { -h / 2 + 0.3, h / 2 - 0.3 } do
		Art.part(parent, "TimberRail", Vector3.new(w + 0.7, 0.6, 0.5), cf * CFrame.new(0, y, 0.1), TIMBER)
	end
	if braces then
		for _, s in { -1, 1 } do
			local a = Vector3.new(s * w / 2, -h / 2 + 0.3, 0.1)
			local b = Vector3.new(s * (w / 2 - h * 0.6), h / 2 - 0.3, 0.1)
			Art.part(parent, "TimberBrace", Vector3.new(0.45, 0.45, (b - a).Magnitude), cf * CFrame.lookAt((a + b) / 2, b), TIMBER)
		end
	end
end

-- 中世の家（設計書 2.2：白い漆喰と黒い木組み、青灰色の石板の屋根、緑の窓枠、吊り下げ看板）。
-- cf は家の床の中心、ローカルの +Z が正面（妻側に扉）。height が 12 以上なら、石積みの1階＋張り出した木組みの2階。
-- 外側の大きな箱だけが当たり判定を持つ（装飾は通路を妨げない）。
function Art.house(parent: Instance, cf: CFrame, width: number, depth: number, height: number, roofColor: Color3, opts: { sign: boolean? }?)
	local m = Instance.new("Model")
	m.Name = "TownHouse"
	m.Parent = parent
	local seed = vary(cf, width)
	local plasterColor = PLASTERS[seed % #PLASTERS + 1]
	local twoStorey = height >= 12
	local ground = if twoStorey then math.max(6, math.floor(height * 0.45)) else height
	local upper = height - ground
	local J = if twoStorey then 0.9 else 0 -- 2階の張り出し
	local W, D = width, depth

	Art.part(m, "StoneFoundation", Vector3.new(W + 0.8, 1.2, D + 0.8), cf * CFrame.new(0, 0.6, 0), stone, Enum.Material.Cobblestone)
	local body = Art.part(
		m,
		"HouseBody",
		Vector3.new(W, ground, D),
		cf * CFrame.new(0, ground / 2, 0),
		if twoStorey then STONE_WALL else plasterColor,
		if twoStorey then Enum.Material.Cobblestone else Enum.Material.Plaster
	)
	body.CanCollide = true
	if twoStorey then
		-- 角の石（隅石）
		for _, x in { -W / 2, W / 2 } do
			for _, z in { -D / 2, D / 2 } do
				for k = 0, math.floor(ground / 2) - 1 do
					Art.part(m, "Quoin", Vector3.new(1.3, 1.1, 1.3), cf * CFrame.new(x, 1 + k * 2, z), Color3.fromRGB(176, 165, 140), Enum.Material.Sandstone)
				end
			end
		end
		local up =
			Art.part(m, "UpperStorey", Vector3.new(W + 2 * J, upper, D + 2 * J), cf * CFrame.new(0, ground + upper / 2, 0), plasterColor, Enum.Material.Plaster)
		up.CanCollide = true
		-- 張り出しの梁と持ち送り
		Art.part(m, "JettyBeam", Vector3.new(W + 2 * J + 0.4, 0.8, D + 2 * J + 0.4), cf * CFrame.new(0, ground + 0.1, 0), TIMBER)
		for _, z in { -D / 2, D / 2 } do
			for _, x in { -W / 2 + 1, 0, W / 2 - 1 } do
				Art.part(m, "Corbel", Vector3.new(0.6, 1.2, 1.4), cf * CFrame.new(x, ground - 0.6, z + (if z > 0 then 0.5 else -0.5)), TIMBER)
			end
		end
		-- 2階の木組みと窓（正面・背面）
		for _, side in { 1, -1 } do
			local face = cf * CFrame.new(0, ground + upper / 2, side * (D / 2 + J + 0.05)) * CFrame.Angles(0, if side > 0 then 0 else math.pi, 0)
			timberFace(m, face, W + 2 * J, upper, true)
			Art.part(m, "TimberStud", Vector3.new(0.5, upper, 0.5), face * CFrame.new(0, 0, 0.1), TIMBER)
			for _, x in { -W * 0.26, W * 0.26 } do
				window(m, face * CFrame.new(x, 0.3, 0.15), 2.6, 2.8, true, side > 0, seed + math.floor(x))
			end
		end
		for _, side in { 1, -1 } do
			local face = cf * CFrame.new(side * (W / 2 + J + 0.05), ground + upper / 2, 0) * CFrame.Angles(0, side * math.pi / 2, 0)
			timberFace(m, face, D + 2 * J, upper, D > 14)
			window(m, face * CFrame.new(0, 0.3, 0.15), 2.2, 2.6, false, false, seed)
		end
		-- 1階の正面の窓（扉の両脇）
		if W >= 16 then
			local front = cf * CFrame.new(0, ground * 0.55, D / 2 + 0.05)
			for _, x in { -W * 0.3, W * 0.3 } do
				window(m, front * CFrame.new(x, 0, 0.15), 2.2, 2.2, true, false, seed)
			end
		end
	else
		for _, side in { 1, -1 } do
			local face = cf * CFrame.new(0, ground / 2, side * (D / 2 + 0.05)) * CFrame.Angles(0, if side > 0 then 0 else math.pi, 0)
			timberFace(m, face, W, ground, true)
			for _, x in { -W * 0.3, W * 0.3 } do
				window(m, face * CFrame.new(x, ground * 0.12, 0.15), 2.4, 2.4, true, side > 0, seed + math.floor(x))
			end
		end
		for _, side in { 1, -1 } do
			local face = cf * CFrame.new(side * (W / 2 + 0.05), ground / 2, 0) * CFrame.Angles(0, side * math.pi / 2, 0)
			timberFace(m, face, D, ground, false)
		end
	end

	-- 屋根（急な切妻。棟は奥行きの向き、正面と背面が妻）
	local halfWall = W / 2 + J
	local over = 1.4
	local run = halfWall + over
	local rise = halfWall * 0.95
	local riseAtEave = rise * run / halfWall
	local eave = height
	local slope = math.sqrt(run ^ 2 + riseAtEave ^ 2)
	local angle = math.atan(riseAtEave / run)
	local roofDepth = D + 2 * J + 2.6
	for _, side in { -1, 1 } do
		local panel = cf * CFrame.new(side * run / 2, eave + rise - riseAtEave / 2, 0) * CFrame.Angles(0, 0, -side * angle)
		Art.part(m, "PitchedRoof", Vector3.new(slope + 0.6, 0.8, roofDepth), panel * CFrame.new(0, 0.4, 0), roofColor, Enum.Material.Slate)
		-- 石板の段（横の筋）で屋根に質感を出す
		for k = 1, 4 do
			local course = Art.part(
				m,
				"SlateCourse",
				Vector3.new(0.35, 0.3, roofDepth),
				panel * CFrame.new(side * (-slope / 2 + k * slope / 5), 0.85, 0),
				roofColor:Lerp(Color3.new(0, 0, 0), 0.18),
				Enum.Material.Slate
			)
			course.CastShadow = false
		end
		-- 軒の鼻隠し
		Art.part(m, "FasciaBoard", Vector3.new(0.5, 0.8, roofDepth), cf * CFrame.new(side * (run - 0.1), eave + rise - riseAtEave + 0.05, 0), TIMBER)
		-- 妻の三角（漆喰）。妻壁の幅に合わせた三角
		for _, z in { -(D / 2 + J), D / 2 + J } do
			local g = Instance.new("WedgePart")
			g.Name, g.Size = "Gable", Vector3.new(0.5, rise, halfWall)
			g.CFrame = cf * CFrame.new(side * halfWall / 2, eave + rise / 2, z) * CFrame.Angles(0, -side * math.pi / 2, 0)
			g.Color, g.Material = plasterColor, Enum.Material.Plaster
			g.Anchored, g.CanCollide, g.CanQuery, g.CanTouch = true, false, false, false
			g.TopSurface, g.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
			g.Parent = m
		end
	end
	-- 妻の木組み・屋根裏の窓
	for _, side in { 1, -1 } do
		local face = cf * CFrame.new(0, eave, side * (D / 2 + J + 0.15)) * CFrame.Angles(0, if side > 0 then 0 else math.pi, 0)
		Art.part(m, "GableKingPost", Vector3.new(0.6, rise - 0.6, 0.5), face * CFrame.new(0, (rise - 0.6) / 2, 0), TIMBER)
		Art.part(m, "GableCollar", Vector3.new(halfWall * 1.05, 0.5, 0.5), face * CFrame.new(0, rise * 0.45, 0), TIMBER)
		Art.part(m, "GableTie", Vector3.new(halfWall * 2 + 0.6, 0.6, 0.5), face * CFrame.new(0, 0.3, 0), TIMBER)
		window(m, face * CFrame.new(0, rise * 0.24, 0.05), 1.5, 1.6, false, false, seed)
		-- 妻の破風板（屋根の縁）
		for _, s in { -1, 1 } do
			local a = Vector3.new(s * (run + 0.1), rise - riseAtEave, 0.35)
			local b = Vector3.new(0, rise + 0.5, 0.35)
			Art.part(m, "Bargeboard", Vector3.new(0.5, 0.7, (b - a).Magnitude), face * CFrame.lookAt((a + b) / 2, b), TIMBER)
		end
	end
	Art.part(
		m,
		"RoofRidge",
		Vector3.new(1, 0.9, roofDepth + 0.2),
		cf * CFrame.new(0, eave + rise + 0.75, 0),
		roofColor:Lerp(Color3.new(0, 0, 0), 0.3),
		Enum.Material.Slate
	)
	-- 煙突
	local cx = halfWall * 0.45 * (if seed % 2 == 0 then 1 else -1)
	local roofY = eave + rise - math.abs(cx) * rise / halfWall
	Art.part(m, "Chimney", Vector3.new(2.2, 5, 2.4), cf * CFrame.new(cx, roofY + 1.6, -D * 0.2), Color3.fromRGB(139, 100, 82), Enum.Material.Brick)
	Art.part(m, "ChimneyCap", Vector3.new(2.8, 0.5, 3), cf * CFrame.new(cx, roofY + 4.3, -D * 0.2), stone, Enum.Material.Sandstone)

	-- 扉（アーチの石枠・鉄の帯・踏み石）
	local front = D / 2 + 0.05
	local doorFrame = cf * CFrame.new(0, 0, front)
	Art.part(m, "DoorFrame", Vector3.new(5, 6.8, 0.6), doorFrame * CFrame.new(0, 3.4, 0.2), Color3.fromRGB(181, 168, 140), Enum.Material.Sandstone)
	local arch = Art.part(
		m,
		"DoorArch",
		Vector3.new(0.6, 5, 5),
		doorFrame * CFrame.new(0, 6.6, 0.2) * CFrame.Angles(0, math.pi / 2, 0),
		Color3.fromRGB(181, 168, 140),
		Enum.Material.Sandstone
	)
	arch.Shape = Enum.PartType.Cylinder
	Art.part(m, "OakDoor", Vector3.new(3.6, 5.8, 0.7), doorFrame * CFrame.new(0, 2.9 + 0.6, 0.35), Color3.fromRGB(96, 62, 37), Enum.Material.WoodPlanks)
	for _, y in { 1.8, 4.6 } do
		Art.part(m, "DoorIronBand", Vector3.new(3.6, 0.22, 0.8), doorFrame * CFrame.new(0, y + 0.6, 0.35), IRON, Enum.Material.Metal)
	end
	Art.part(m, "DoorStep", Vector3.new(5.4, 0.6, 1.6), doorFrame * CFrame.new(0, 0.3, 0.9), Color3.fromRGB(160, 150, 128), Enum.Material.Slate)
	Art.lantern(m, doorFrame * CFrame.new(-3.4, 5.4, 0.7))
	-- 道に面した壁の蔦。扉/窓の中央を覆わず、家ごとに生え方を変える。
	for i = 0, 7 do
		local x = (W / 2 - 0.9) * (if seed % 2 == 0 then 1 else -1)
		local leaf = shapedBall(
			m,
			"WallIvy",
			Vector3.new(1.4, 1.8, 0.35),
			doorFrame * CFrame.new(x + math.sin(i * 1.7) * 0.55, 1 + i * 0.9, 0.47),
			Color3.fromRGB(57 + i % 3 * 8, 78 + i % 3 * 9, 44),
			Enum.Material.Grass
		)
		leaf.CastShadow = false
	end
	-- 吊り下げ看板（設計書 2.2）
	if (opts and opts.sign) or (opts == nil and seed % 3 == 0) then
		local arm = doorFrame * CFrame.new(W / 2 - 1.2, (if twoStorey then ground else height) - 0.8, 1.6)
		Art.part(m, "SignBracket", Vector3.new(0.25, 0.25, 3.2), arm, IRON, Enum.Material.Metal)
		Art.part(
			m,
			"SignBracketStay",
			Vector3.new(0.2, 0.2, 2.2),
			arm * CFrame.new(0, -0.7, -0.6) * CFrame.Angles(math.rad(-38), 0, 0),
			IRON,
			Enum.Material.Metal
		)
		for _, z in { -0.6, 0.9 } do
			Art.part(m, "SignChain", Vector3.new(0.1, 0.8, 0.1), arm * CFrame.new(0, -0.5, z), IRON, Enum.Material.Metal)
		end
		local board =
			Art.part(m, "HangingSign", Vector3.new(0.25, 2, 2.6), arm * CFrame.new(0, -1.9, 0.15), Color3.fromRGB(122, 84, 50), Enum.Material.WoodPlanks)
		Art.part(m, "SignEmblem", Vector3.new(0.35, 1, 1), board.CFrame, FLOWERS[seed % 2 + 1], Enum.Material.SmoothPlastic)
	end
	return m
end

-- 木（幹と、色の違う葉のかたまり）
function Art.tree(parent: Instance, pos: Vector3, scale: number)
	if require(script.Parent.WorldStyle).tree(parent, pos, scale) then
		return
	end
	local seed = vary(CFrame.new(pos), 3)
	Art.part(
		parent,
		"TreeTrunk",
		Vector3.new(1.6, 8, 1.6) * scale,
		CFrame.new(pos + Vector3.new(0, 4 * scale, 0)),
		Color3.fromRGB(78, 56, 40),
		Enum.Material.Wood
	)
	for _, a in { 0.6, 2.7, 4.6 } do
		local dir = Vector3.new(math.cos(a + seed), 0, math.sin(a + seed))
		local base = pos + Vector3.new(0, 6 * scale, 0)
		local tip = base + (dir * 2.4 + Vector3.new(0, 2.2, 0)) * scale
		Art.part(
			parent,
			"TreeBranch",
			Vector3.new(0.6, 0.6, (tip - base).Magnitude) * Vector3.new(scale, scale, 1),
			CFrame.lookAt((base + tip) / 2, tip),
			Color3.fromRGB(78, 56, 40),
			Enum.Material.Wood
		)
	end
	local greens = { Color3.fromRGB(104, 136, 66), Color3.fromRGB(120, 148, 72), Color3.fromRGB(92, 124, 60), Color3.fromRGB(132, 154, 80) }
	local blobs = {
		{ 0, 10.5, 0, 8.5 },
		{ 2.6, 9, 1.2, 6.5 },
		{ -2.4, 9.2, -1.4, 6.8 },
		{ 1, 8.2, -2.6, 6 },
		{ -1.4, 8.4, 2.6, 6 },
		{ 0.4, 12.6, 0.3, 5.5 },
	}
	for i, b in blobs do
		local p = shapedBall(
			parent,
			"TreeCanopy",
			Vector3.new(b[4], b[4] * 0.85, b[4]) * scale,
			CFrame.new(pos + Vector3.new(b[1], b[2], b[3]) * scale),
			greens[(seed + i) % #greens + 1],
			Enum.Material.LeafyGrass
		)
		p.CastShadow = i <= 2
	end
end

-- 街灯（鉄の柱と腕、吊りランタン）
function Art.streetLamp(parent: Instance, cf: CFrame)
	Art.part(parent, "LampBase", Vector3.new(1.4, 1, 1.4), cf * CFrame.new(0, 0.5, 0), stone, Enum.Material.Sandstone)
	Art.part(parent, "LampPost", Vector3.new(0.45, 9, 0.45), cf * CFrame.new(0, 5, 0), IRON, Enum.Material.Metal)
	Art.part(parent, "LampArm", Vector3.new(0.25, 0.25, 2.2), cf * CFrame.new(0, 9.2, 0.9), IRON, Enum.Material.Metal)
	Art.part(parent, "LampFinial", Vector3.new(0.5, 0.8, 0.5), cf * CFrame.new(0, 9.9, 0), IRON, Enum.Material.Metal)
	Art.lantern(parent, cf * CFrame.new(0, 8.2, 1.8))
end

-- 井戸
function Art.well(parent: Instance, cf: CFrame)
	if ArtAssets.place(parent, "WellStone", cf) then
		return
	end
	local ring =
		Art.part(parent, "WellRing", Vector3.new(3, 6, 6), cf * CFrame.new(0, 1.5, 0) * CFrame.Angles(0, 0, math.pi / 2), stone, Enum.Material.Cobblestone)
	ring.Shape = Enum.PartType.Cylinder
	ring.CanCollide = true
	local water = Art.part(
		parent,
		"WellWater",
		Vector3.new(0.2, 4.6, 4.6),
		cf * CFrame.new(0, 2.6, 0) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(56, 86, 92),
		Enum.Material.Glass
	)
	water.Shape = Enum.PartType.Cylinder
	for _, x in { -2.6, 2.6 } do
		Art.part(parent, "WellPost", Vector3.new(0.6, 6, 0.6), cf * CFrame.new(x, 4, 0), TIMBER)
	end
	Art.part(parent, "WellAxle", Vector3.new(5.6, 0.4, 0.4), cf * CFrame.new(0, 5.6, 0), TIMBER)
	for _, s in { -1, 1 } do
		Art.part(
			parent,
			"WellRoof",
			Vector3.new(7, 0.4, 3.4),
			cf * CFrame.new(0, 7.6, s * 1.3) * CFrame.Angles(s * math.rad(35), 0, 0),
			Color3.fromRGB(78, 92, 104),
			Enum.Material.Slate
		)
	end
	Art.part(parent, "WellRope", Vector3.new(0.12, 2.2, 0.12), cf * CFrame.new(0, 4.4, 0), Color3.fromRGB(170, 150, 110), Enum.Material.Fabric)
	Art.part(parent, "WellBucket", Vector3.new(0.9, 0.9, 0.9), cf * CFrame.new(0, 3.1, 0), Color3.fromRGB(110, 76, 46), Enum.Material.WoodPlanks)
end

-- 市場の屋台（縞の日よけ、木箱、果物）
function Art.stall(parent: Instance, cf: CFrame, color: Color3)
	Art.part(parent, "StallCounter", Vector3.new(7, 2.6, 3), cf * CFrame.new(0, 1.3, 0), Color3.fromRGB(120, 82, 50), Enum.Material.WoodPlanks).CanCollide =
		true
	for _, x in { -3.3, 3.3 } do
		for _, z in { -1.3, 1.3 } do
			Art.part(parent, "StallPost", Vector3.new(0.4, 6.4, 0.4), cf * CFrame.new(x, 3.2, z), TIMBER)
		end
	end
	for i = 0, 5 do
		Art.part(
			parent,
			"StallAwning",
			Vector3.new(7.6 / 6, 0.2, 4.4),
			cf * CFrame.new(-3.8 + 7.6 / 12 + i * 7.6 / 6, 6.6, 0.4) * CFrame.Angles(math.rad(-14), 0, 0),
			if i % 2 == 0 then color else Color3.fromRGB(232, 222, 196),
			Enum.Material.Fabric
		)
	end
	local fruit = { Color3.fromRGB(196, 70, 52), Color3.fromRGB(222, 170, 60), Color3.fromRGB(118, 150, 64) }
	for i = -2, 2 do
		Art.part(parent, "Crate", Vector3.new(1.2, 0.6, 1.2), cf * CFrame.new(i * 1.3, 2.9, 0.2), Color3.fromRGB(140, 102, 64), Enum.Material.WoodPlanks)
		for k = 0, 1 do
			shapedBall(
				parent,
				"Produce",
				Vector3.new(0.6, 0.6, 0.6),
				cf * CFrame.new(i * 1.3 + (k - 0.5) * 0.4, 3.35, 0.2 + (k - 0.5) * 0.3),
				fruit[(i + 3) % 3 + 1]
			).CastShadow =
				false
		end
	end
end

-- 長椅子
function Art.bench(parent: Instance, cf: CFrame)
	Art.part(parent, "BenchSeat", Vector3.new(5, 0.4, 1.4), cf * CFrame.new(0, 1.3, 0), Color3.fromRGB(118, 80, 48), Enum.Material.WoodPlanks)
	Art.part(parent, "BenchBack", Vector3.new(5, 1.4, 0.3), cf * CFrame.new(0, 2.3, -0.6), Color3.fromRGB(118, 80, 48), Enum.Material.WoodPlanks)
	for _, x in { -2.1, 2.1 } do
		Art.part(parent, "BenchLeg", Vector3.new(0.4, 1.2, 1.2), cf * CFrame.new(x, 0.6, 0), stone, Enum.Material.Sandstone)
	end
end

-- 騎士の石像（台座つき）
function Art.statue(parent: Instance, cf: CFrame)
	local c = Color3.fromRGB(176, 170, 156)
	local mat = Enum.Material.Limestone
	Art.part(parent, "StatuePlinth", Vector3.new(6, 1.2, 6), cf * CFrame.new(0, 0.6, 0), Color3.fromRGB(150, 140, 120), Enum.Material.Sandstone).CanCollide =
		true
	Art.part(parent, "StatuePedestal", Vector3.new(4, 4, 4), cf * CFrame.new(0, 3.2, 0), Color3.fromRGB(160, 150, 130), Enum.Material.Sandstone).CanCollide =
		true
	Art.part(parent, "StatueCap", Vector3.new(4.6, 0.6, 4.6), cf * CFrame.new(0, 5.4, 0), Color3.fromRGB(150, 140, 120), Enum.Material.Sandstone)
	local base = cf * CFrame.new(0, 5.7, 0)
	for _, x in { -0.55, 0.55 } do
		Art.part(parent, "StatueLeg", Vector3.new(0.9, 3, 1), base * CFrame.new(x, 1.5, 0), c, mat)
	end
	Art.part(parent, "StatueTorso", Vector3.new(2.4, 2.8, 1.3), base * CFrame.new(0, 4.4, 0), c, mat)
	Art.part(
		parent,
		"StatueCape",
		Vector3.new(2.6, 4.6, 0.3),
		base * CFrame.new(0, 3.6, -0.75) * CFrame.Angles(math.rad(6), 0, 0),
		c:Lerp(Color3.new(0, 0, 0), 0.08),
		mat
	)
	shapedBall(parent, "StatueHead", Vector3.new(1.3, 1.3, 1.3), base * CFrame.new(0, 6.4, 0), c, mat)
	Art.part(parent, "StatueHelmCrest", Vector3.new(0.25, 0.8, 1.2), base * CFrame.new(0, 7.1, 0), c, mat)
	Art.part(parent, "StatueArm", Vector3.new(0.7, 2.6, 0.8), base * CFrame.new(-1.6, 4.2, 0.2), c, mat)
	Art.part(parent, "StatueShield", Vector3.new(0.3, 2.6, 2), base * CFrame.new(-2.1, 3.8, 0.4) * CFrame.Angles(0, math.rad(80), 0), c, mat)
	Art.part(parent, "StatueSwordArm", Vector3.new(0.7, 2.4, 0.8), base * CFrame.new(1.6, 5.4, 0.3) * CFrame.Angles(0, 0, math.rad(-150)), c, mat)
	Art.part(parent, "StatueSword", Vector3.new(0.3, 4.4, 0.6), base * CFrame.new(2.3, 8.2, 0.3), c, mat)
	Art.part(parent, "StatueGuard", Vector3.new(1.4, 0.3, 0.5), base * CFrame.new(2.3, 6.1, 0.3), c, mat)
end

-- 樽と木箱の山
function Art.crates(parent: Instance, cf: CFrame)
	for i, off in { Vector3.new(0, 1, 0), Vector3.new(2.1, 1, 0.3), Vector3.new(1, 3, 0.1) } do
		local s = if i == 3 then 1.8 else 2
		Art.part(
			parent,
			"Crate",
			Vector3.new(s, s, s),
			cf * CFrame.new(off) * CFrame.Angles(0, math.rad(i * 9), 0),
			Color3.fromRGB(136, 98, 60),
			Enum.Material.WoodPlanks
		)
	end
	local barrel = Art.part(
		parent,
		"Barrel",
		Vector3.new(2.6, 2, 2),
		cf * CFrame.new(-2, 1.3, 0.2) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(112, 76, 46),
		Enum.Material.WoodPlanks
	)
	barrel.Shape = Enum.PartType.Cylinder
	for _, y in { -0.8, 0.8 } do
		local hoop = Art.part(parent, "BarrelHoop", Vector3.new(0.2, 2.1, 2.1), barrel.CFrame * CFrame.new(y, 0, 0), IRON, Enum.Material.Metal)
		hoop.Shape = Enum.PartType.Cylinder
	end
end

-- 旗飾り（2点の間に、たるんだ紐と三角の小旗）
function Art.bunting(parent: Instance, a: Vector3, b: Vector3, colors: { Color3 })
	local n = math.max(4, math.floor((b - a).Magnitude / 2.2))
	local prev = a
	for i = 1, n do
		local t = i / n
		local p = a:Lerp(b, t) - Vector3.new(0, math.sin(t * math.pi) * 2.2, 0)
		Art.part(
			parent,
			"BuntingCord",
			Vector3.new(0.08, 0.08, (p - prev).Magnitude),
			CFrame.lookAt((p + prev) / 2, p),
			Color3.fromRGB(90, 70, 50),
			Enum.Material.Fabric
		).CastShadow =
			false
		if i < n then
			local flag = Instance.new("WedgePart")
			flag.Name = "BuntingFlag"
			flag.Size = Vector3.new(0.05, 1.2, 0.9)
			flag.CFrame = CFrame.lookAt(p, p + (b - a).Unit) * CFrame.new(0, -0.6, 0) * CFrame.Angles(math.pi, math.pi / 2, 0)
			flag.Color = colors[(i - 1) % #colors + 1]
			flag.Material = Enum.Material.Fabric
			flag.Anchored, flag.CanCollide, flag.CanQuery, flag.CanTouch, flag.CastShadow = true, false, false, false, false
			flag.Parent = parent
		end
		prev = p
	end
end

-- 低い石の手すり（柱と笠石）。cf は中心、長さはローカルの X
function Art.balustrade(parent: Instance, cf: CFrame, length: number)
	Art.part(parent, "BalustradeBase", Vector3.new(length, 0.5, 1.4), cf * CFrame.new(0, 0.25, 0), Color3.fromRGB(170, 160, 138), Enum.Material.Sandstone)
	Art.part(parent, "BalustradeRail", Vector3.new(length, 0.5, 1.5), cf * CFrame.new(0, 2.6, 0), Color3.fromRGB(182, 172, 150), Enum.Material.Sandstone)
	local count = math.floor(length / 1.4)
	for i = 0, count do
		local x = -length / 2 + 0.5 + i * (length - 1) / count
		local b = Art.part(parent, "Baluster", Vector3.new(0.6, 2.1, 0.6), cf * CFrame.new(x, 1.45, 0), Color3.fromRGB(176, 166, 144), Enum.Material.Sandstone)
		b.CastShadow = false
	end
end

-- 花壇（石の縁と花）
function Art.planter(parent: Instance, cf: CFrame, length: number)
	Art.part(parent, "StonePlanter", Vector3.new(length, 1.4, 3), cf * CFrame.new(0, 0.7, 0), stone, Enum.Material.Cobblestone)
	Art.part(parent, "PlanterSoil", Vector3.new(length - 0.6, 0.2, 2.4), cf * CFrame.new(0, 1.42, 0), Color3.fromRGB(78, 58, 42), Enum.Material.Ground)
	local seed = vary(cf, length)
	for i = 0, math.floor(length / 1.3) - 1 do
		local x = -length / 2 + 0.9 + i * 1.3
		shapedBall(
			parent,
			"FlowerBed",
			Vector3.new(1.3, 1.1, 1.3),
			cf * CFrame.new(x, 1.9, (i % 2) * 0.5 - 0.25),
			Color3.fromRGB(90, 120, 60),
			Enum.Material.Grass
		).CastShadow =
			false
		shapedBall(parent, "Flower", Vector3.new(0.55, 0.5, 0.55), cf * CFrame.new(x, 2.5, (i % 2) * 0.5 - 0.25), FLOWERS[(seed + i) % #FLOWERS + 1]).CastShadow =
			false
	end
end

-- 茂み
function Art.bush(parent: Instance, pos: Vector3, scale: number)
	local seed = vary(CFrame.new(pos), 9)
	for i = 0, 2 do
		local a = i * 2.1 + seed
		shapedBall(
			parent,
			"Bush",
			Vector3.new(3.4, 2.6, 3.4) * scale * (1 - i * 0.12),
			CFrame.new(pos + Vector3.new(math.cos(a) * 1.2, 1.1 - i * 0.1, math.sin(a) * 1.2) * scale),
			Color3.fromRGB(92 + i * 10, 126 + i * 4, 62),
			Enum.Material.LeafyGrass
		).CastShadow =
			false
	end
	if seed % 2 == 0 then
		for k = 0, 2 do
			shapedBall(
				parent,
				"BushFlower",
				Vector3.new(0.6, 0.6, 0.6),
				CFrame.new(pos + Vector3.new(k - 1, 2.3, (k % 2) * 0.8) * scale),
				FLOWERS[(seed + k) % #FLOWERS + 1]
			).CastShadow =
				false
		end
	end
end

-- 草地の色むらと野の花（地面に薄く重ねる。判定なし）
function Art.meadow(parent: Instance, center: Vector3, radius: number, count: number)
	local seed = vary(CFrame.new(center), radius)
	for i = 1, count do
		local a = (seed + i * 137) % 360
		local r = radius * (((seed * 7 + i * 53) % 100) / 100)
		local pos = center + Vector3.new(math.cos(math.rad(a)) * r, 0, math.sin(math.rad(a)) * r)
		local size = 8 + (i * 13 + seed) % 10
		local tint = (i + seed) % 3
		Art.part(
			parent,
			"GrassTint",
			Vector3.new(size, 0.05, size * 0.7),
			CFrame.new(pos + Vector3.new(0, 0.03, 0)) * CFrame.Angles(0, math.rad(a), 0),
			if tint == 0 then Color3.fromRGB(116, 136, 76) elseif tint == 1 then Color3.fromRGB(96, 118, 66) else Color3.fromRGB(128, 132, 80),
			Enum.Material.Grass
		).CastShadow =
			false
		if i % 3 == 0 then
			for k = 0, 3 do
				shapedBall(
					parent,
					"WildFlower",
					Vector3.new(0.5, 0.4, 0.5),
					CFrame.new(pos + Vector3.new((k - 1.5) * 1.3, 0.25, ((k * 7) % 3 - 1) * 1.1)),
					FLOWERS[(i + k) % #FLOWERS + 1]
				).CastShadow =
					false
			end
		end
	end
end

-- ロビーの街並み（設計書 2.2・4.8）。出現地点（南）→ 広場 → 北の出撃門 の一直線（幅20）には何も置かない
-- （2026-10-08 ユーザー指示：街並みが中央にあって入り口の妨げになっていた）。家は大通りと東西の通りに沿って並べる。
Art.AVENUE_HALF_WIDTH = 10
-- 軒先の暮らしの小物。屋内や通路には置かず、すべて非衝突の装飾。
function Art.doorstep(parent: Instance, cf: CFrame)
	local group = Instance.new("Model")
	group.Name, group.Parent = "DoorstepStillLife", parent
	for i = 0, 5 do
		Art.part(
			group,
			"WornPaving",
			Vector3.new(1.4, 0.08, 1.5),
			cf * CFrame.new((i % 3 - 1) * 1.5, 0.04, math.floor(i / 3) * 1.6),
			Color3.fromRGB(136 + i % 3 * 7, 128 + i % 3 * 6, 108),
			Enum.Material.Cobblestone
		).CastShadow =
			false
	end
	for i = 0, 3 do
		local log = Art.part(group, "Firewood", Vector3.new(2.4, 0.55, 0.55), cf * CFrame.new(-1.8, 0.35 + math.floor(i / 2) * 0.5, (i % 2) * 0.55), wood)
		log.Shape = Enum.PartType.Cylinder
		Art.part(group, "LogEnd", Vector3.new(0.03, 0.43, 0.43), log.CFrame * CFrame.new(1.21, 0, 0), Color3.fromRGB(168, 130, 81)).Shape =
			Enum.PartType.Cylinder
	end
	for i = 0, 2 do
		local jar = Art.part(
			group,
			"ClayJar",
			Vector3.new(1.1, 1.5 - i * 0.2, 1.1),
			cf * CFrame.new(0.5 + i * 1.05, 0.75 - i * 0.1, i % 2 * 0.65),
			Color3.fromRGB(133 + i * 13, 83 + i * 9, 56),
			Enum.Material.SmoothPlastic
		)
		jar.Shape = Enum.PartType.Ball
		local rim = Art.part(
			group,
			"JarMouth",
			Vector3.new(0.15, 0.55, 0.55),
			jar.CFrame * CFrame.new(0, jar.Size.Y * 0.45, 0) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(49, 37, 28)
		)
		rim.Shape = Enum.PartType.Cylinder
	end
	Art.part(group, "FoldedLinen", Vector3.new(1.8, 0.35, 1.1), cf * CFrame.new(-1, 1.3, 0.4), Color3.fromRGB(190, 177, 145), Enum.Material.Fabric)
end
function Art.town(parent: Instance)
	local f = Instance.new("Folder")
	f.Name, f.Parent = "MedievalTown", parent
	local slate = { Color3.fromRGB(154, 72, 52), Color3.fromRGB(88, 119, 74), Color3.fromRGB(164, 125, 57), Color3.fromRGB(112, 76, 111) }
	-- 北の大通りの両側（正面を大通りへ向ける）
	for i, z in { -74, -97 } do
		for _, side in { -1, 1 } do
			Art.house(
				f,
				CFrame.new(side * 25, 0, z) * CFrame.Angles(0, -side * math.pi / 2, 0),
				18,
				13,
				15 + (i + side) % 2 * 2,
				slate[(i + side + 2) % #slate + 1]
			)
		end
	end
	-- 東西の通りの家（正面を広場へ向ける）
	local outer: { { x: number, z: number, width: number } } = {
		{ x = -86, z = -55, width = 24 },
		{ x = -88, z = -10, width = 22 },
		{ x = -86, z = 36, width = 24 },
		{ x = 86, z = -55, width = 23 },
		{ x = 88, z = -10, width = 24 },
		{ x = 86, z = 36, width = 22 },
	}
	for i, spec in outer do
		local yaw = if spec.x < 0 then math.pi / 2 else -math.pi / 2
		if i % 2 == 0 then
			local workshop = CFrame.new(spec.x, 0, spec.z) * CFrame.Angles(0, yaw, 0)
			Art.stall(f, workshop, slate[i % #slate + 1])
			Art.crates(f, workshop * CFrame.new(7, 0, -3))
			Art.well(f, workshop * CFrame.new(-7, 0, -3))
		else
			Art.house(f, CFrame.new(spec.x, 0, spec.z) * CFrame.Angles(0, yaw, 0), spec.width, 15, 16 + i % 3, slate[i % #slate + 1])
		end
		Art.doorstep(f, CFrame.new(spec.x, 0, spec.z) * CFrame.Angles(0, yaw, 0) * CFrame.new(-spec.width * 0.3, 0, 9.3))
	end
	-- 礼拝堂と鐘楼（北西。遠くからも北の目印。大通りからは外す）
	local chapel = CFrame.new(-60, 0, -124) * CFrame.Angles(0, math.pi / 2, 0)
	Art.house(f, chapel, 20, 26, 18, Color3.fromRGB(70, 86, 96), { sign = false })
	local tower = CFrame.new(-60, 0, -140)
	Art.part(f, "BellTower", Vector3.new(10, 34, 10), tower * CFrame.new(0, 17, 0), Color3.fromRGB(160, 148, 124), Enum.Material.Cobblestone).CanCollide = true
	for k = 0, 5 do
		Art.part(f, "TowerBand", Vector3.new(10.6, 0.6, 10.6), tower * CFrame.new(0, 4 + k * 5.5, 0), Color3.fromRGB(176, 165, 140), Enum.Material.Sandstone)
	end
	for _, rot in { 0, math.pi / 2, math.pi, -math.pi / 2 } do
		local face = tower * CFrame.Angles(0, rot, 0) * CFrame.new(0, 29, 5.05)
		Art.part(f, "BelfryWindow", Vector3.new(3.4, 5, 0.12), face, Color3.fromRGB(40, 34, 28), Enum.Material.Slate)
		local arch = Art.part(
			f,
			"BelfryArch",
			Vector3.new(0.14, 3.4, 3.4),
			face * CFrame.new(0, 2.5, 0) * CFrame.Angles(0, math.pi / 2, 0),
			Color3.fromRGB(40, 34, 28),
			Enum.Material.Slate
		)
		arch.Shape = Enum.PartType.Cylinder
		Art.part(f, "ClockFace", Vector3.new(3.6, 3.6, 0.2), face * CFrame.new(0, -9, 0), Color3.fromRGB(232, 222, 196), Enum.Material.Marble)
		Art.part(f, "ClockHand", Vector3.new(0.25, 1.6, 0.3), face * CFrame.new(0, -8.4, 0.05), IRON, Enum.Material.Metal)
		Art.part(f, "ClockHand", Vector3.new(1.2, 0.25, 0.3), face * CFrame.new(0.5, -9, 0.05), IRON, Enum.Material.Metal)
	end
	Art.part(f, "BelfryCornice", Vector3.new(12, 1, 12), tower * CFrame.new(0, 34.5, 0), Color3.fromRGB(176, 165, 140), Enum.Material.Sandstone)
	for i = 0, 15 do
		local diameter = 11.5 * (1 - i / 16)
		local roof = Art.part(
			f,
			"BelfrySpire",
			Vector3.new(0.9, diameter, diameter),
			tower * CFrame.new(0, 35.4 + i * 0.9, 0) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(66, 84, 96),
			Enum.Material.Slate
		)
		roof.Shape = Enum.PartType.Cylinder
	end
	Art.part(f, "SpireFinial", Vector3.new(0.3, 3.5, 0.3), tower * CFrame.new(0, 51.5, 0), Color3.fromRGB(190, 150, 70), Enum.Material.Metal)
	-- 北東の市場（屋台・井戸・荷）
	-- 草地に屋台だけ浮いて見えないよう、風化した石畳の市場へまとめる。
	Art.part(f, "MarketPaving", Vector3.new(48, 0.12, 36), CFrame.new(58, 0.06, -120), Color3.fromRGB(141, 132, 111), Enum.Material.Cobblestone).CastShadow =
		false
	Art.balustrade(f, CFrame.new(84, 0, -121) * CFrame.Angles(0, math.pi / 2, 0), 24)
	Art.planter(f, CFrame.new(79, 0, -101), 5)
	Art.planter(f, CFrame.new(41, 0, -138), 5)
	-- 市場の奥を街並みで囲み、屋台越しに草原だけが続く見え方を避ける。
	for i, pos in { Vector3.new(118, 0, -100), Vector3.new(126, 0, -128) } do
		local houseCf = CFrame.new(pos) * CFrame.Angles(0, -math.pi / 2, 0)
		Art.house(f, houseCf, 20, 16, 16 + i, slate[i], { sign = true })
		Art.doorstep(f, houseCf * CFrame.new(-6, 0, 9.5))
	end
	local stallColors = { Color3.fromRGB(150, 52, 44), Color3.fromRGB(48, 70, 120), Color3.fromRGB(70, 110, 64) }
	for i, pos in { Vector3.new(44, 0, -116), Vector3.new(58, 0, -128), Vector3.new(70, 0, -112) } do
		Art.stall(f, CFrame.lookAt(pos, Vector3.new(30, 0, -100)), stallColors[i])
	end
	Art.well(f, CFrame.new(58, 0, -104))
	Art.crates(f, CFrame.new(76, 0, -126) * CFrame.Angles(0, 0.4, 0))
	-- 大通りの入口の騎士の石像と、両側の街灯・旗飾り
	for _, side in { -1, 1 } do
		Art.statue(f, CFrame.new(side * 17, 0, -60) * CFrame.Angles(0, math.pi, 0))
		for _, z in { -84, -108, -132 } do
			Art.streetLamp(f, CFrame.new(side * 12.5, 0, z) * CFrame.Angles(0, -side * math.pi / 2, 0))
		end
	end
	-- 大通りの石の手すり（街灯と街灯の間。家の前は切れ目を空ける）
	for _, side in { -1, 1 } do
		for _, z in { -96, -120, -141 } do
			Art.balustrade(f, CFrame.new(side * 11.6, 0, z) * CFrame.Angles(0, math.pi / 2, 0), 9)
		end
	end
	-- 草地の色むら・野の花・茂み（広場と大通りの外）
	for _, c in
		{
			Vector3.new(-110, 0, -20),
			Vector3.new(110, 0, -20),
			Vector3.new(-80, 0, 90),
			Vector3.new(80, 0, 90),
			Vector3.new(-100, 0, -120),
			Vector3.new(100, 0, -80),
		}
	do
		Art.meadow(f, c, 34, 14)
	end
	for _, pos in
		{
			Vector3.new(-62, 0, 48),
			Vector3.new(62, 0, 50),
			Vector3.new(-70, 0, -30),
			Vector3.new(70, 0, -32),
			Vector3.new(-40, 0, -70),
			Vector3.new(40, 0, -70),
			Vector3.new(-46, 0, 70),
			Vector3.new(46, 0, 72),
			Vector3.new(-120, 0, 40),
			Vector3.new(120, 0, 44),
		}
	do
		Art.bush(f, pos, 1)
	end
	local bunting = { Color3.fromRGB(160, 50, 44), Color3.fromRGB(214, 170, 70), Color3.fromRGB(46, 70, 118), Color3.fromRGB(232, 222, 196) }
	for _, z in { -84, -108, -132 } do
		Art.bunting(f, Vector3.new(-12.5, 10.2, z), Vector3.new(12.5, 10.2, z), bunting)
	end
	-- 広場の四隅の街灯・花壇・長椅子（大通りと南北の一直線は空ける）
	for _, x in { -1, 1 } do
		for _, z in { -1, 1 } do
			local cf = CFrame.new(x * 36, 0, z * 36)
			Art.streetLamp(f, cf * CFrame.Angles(0, if x > 0 then math.pi / 2 else -math.pi / 2, 0))
			Art.planter(f, cf * CFrame.new(-x * 8, 0, 0), 9)
			Art.bench(f, cf * CFrame.new(0, 0, -z * 7) * CFrame.Angles(0, if z > 0 then 0 else math.pi, 0))
		end
	end
	-- 木（外周）
	for _, pos in
		{
			Vector3.new(-64, 0, -82),
			Vector3.new(64, 0, -84),
			Vector3.new(-66, 0, 64),
			Vector3.new(66, 0, 62),
			Vector3.new(-106, 0, 74),
			Vector3.new(106, 0, 74),
			Vector3.new(-108, 0, -96),
			Vector3.new(104, 0, -146),
			Vector3.new(-30, 0, -150),
			Vector3.new(30, 0, -150),
		}
	do
		Art.tree(f, pos, 1.25)
	end
	-- 北の出撃門。開口は 16 スタッド、両脇の塔、とんがり屋根
	for _, x in { -14, 14 } do
		Art.part(f, "GateTower", Vector3.new(10, 28, 10), CFrame.new(x, 14, -150), stone, Enum.Material.Cobblestone).CanCollide = true
		for k = 0, 4 do
			Art.part(f, "TowerBand", Vector3.new(10.6, 0.6, 10.6), CFrame.new(x, 3 + k * 6, -150), Color3.fromRGB(176, 165, 140), Enum.Material.Sandstone)
		end
		Art.part(f, "TowerCap", Vector3.new(12, 1, 12), CFrame.new(x, 28.5, -150), Color3.fromRGB(176, 165, 140), Enum.Material.Sandstone)
		for i = 0, 11 do
			local diameter = 12 * (1 - i / 12)
			local roof = Art.part(
				f,
				"GateSpire",
				Vector3.new(0.9, diameter, diameter),
				CFrame.new(x, 29.4 + i * 0.9, -150) * CFrame.Angles(0, 0, math.pi / 2),
				Color3.fromRGB(66, 84, 96),
				Enum.Material.Slate
			)
			roof.Shape = Enum.PartType.Cylinder
		end
		Art.part(f, "ArrowSlit", Vector3.new(0.5, 3.4, 0.1), CFrame.new(x, 16, -144.95), Color3.fromRGB(40, 35, 29), Enum.Material.Slate)
		Art.lantern(f, CFrame.new(x - 5.6 * math.sign(x), 9, -144.6))
	end
	Art.part(f, "GateArch", Vector3.new(19, 4, 7), CFrame.new(0, 22, -150), stone, Enum.Material.Brick)
	for k = -3, 3 do
		Art.part(f, "Battlement", Vector3.new(2, 2, 2), CFrame.new(k * 2.6, 25, -146.8), stone, Enum.Material.Brick)
	end
	-- 町の外周（城壁と塔。広場が浮いた盤面に見えないよう遠景へつなぐ）
	for _, side in { -1, 1 } do
		for _, z in { -124, -42, 40, 122 } do
			Art.part(f, "TownBoundaryWall", Vector3.new(3, 9, 78), CFrame.new(side * 156, 4.5, z), stone, Enum.Material.Cobblestone).CanCollide = true
			for n = -5, 5 do
				Art.part(f, "TownMerlon", Vector3.new(3.2, 1.6, 3), CFrame.new(side * 156, 9.8, z + n * 7), stone, Enum.Material.Brick)
			end
			local t = CFrame.new(side * 156, 0, z + 39)
			Art.part(f, "WallTower", Vector3.new(9, 15, 9), t * CFrame.new(0, 7.5, 0), Color3.fromRGB(150, 139, 118), Enum.Material.Cobblestone)
			for i = 0, 7 do
				local diameter = 10 * (1 - i / 8)
				local roof = Art.part(
					f,
					"WallTowerRoof",
					Vector3.new(0.9, diameter, diameter),
					t * CFrame.new(0, 15.4 + i * 0.9, 0) * CFrame.Angles(0, 0, math.pi / 2),
					Color3.fromRGB(104, 72, 56),
					Enum.Material.Slate
				)
				roof.Shape = Enum.PartType.Cylinder
			end
		end
		for n = -2, 2 do
			local hill = Art.part(
				f,
				"CountrysideHill",
				Vector3.new(140, 46, 110),
				CFrame.new(side * (225 + n % 2 * 20), -18, n * 95),
				Color3.fromRGB(95 + n % 3 * 7, 119, 68),
				Enum.Material.Grass
			)
			hill.Shape = Enum.PartType.Ball
			Art.tree(f, Vector3.new(side * 172, 0, n * 70 + 12), 1.5)
		end
	end
end

-- 壁の松明（燭台と炎の光）
function Art.torch(parent: Instance, cf: CFrame)
	Art.part(parent, "TorchSconce", Vector3.new(0.5, 0.5, 1.3), cf * CFrame.new(0, -0.6, -0.4), IRON, Enum.Material.Metal)
	Art.part(
		parent,
		"TorchHandle",
		Vector3.new(0.35, 1.6, 0.35),
		cf * CFrame.new(0, 0, 0) * CFrame.Angles(math.rad(-18), 0, 0),
		Color3.fromRGB(80, 56, 36),
		Enum.Material.Wood
	)
	local flame = Art.part(parent, "TorchFlame", Vector3.new(0.7, 1.1, 0.7), cf * CFrame.new(0, 1.15, 0.2), Color3.fromRGB(255, 152, 54), Enum.Material.Neon)
	flame.Transparency = 0.15
	flame.CastShadow = false
	local l = Instance.new("PointLight")
	l.Color, l.Range, l.Brightness, l.Shadows = Color3.fromRGB(255, 170, 90), 16, 0.9, false
	l.Parent = flame
end

-- 野営のテント（出撃地点の後ろ）
function Art.tent(parent: Instance, cf: CFrame, color: Color3)
	for _, s in { -1, 1 } do
		Art.part(
			parent,
			"TentCloth",
			Vector3.new(0.3, 6.4, 8),
			cf * CFrame.new(s * 2.2, 2.4, 0) * CFrame.Angles(0, 0, s * math.rad(34)),
			color,
			Enum.Material.Fabric
		)
	end
	Art.part(parent, "TentPole", Vector3.new(0.35, 5.8, 0.35), cf * CFrame.new(0, 2.9, 4.1), TIMBER)
	Art.part(parent, "TentRidge", Vector3.new(0.3, 0.3, 8.6), cf * CFrame.new(0, 5.6, 0), TIMBER)
	Art.part(parent, "TentPennant", Vector3.new(0.1, 0.8, 1.4), cf * CFrame.new(0, 6.3, 4.6), color:Lerp(Color3.new(1, 1, 1), 0.2), Enum.Material.Fabric)
end

-- 城の外の円塔（とんがり屋根）
local function roundTower(parent: Instance, pos: Vector3, radius: number, height: number)
	local body = Art.part(
		parent,
		"RoundTower",
		Vector3.new(height, radius * 2, radius * 2),
		CFrame.new(pos + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(158, 146, 122),
		Enum.Material.Cobblestone
	)
	body.Shape = Enum.PartType.Cylinder
	local band = Art.part(
		parent,
		"RoundTowerCornice",
		Vector3.new(1.2, radius * 2 + 1.4, radius * 2 + 1.4),
		CFrame.new(pos + Vector3.new(0, height, 0)) * CFrame.Angles(0, 0, math.pi / 2),
		Color3.fromRGB(176, 165, 140),
		Enum.Material.Sandstone
	)
	band.Shape = Enum.PartType.Cylinder
	local steps = 12
	for i = 0, steps - 1 do
		local d = (radius * 2 + 1.6) * (1 - i / steps)
		local roof = Art.part(
			parent,
			"RoundTowerRoof",
			Vector3.new(radius * 0.22, d, d),
			CFrame.new(pos + Vector3.new(0, height + 0.6 + i * radius * 0.22, 0)) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(63, 86, 105),
			Enum.Material.Slate
		)
		roof.Shape = Enum.PartType.Cylinder
	end
	for k = 0, 3 do
		local a = k * math.pi / 2 + 0.4
		Art.part(
			parent,
			"ArrowSlit",
			Vector3.new(0.5, 3, 0.2),
			CFrame.new(pos + Vector3.new(math.cos(a) * radius, height * 0.6, math.sin(a) * radius)) * CFrame.Angles(0, -a + math.pi / 2, 0),
			Color3.fromRGB(38, 33, 28),
			Enum.Material.Slate
		)
	end
end

-- 象徴の部屋の飾り（設計書 2.2・2.4・4.5：厳かで神秘的に。ただし象徴が一番目立つように）。すべて判定なし。
-- 台座のまわりの光る紋の輪、四隅のかがり火、象徴の奥（北）の低い石の手すり（真ん中は北の門への通り道なので空ける）
function Art.symbolShrine(parent: Instance, center: Vector3, cellSize: number)
	local f = Instance.new("Folder")
	f.Name, f.Parent = "SymbolShrine", parent
	local teal = Color3.fromRGB(70, 205, 235)
	for i, r in { 7, 5.6 } do
		local ring = Art.part(
			f,
			"RuneRing",
			Vector3.new(0.06, r * 2, r * 2),
			CFrame.new(center + Vector3.new(0, 0.04 + i * 0.01, 0)) * CFrame.Angles(0, 0, math.pi / 2),
			if i == 1 then teal else Color3.fromRGB(40, 48, 62),
			if i == 1 then Enum.Material.Neon else Enum.Material.Slate
		)
		ring.Shape = Enum.PartType.Cylinder
		ring.CastShadow = false
		if i == 1 then
			ring.Transparency = 0.55
		end
	end
	for k = 0, 7 do
		local a = k * math.pi / 4
		local rune = Art.part(
			f,
			"RuneMark",
			Vector3.new(0.9, 0.07, 0.3),
			CFrame.new(center + Vector3.new(math.cos(a) * 6.3, 0.08, math.sin(a) * 6.3)) * CFrame.Angles(0, -a, 0),
			teal,
			Enum.Material.Neon
		)
		rune.Transparency = 0.25
		rune.CastShadow = false
	end
	local q = cellSize / 2 - 6
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local base = center + Vector3.new(sx * q, 0, sz * q)
			Art.part(f, "BrazierStand", Vector3.new(1.4, 3.4, 1.4), CFrame.new(base + Vector3.new(0, 1.7, 0)), Color3.fromRGB(70, 66, 60), Enum.Material.Metal)
			local bowl = Art.part(
				f,
				"BrazierBowl",
				Vector3.new(1, 3, 3),
				CFrame.new(base + Vector3.new(0, 3.6, 0)) * CFrame.Angles(0, 0, math.pi / 2),
				Color3.fromRGB(58, 52, 46),
				Enum.Material.Metal
			)
			bowl.Shape = Enum.PartType.Cylinder
			local fire = Art.part(
				f,
				"BrazierFire",
				Vector3.new(1.5, 1.4, 1.5),
				CFrame.new(base + Vector3.new(0, 4.5, 0)),
				Color3.fromRGB(255, 104, 28),
				Enum.Material.Neon
			)
			fire.Shape = Enum.PartType.Ball
			fire.Transparency = 0.2
			fire.CastShadow = false
			local l = Instance.new("PointLight")
			l.Color, l.Range, l.Brightness, l.Shadows = Color3.fromRGB(255, 160, 90), 14, 0.8, false
			l.Parent = fire
		end
	end
	for _, side in { -1, 1 } do
		Art.balustrade(f, CFrame.new(center + Vector3.new(side * 10, 0, -10)), 9)
	end
end

-- 出撃の間（設計書 #176。2026-10-17 ユーザー報告：開始位置が草の上 → 1つの部屋から始まる）。
-- 石の床の目地、奥の壁ぎわのかがり火・武器立て・長椅子、壁の旗、屋根の梁。判定は持たない（通り道をふさがない）
function Art.deployHall(parent: Instance, minX: number, maxX: number, depth: number, wallHeight: number)
	local width = maxX - minX
	-- 床の石の目地（12 スタッドごと）
	for x = minX + 12, maxX - 12, 12 do
		Art.part(parent, "HallJoint", Vector3.new(0.25, 0.05, depth), CFrame.new(x, 0.03, depth / 2), Color3.fromRGB(110, 100, 86), Enum.Material.Slate).CastShadow =
			false
	end
	for z = 12, depth - 12, 12 do
		Art.part(parent, "HallJoint", Vector3.new(width, 0.05, 0.25), CFrame.new((minX + maxX) / 2, 0.03, z), Color3.fromRGB(110, 100, 86), Enum.Material.Slate).CastShadow =
			false
	end
	-- 奥の壁ぎわ：かがり火・武器立て・長椅子を交互に
	local spacing = 30
	local n = math.floor(width / spacing)
	for i = 0, n - 1 do
		local x = minX + spacing / 2 + i * spacing
		local back = depth - 3.5
		local kind = i % 3
		if kind == 0 then
			local base = Vector3.new(x, 0, back)
			Art.part(
				parent,
				"BrazierStand",
				Vector3.new(1.4, 3.4, 1.4),
				CFrame.new(base + Vector3.new(0, 1.7, 0)),
				Color3.fromRGB(70, 66, 60),
				Enum.Material.Metal
			)
			local bowl = Art.part(
				parent,
				"BrazierBowl",
				Vector3.new(1, 3, 3),
				CFrame.new(base + Vector3.new(0, 3.6, 0)) * CFrame.Angles(0, 0, math.pi / 2),
				Color3.fromRGB(58, 52, 46),
				Enum.Material.Metal
			)
			bowl.Shape = Enum.PartType.Cylinder
			local fire = Art.part(
				parent,
				"BrazierFire",
				Vector3.new(1.5, 1.4, 1.5),
				CFrame.new(base + Vector3.new(0, 4.5, 0)),
				Color3.fromRGB(255, 104, 28),
				Enum.Material.Neon
			)
			fire.Shape = Enum.PartType.Ball
			fire.Transparency = 0.2
			local l = Instance.new("PointLight")
			l.Color, l.Range, l.Brightness, l.Shadows = Color3.fromRGB(255, 160, 90), 18, 1, false
			l.Parent = fire
		elseif kind == 1 then
			-- 武器立て（槍と盾）
			Art.part(parent, "WeaponRack", Vector3.new(6, 0.4, 1.2), CFrame.new(x, 2.6, back), TIMBER, Enum.Material.Wood)
			Art.part(parent, "WeaponRackBase", Vector3.new(6, 0.4, 1.2), CFrame.new(x, 0.4, back), TIMBER, Enum.Material.Wood)
			for k = -2, 2 do
				Art.part(
					parent,
					"RackSpear",
					Vector3.new(0.2, 5.6, 0.2),
					CFrame.new(x + k * 1.1, 2.8, back - 0.2) * CFrame.Angles(math.rad(-8), 0, 0),
					Color3.fromRGB(110, 84, 58),
					Enum.Material.Wood
				)
				Art.part(
					parent,
					"RackSpearHead",
					Vector3.new(0.3, 0.8, 0.12),
					CFrame.new(x + k * 1.1, 5.9, back - 0.6),
					Color3.fromRGB(190, 190, 195),
					Enum.Material.Metal
				)
			end
			for _, s in { -1, 1 } do
				local shield = Art.part(
					parent,
					"RackShield",
					Vector3.new(0.3, 2.6, 2.6),
					CFrame.new(x + s * 4.2, 1.6, back) * CFrame.Angles(0, math.pi / 2, math.pi / 2),
					Color3.fromRGB(130, 40, 40),
					Enum.Material.Wood
				)
				shield.Shape = Enum.PartType.Cylinder
			end
		else
			Art.bench(parent, CFrame.new(x, 0, back - 1) * CFrame.Angles(0, math.pi, 0))
			Art.crates(parent, CFrame.new(x + 6, 0, back - 1))
		end
		-- 壁の旗（赤と紺を交互に）
		local bannerColor = if i % 2 == 0 then Color3.fromRGB(150, 40, 40) else Color3.fromRGB(44, 62, 120)
		Art.part(parent, "HallBannerRod", Vector3.new(4.4, 0.3, 0.3), CFrame.new(x + spacing / 2, wallHeight - 1.2, depth - 1.3), IRON, Enum.Material.Metal)
		Art.part(
			parent,
			"HallBanner",
			Vector3.new(3.6, 5.4, 0.15),
			CFrame.new(x + spacing / 2, wallHeight - 4, depth - 1.25),
			bannerColor,
			Enum.Material.Fabric
		)
		Art.part(
			parent,
			"HallBannerTrim",
			Vector3.new(3.8, 0.35, 0.2),
			CFrame.new(x + spacing / 2, wallHeight - 6.6, depth - 1.22),
			Color3.fromRGB(201, 158, 72),
			Enum.Material.Fabric
		)
		local crest = Art.part(
			parent,
			"HallBannerCrest",
			Vector3.new(1.4, 1.4, 0.2),
			CFrame.new(x + spacing / 2, wallHeight - 3.6, depth - 1.2) * CFrame.Angles(0, 0, math.rad(45)),
			Color3.fromRGB(201, 158, 72),
			Enum.Material.Fabric
		)
		crest.CastShadow = false
	end
	-- 屋根の梁（見下ろしで中が見えるよう、梁だけ）
	for x = minX + 20, maxX - 20, 40 do
		local beam = Art.part(parent, "HallRoofBeam", Vector3.new(1.4, 1.2, depth), CFrame.new(x, wallHeight + 4, depth / 2), TIMBER, Enum.Material.Wood)
		game:GetService("CollectionService"):AddTag(beam, "CameraOccluder")
	end
end

-- 城の見た目（設計書 2.2・4.6）。判定の部品（壁・床・高台）は変えず、装飾だけを足す（判定なし）。
-- 2026-10-08 ユーザー指示：城のクオリティを上げる。壁の台座・帯・ツタ・松明・タペストリー、床の縁取りと敷石、
-- 草の生えた石畳、遮蔽物と木箱の作り込み、出撃地点の野営、城の外の円塔と森。
function Art.castle(parent: Instance)
	local f = Instance.new("Folder")
	f.Name, f.Parent = "CastleDetail", parent
	local walls = parent:FindFirstChild("Walls")
	if not walls then
		return
	end
	local wallTints = { Color3.fromRGB(170, 158, 136), Color3.fromRGB(160, 150, 130), Color3.fromRGB(176, 166, 146), Color3.fromRGB(152, 142, 124) }
	local tapestry = { Color3.fromRGB(176, 48, 42), Color3.fromRGB(58, 84, 156), Color3.fromRGB(196, 150, 60) }
	local minX, maxX, minZ = math.huge, -math.huge, math.huge
	for _, p in walls:GetChildren() do
		if p:IsA("BasePart") then
			minX, maxX, minZ = math.min(minX, p.Position.X), math.max(maxX, p.Position.X), math.min(minZ, p.Position.Z)
		end
	end
	-- 城のマスの範囲（外周の角を見分ける）
	local floorMinX, floorMaxX, floorMinZ, floorMaxZ = math.huge, -math.huge, math.huge, -math.huge
	local floorFolder = parent:FindFirstChild("Floors")
	if floorFolder then
		for _, fl in floorFolder:GetChildren() do
			if fl:IsA("BasePart") and string.sub(fl.Name, 1, 6) == "Floor_" then
				floorMinX = math.min(floorMinX, fl.Position.X - fl.Size.X / 2)
				floorMaxX = math.max(floorMaxX, fl.Position.X + fl.Size.X / 2)
				floorMinZ = math.min(floorMinZ, fl.Position.Z - fl.Size.Z / 2)
				floorMaxZ = math.max(floorMaxZ, fl.Position.Z + fl.Size.Z / 2)
			end
		end
	end
	for _, p in walls:GetChildren() do
		if p:IsA("BasePart") and p.Name == "Wall" then
			local seed = vary(p.CFrame, p.Size.X + p.Size.Z)
			local sx, sy, sz = p.Size.X, p.Size.Y, p.Size.Z
			p.Color = wallTints[seed % #wallTints + 1]
			p.Material = if seed % 3 == 0 then Enum.Material.Brick else Enum.Material.Cobblestone
			local alongX = sx > sz
			local length = math.max(sx, sz)
			local thick = math.min(sx, sz)
			-- 台座（根元の濃い石）と中ほどの帯
			Art.part(
				p,
				"WallPlinth",
				Vector3.new(if alongX then sx + 0.2 else thick + 0.7, 1.4, if alongX then thick + 0.7 else sz + 0.2),
				p.CFrame * CFrame.new(0, -sy / 2 + 0.7, 0),
				Color3.fromRGB(118, 110, 96),
				Enum.Material.Slate
			)
			Art.part(
				p,
				"StringCourse",
				Vector3.new(if alongX then sx + 0.1 else thick + 0.35, 0.35, if alongX then thick + 0.35 else sz + 0.1),
				p.CFrame * CFrame.new(0, sy * 0.15, 0),
				Color3.fromRGB(184, 174, 152),
				Enum.Material.Sandstone
			)
			Art.part(
				p,
				"StoneCoping",
				Vector3.new(sx + 0.4, 0.5, sz + 0.4),
				p.CFrame * CFrame.new(0, sy / 2 + 0.25, 0),
				Color3.fromRGB(131, 121, 101),
				Enum.Material.Sandstone
			)
			for n = 1, math.floor(length / 7) do
				local off = -length / 2 + n * 7 - 3.5
				Art.part(
					p,
					"Merlon",
					Vector3.new(2.2, 1.8, 2.2),
					p.CFrame * CFrame.new(if alongX then off else 0, sy / 2 + 1.1, if alongX then 0 else off),
					stone,
					Enum.Material.Brick
				)
			end
			-- 長い壁の両面に控え壁
			if length >= 14 then
				for _, face in { -1, 1 } do
					for _, off in { -length / 2 + 2, length / 2 - 2 } do
						local local_ = if alongX
							then Vector3.new(off, -sy / 2 + 2.5, face * (thick / 2 + 0.5))
							else Vector3.new(face * (thick / 2 + 0.5), -sy / 2 + 2.5, off)
						local b = Art.part(
							p,
							"Buttress",
							Vector3.new(if alongX then 1.6 else 1, 5, if alongX then 1 else 1.6),
							p.CFrame * CFrame.new(local_),
							Color3.fromRGB(146, 136, 116),
							Enum.Material.Cobblestone
						)
						b.CastShadow = false
					end
				end
			end
			-- ツタ（ところどころ）
			if seed % 4 == 0 then
				local face = if seed % 8 == 0 then 1 else -1
				for k = 0, 3 do
					local u = ((seed + k * 37) % 100) / 100 - 0.5
					local local_ = if alongX
						then Vector3.new(u * (length - 4), -sy / 2 + 2 + k * 1.8, face * (thick / 2 + 0.2))
						else Vector3.new(face * (thick / 2 + 0.2), -sy / 2 + 2 + k * 1.8, u * (length - 4))
					local ivy = shapedBall(
						p,
						"Ivy",
						Vector3.new(if alongX then 3.4 - k * 0.5 else 0.5, 2.6, if alongX then 0.5 else 3.4 - k * 0.5),
						p.CFrame * CFrame.new(local_) * CFrame.Angles(0, 0, math.rad((k % 2 * 2 - 1) * 18)),
						Color3.fromRGB(69 + k * 6, 95 + k * 5, 49),
						Enum.Material.LeafyGrass
					)
					ivy.CastShadow = false
				end
			end
			-- 松明（南向きの面。暖かい光）
			if length >= 18 and seed % 3 == 0 then
				local cf = if alongX
					then p.CFrame * CFrame.new(0, 1.2, thick / 2 + 0.6)
					else p.CFrame * CFrame.new(thick / 2 + 0.6, 1.2, 0) * CFrame.Angles(0, math.pi / 2, 0)
				Art.torch(p, cf)
			end
			-- タペストリー（南に面した長い壁）
			if alongX and length >= 14 and seed % 5 == 1 then
				local cf = p.CFrame * CFrame.new(((seed % 7) - 3) * 0.8, sy / 2 - 3.6, thick / 2 + 0.15)
				local col = tapestry[seed % #tapestry + 1]
				Art.part(p, "TapestryRod", Vector3.new(4.4, 0.3, 0.3), cf * CFrame.new(0, 2.6, 0.1), IRON, Enum.Material.Metal)
				Art.part(p, "Tapestry", Vector3.new(3.6, 5, 0.12), cf, col, Enum.Material.Fabric)
				Art.part(p, "TapestryTrim", Vector3.new(3.8, 0.35, 0.16), cf * CFrame.new(0, -2.4, 0), Color3.fromRGB(201, 158, 72), Enum.Material.Fabric)
				local emblemPart = Art.part(
					p,
					"TapestryEmblem",
					Vector3.new(1.4, 1.4, 0.18),
					cf * CFrame.new(0, 0.4, 0) * CFrame.Angles(0, 0, math.rad(45)),
					Color3.fromRGB(201, 158, 72),
					Enum.Material.Fabric
				)
				emblemPart.CastShadow = false
			end
		elseif p:IsA("BasePart") and p.Name == "Pillar" then
			Art.part(
				f,
				"PillarCap",
				Vector3.new(3.8, 0.8, 3.8),
				p.CFrame * CFrame.new(0, p.Size.Y / 2 + 0.4, 0),
				Color3.fromRGB(176, 165, 140),
				Enum.Material.Sandstone
			)
			Art.part(
				f,
				"PillarBase",
				Vector3.new(3.8, 1.2, 3.8),
				p.CFrame * CFrame.new(0, -p.Size.Y / 2 + 0.6, 0),
				Color3.fromRGB(118, 110, 96),
				Enum.Material.Slate
			)
			-- 外周の角の柱には、とんがり屋根の小塔（南の辺は除く：見下ろしでキャラが隠れないように）
			local px, pz = p.Position.X, p.Position.Z
			local onEdge = math.abs(px - floorMinX) < 2 or math.abs(px - floorMaxX) < 2 or math.abs(pz - floorMinZ) < 2
			if floorMinX < math.huge and onEdge and pz < floorMaxZ - 2 then
				local top = p.CFrame * CFrame.new(0, p.Size.Y / 2, 0)
				local body = Art.part(
					f,
					"Turret",
					Vector3.new(6, 4.6, 4.6),
					top * CFrame.new(0, 3.4, 0) * CFrame.Angles(0, 0, math.pi / 2),
					Color3.fromRGB(162, 150, 126),
					Enum.Material.Cobblestone
				)
				body.Shape = Enum.PartType.Cylinder
				for i = 0, 7 do
					local d = 5.4 * (1 - i / 8)
					local roof = Art.part(
						f,
						"TurretRoof",
						Vector3.new(0.8, d, d),
						top * CFrame.new(0, 6.6 + i * 0.75, 0) * CFrame.Angles(0, 0, math.pi / 2),
						Color3.fromRGB(63, 86, 105),
						Enum.Material.Slate
					)
					roof.Shape = Enum.PartType.Cylinder
					roof.CastShadow = false
				end
				Art.part(f, "TurretFinial", Vector3.new(0.25, 1.6, 0.25), top * CFrame.new(0, 13, 0), Color3.fromRGB(180, 144, 72), Enum.Material.Metal)
			end
		elseif p:IsA("BasePart") and p.Name == "Tower" then
			local top = p.Size.Y / 2
			Art.part(f, "UpperTower", Vector3.new(8, 16, 8), p.CFrame * CFrame.new(0, top + 8, 0), stone, Enum.Material.Brick)
			Art.part(f, "UpperTowerCornice", Vector3.new(10.5, 1.2, 10.5), p.CFrame * CFrame.new(0, top + 16, 0), stone, Enum.Material.Sandstone)
			for i = 0, 11 do
				local diameter = 12 * (1 - i / 12)
				local roof = Art.part(
					f,
					"CastleSpire",
					Vector3.new(0.85, diameter, diameter),
					p.CFrame * CFrame.new(0, top + 16.8 + i * 0.8, 0) * CFrame.Angles(0, 0, math.pi / 2),
					Color3.fromRGB(63, 86, 105),
					Enum.Material.Slate
				)
				roof.Shape = Enum.PartType.Cylinder
			end
			Art.part(f, "CastleFinial", Vector3.new(0.35, 3, 0.35), p.CFrame * CFrame.new(0, top + 27, 0), Color3.fromRGB(180, 144, 72), Enum.Material.Metal)
			for _, side in { -1, 1 } do
				Art.part(
					f,
					"UpperTowerWindow",
					Vector3.new(1.4, 5, 0.08),
					p.CFrame * CFrame.new(0, top + 10, side * 4.05),
					Color3.fromRGB(35, 45, 53),
					Enum.Material.Slate
				)
			end
			Art.part(f, "TowerCornice", Vector3.new(10, 1, 10), p.CFrame * CFrame.new(0, top, 0), stone, Enum.Material.Sandstone)
			for _, side in { -1, 1 } do
				for n = -1, 1 do
					Art.part(f, "TowerBattlement", Vector3.new(2, 2.5, 2), p.CFrame * CFrame.new(n * 3.5, top + 1.7, side * 4), stone, Enum.Material.Brick)
				end
				Art.part(
					f,
					"ArrowSlit",
					Vector3.new(0.45, 3, 0.06),
					p.CFrame * CFrame.new(0, top - 4, side * 4.02),
					Color3.fromRGB(40, 35, 29),
					Enum.Material.Slate
				)
			end
		elseif p:IsA("BasePart") and p.Name == "GateBeam" then
			local alongX = p.Size.X > p.Size.Z
			for _, side in { -1, 1 } do
				Art.part(
					f,
					"GateIronBand",
					Vector3.new(if alongX then 0.5 else p.Size.X + 0.1, p.Size.Y + 0.1, if alongX then p.Size.Z + 0.1 else 0.5),
					p.CFrame * CFrame.new(if alongX then side * p.Size.X / 3 else 0, 0, if alongX then 0 else side * p.Size.Z / 3),
					IRON,
					Enum.Material.Metal
				)
			end
			-- 門の上の小さな屋根
			Art.part(
				f,
				"GateHood",
				Vector3.new(if alongX then p.Size.X + 1.5 else p.Size.X + 2.2, 0.5, if alongX then p.Size.Z + 2.2 else p.Size.Z + 1.5),
				p.CFrame * CFrame.new(0, p.Size.Y / 2 + 0.25, 0),
				Color3.fromRGB(63, 86, 105),
				Enum.Material.Slate
			)
		end
	end
	-- PBR paving includes its own joints; avoid a grid of raised decorative strips.
	-- 遮蔽物（石の塊）と木箱の作り込み（判定の部品はそのまま、上に飾りを重ねる）
	local props = parent:FindFirstChild("Props")
	if props then
		for _, p in props:GetChildren() do
			if p:IsA("BasePart") and p.Name == "Cover" then
				p.Color = Color3.fromRGB(150, 140, 120)
				Art.part(
					f,
					"CoverCap",
					Vector3.new(p.Size.X + 0.6, 0.5, p.Size.Z + 0.6),
					p.CFrame * CFrame.new(0, p.Size.Y / 2 + 0.25, 0),
					Color3.fromRGB(176, 165, 140),
					Enum.Material.Sandstone
				)
				Art.part(
					f,
					"CoverBase",
					Vector3.new(p.Size.X + 0.6, 0.6, p.Size.Z + 0.6),
					p.CFrame * CFrame.new(0, -p.Size.Y / 2 + 0.3, 0),
					Color3.fromRGB(118, 110, 96),
					Enum.Material.Slate
				)
				local urn = shapedBall(
					f,
					"Urn",
					Vector3.new(1.8, 1.6, 1.8),
					p.CFrame * CFrame.new(0, p.Size.Y / 2 + 1.2, 0),
					Color3.fromRGB(150, 92, 60),
					Enum.Material.Sandstone
				)
				urn.CastShadow = false
				shapedBall(f, "UrnFlowers", Vector3.new(1.6, 1, 1.6), urn.CFrame * CFrame.new(0, 0.9, 0), Color3.fromRGB(96, 124, 62), Enum.Material.LeafyGrass).CastShadow =
					false
			elseif p:IsA("BasePart") and p.Name == "Crate" then
				p.Color = Color3.fromRGB(140, 102, 64)
				for _, y in { -1, 1 } do
					Art.part(
						f,
						"CrateBand",
						Vector3.new(p.Size.X + 0.12, 0.3, p.Size.Z + 0.12),
						p.CFrame * CFrame.new(0, y * (p.Size.Y / 2 - 0.35), 0),
						Color3.fromRGB(86, 60, 38),
						Enum.Material.Wood
					).CastShadow =
						false
				end
			end
		end
	end
	-- 出撃地点のテントは撤去（#176：出撃の間は Art.deployHall）
	-- 城の外：外周の円塔と森（遠景。戦場の外なので判定なし）
	if minX < math.huge then
		local southZ = 0
		for z = southZ - 60, minZ, -80 do
			for _, x in { minX - 8, maxX + 8 } do
				roundTower(f, Vector3.new(x, 0, z), 5.5, 24)
			end
		end
		for i = 0, 15 do
			local side = if i % 2 == 0 then -1 else 1
			local x = (if side < 0 then minX - 26 else maxX + 26) + side * ((i * 13) % 30)
			local z = southZ + 20 - i * ((southZ - minZ + 60) / 16)
			Art.tree(f, Vector3.new(x, -2, z), 1.4 + (i % 3) * 0.2)
		end
		-- 城の外の草地の色むらと茂み（地面の高さ -2.1）
		for k = 0, 5 do
			local z = 20 - k * ((0 - minZ + 60) / 6)
			for _, x in { minX - 45, maxX + 45 } do
				Art.meadow(f, Vector3.new(x, -2.1, z), 30, 10)
				Art.bush(f, Vector3.new(x + ((k * 17) % 20 - 10), -2.1, z + 12), 1.2)
			end
		end
	end
end

-- ギルドの大旗（設計書 #111：ラグナロクオンライン風の、大きな革色の旗。中心にギルドマーク）
-- 柱の上の横木から、縦長の布が下がる。布の縁は金、下は剣先（中央がとがった形）。表と裏にギルドマークと名前。
-- cf は柱の根元（向きは布の表が向く方）。scale 1 で布が幅 6・高さ 9。setBanner で持ち主を替える。
export type Banner = {
	model: Model,
	cloth: { BasePart }, -- 布（革色。持ち主が替わっても色は変えない）
	trim: { BasePart }, -- 縁取り（持ち主の色を少し混ぜた金）
	medallions: { Frame }, -- マークの丸（持ち主の色）
	symbols: { TextLabel }, -- マークの図柄
	names: { TextLabel }, -- ギルド名
}

local LEATHER = Color3.fromRGB(104, 58, 33)
local GOLD = Color3.fromRGB(201, 158, 72)

local function emblem(face: Enum.NormalId, cloth: BasePart, medallions: { Frame }, symbols: { TextLabel }, names: { TextLabel })
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Emblem" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0.6
	gui.MaxDistance = 400
	gui.Parent = cloth
	-- マークの丸：布の上寄り（布の幅の 70%）
	local medal = Instance.new("Frame")
	medal.Name = "Medallion"
	medal.AnchorPoint = Vector2.new(0.5, 0)
	medal.Position = UDim2.fromScale(0.5, 0.1)
	medal.Size = UDim2.fromScale(0.7, 0.7 * cloth.Size.X / cloth.Size.Y)
	medal.BackgroundColor3 = Color3.fromRGB(150, 150, 150)
	medal.Parent = gui
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.5, 0)
	round.Parent = medal
	local ring = Instance.new("UIStroke")
	ring.Color = GOLD
	ring.Thickness = 6
	ring.Parent = medal
	local symbol = Instance.new("TextLabel")
	symbol.Name = "Symbol"
	symbol.BackgroundTransparency = 1
	symbol.AnchorPoint = Vector2.new(0.5, 0.5)
	symbol.Position = UDim2.fromScale(0.5, 0.5)
	symbol.Size = UDim2.fromScale(0.78, 0.78)
	symbol.TextScaled = true
	symbol.Font = Enum.Font.GothamBold
	symbol.TextColor3 = Color3.new(1, 1, 1)
	symbol.Text = ""
	symbol.Parent = medal
	-- ギルドの画像（デカール）。読み込めないときは透けて、下の図柄が見える（設計書 4.7・#108）
	local image = Instance.new("ImageLabel")
	image.Name = "MarkImage"
	image.BackgroundTransparency = 1
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.Size = UDim2.fromScale(0.86, 0.86)
	image.Image = ""
	image.ZIndex = 2
	image.Parent = medal
	local imageRound = Instance.new("UICorner")
	imageRound.CornerRadius = UDim.new(0.5, 0)
	imageRound.Parent = image
	-- 名前：丸の下
	local name = Instance.new("TextLabel")
	name.Name = "GuildName"
	name.BackgroundTransparency = 1
	name.AnchorPoint = Vector2.new(0.5, 0)
	name.Position = UDim2.fromScale(0.5, 0.17 + 0.7 * cloth.Size.X / cloth.Size.Y)
	name.Size = UDim2.fromScale(0.9, 0.16)
	name.TextScaled = true
	name.Font = Enum.Font.Fantasy
	name.TextColor3 = Color3.fromRGB(246, 226, 178)
	name.TextStrokeColor3 = Color3.fromRGB(40, 22, 12)
	name.TextStrokeTransparency = 0.2
	name.Text = ""
	name.Parent = gui
	table.insert(medallions, medal)
	table.insert(symbols, symbol)
	table.insert(names, name)
end

function Art.banner(parent: Instance, cf: CFrame, scale: number?): Banner
	local k = scale or 1
	local W, H = 6 * k, 9 * k -- 布の幅・高さ
	local tail = 2.4 * k -- 燕尾の長さ
	local poleH = H + tail + 5 * k
	local model = Instance.new("Model")
	model.Name = "GuildBanner"
	model.Parent = parent
	local cloth: { BasePart }, trim: { BasePart } = {}, {}
	local medallions: { Frame }, symbols: { TextLabel }, names: { TextLabel } = {}, {}, {}
	-- 左右の2本の柱（丸太）と金の穂先、上の横木。布は柱の間に下がるので、表からも裏からもマークが隠れない
	local span = W / 2 + 0.9 * k
	local pole: BasePart? = nil
	for _, x in { -1, 1 } do
		local post = Art.part(
			model,
			"BannerPole",
			Vector3.new(poleH, 0.6 * k, 0.6 * k),
			cf * CFrame.new(x * span, poleH / 2, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(58, 38, 24)
		)
		post.Shape = Enum.PartType.Cylinder
		pole = pole or post
		local tip = Art.part(model, "BannerFinial", Vector3.new(1, 1, 1) * 0.95 * k, cf * CFrame.new(x * span, poleH + 0.35 * k, 0), GOLD, Enum.Material.Metal)
		tip.Shape = Enum.PartType.Ball
		Art.part(model, "BannerBase", Vector3.new(1.8, 0.7, 1.8) * k, cf * CFrame.new(x * span, 0.35 * k, 0), stone, Enum.Material.Cobblestone)
	end
	local barY = poleH - 1.2 * k
	Art.part(model, "BannerCrossbar", Vector3.new(span * 2, 0.45 * k, 0.45 * k), cf * CFrame.new(0, barY, 0), Color3.fromRGB(58, 38, 24))
	-- 布（横木の少し前に下がる）
	local top = barY - 0.25 * k
	local body = Art.part(model, "BannerCloth", Vector3.new(W, H, 0.18 * k), cf * CFrame.new(0, top - H / 2, 0), LEATHER, Enum.Material.Fabric)
	table.insert(cloth, body)
	-- 剣先：左右の三角で、布の下を中央でとがらせる（くさびを横に向け、布と同じ面に置く）
	for _, side in { -1, 1 } do
		local wedge = Instance.new("WedgePart")
		wedge.Name = "BannerTail"
		wedge.Size = Vector3.new(0.18 * k, tail, W / 2)
		wedge.Color, wedge.Material = LEATHER, Enum.Material.Fabric
		wedge.Anchored = true
		wedge.CanCollide, wedge.CanTouch, wedge.CanQuery = false, false, false
		-- くさびの直角は「下・奥（+Z）」。Y で 90° 回して奥を外側（side）へ、X で 180° 回して直角を上にする
		wedge.CFrame = cf * CFrame.new(side * W / 4, top - H - tail / 2, 0) * CFrame.Angles(0, math.rad(side * 90), 0) * CFrame.Angles(math.rad(180), 0, 0)
		wedge.Parent = model
		table.insert(cloth, wedge)
	end
	-- 金の縁（左右と上）
	for _, x in { -1, 1 } do
		table.insert(
			trim,
			Art.part(model, "BannerTrim", Vector3.new(0.3 * k, H, 0.24 * k), body.CFrame * CFrame.new(x * (W / 2 - 0.15 * k), 0, 0), GOLD, Enum.Material.Fabric)
		)
	end
	table.insert(
		trim,
		Art.part(model, "BannerTrim", Vector3.new(W, 0.4 * k, 0.24 * k), body.CFrame * CFrame.new(0, H / 2 - 0.2 * k, 0), GOLD, Enum.Material.Fabric)
	)
	-- 下の縁（燕尾の付け根）
	table.insert(
		trim,
		Art.part(model, "BannerTrim", Vector3.new(W, 0.25 * k, 0.24 * k), body.CFrame * CFrame.new(0, -H / 2 + 0.12 * k, 0), GOLD, Enum.Material.Fabric)
	)
	-- 表と裏のマーク
	emblem(Enum.NormalId.Front, body, medallions, symbols, names)
	emblem(Enum.NormalId.Back, body, medallions, symbols, names)
	model.PrimaryPart = pole
	local b: Banner = { model = model, cloth = cloth, trim = trim, medallions = medallions, symbols = symbols, names = names }
	return b
end

-- 旗の持ち主を替える。info が nil なら空き（無地の革にマークなし）
-- symbolIcon はマークの図柄（文字）、color はギルドの色、name は表示名、imageId はマークの画像（デカールの番号）
function Art.setBanner(b: Banner, info: { name: string, color: Color3, symbolIcon: string?, imageId: number? }?)
	for _, t in b.trim do
		t.Color = if info then GOLD:Lerp(info.color, 0.35) else GOLD
	end
	for _, m in b.medallions do
		m.BackgroundColor3 = if info then info.color else Color3.fromRGB(120, 110, 95)
		m.BackgroundTransparency = if info then 0 else 0.4
	end
	for _, s in b.symbols do
		s.Text = if info then (info.symbolIcon or "🛡️") else ""
		local img = s.Parent and s.Parent:FindFirstChild("MarkImage")
		if img and img:IsA("ImageLabel") then
			img.Image = if info and info.imageId then `rbxthumb://type=Asset&id={info.imageId}&w=420&h=420` else ""
		end
	end
	for _, n in b.names do
		n.Text = if info then info.name else ""
	end
	b.model:SetAttribute("Owner", if info then info.name else "")
end

return Art
