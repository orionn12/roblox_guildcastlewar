--!strict
-- 光の庭城。全て装飾専用。既存の床・壁・足場の当たり判定は使い回す。
local Art = require(script.Parent.Decoration)
local Garden = {}
local v, at, rgb = Vector3.new, CFrame.new, Color3.fromRGB
local metal, silk, light = Enum.Material.Metal, Enum.Material.Fabric, Enum.Material.Neon
local gold, ivory, navy = rgb(244, 195, 111), rgb(255, 242, 199), rgb(23, 39, 71)
local jade, ocean, coral = rgb(35, 213, 192), rgb(26, 106, 133), rgb(248, 108, 115)
local function turn(rad: number): CFrame
	return CFrame.Angles(0, rad, 0)
end

-- 異なる高さの色石をはめ込む。近景でも同一平面のちらつきを出さない。
local function disc(parent: Instance, cf: CFrame, radius: number, color: Color3, mat: Enum.Material)
	local p = Art.part(parent, "Inlay", v(0.038, radius * 2, radius * 2), cf * CFrame.Angles(0, 0, math.pi / 2), color, mat)
	p.Shape, p.CastShadow = Enum.PartType.Cylinder, false
end

local function leaf(parent: Instance, cf: CFrame, size: Vector3, color: Color3, mat: Enum.Material)
	local p = Art.part(parent, "Petal", size, cf, color, mat)
	-- Ball は最小辺で均一に丸まり、薄い床の模様が点に縮む。球メッシュで縦横比を保つ。
	p.CastShadow = false
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType, mesh.Parent = Enum.MeshType.Sphere, p
end

local function compass(parent: Instance, origin: CFrame, r: number, enamel: Color3, detailed: boolean)
	disc(parent, origin, r, navy, silk)
	disc(parent, origin * at(0, 0.018, 0), r * 0.967, gold, metal)
	disc(parent, origin * at(0, 0.036, 0), r * 0.937, enamel, silk)
	disc(parent, origin * at(0, 0.054, 0), r * 0.785, gold, metal)
	disc(parent, origin * at(0, 0.072, 0), r * 0.769, navy, silk)
	for i = 0, 7 do
		local cf = origin * turn(i * math.pi / 4)
		local accent = if i % 2 == 0 then ivory else gold
		local gem = Art.part(parent, "CompassPoint", v(r * 0.083, 0.05, r * 0.083), cf * at(0, 0.078, -r * 0.858) * turn(math.pi / 4), accent, metal)
		gem.CastShadow = false
		if detailed then
			for _, side in { -1, 1 } do
				leaf(parent, cf * at(side * r * 0.16, 0.108, -r * 0.48) * turn(-side * 0.58), v(r * 0.052, 0.03, r * 0.27), gold, metal)
			end
		end
		if i % 2 == 0 then
			leaf(parent, cf * at(0, 0.105, -r * 0.38), v(r * 0.26, 0.035, r * 0.73), accent, metal)
			leaf(parent, cf * at(0, 0.12, -r * 0.37), v(r * 0.195, 0.035, r * 0.63), enamel, silk)
		end
		local tip = if i % 2 == 0 then 0.69 else 0.52
		leaf(parent, cf * at(0, 0.143 + i * 0.002, -r * tip / 2), v(r * 0.063, 0.03, r * tip), accent, metal)
	end
	disc(parent, origin * at(0, 0.17, 0), r * 0.23, gold, metal)
	disc(parent, origin * at(0, 0.19, 0), r * 0.19, enamel, silk)
	local star = Art.part(parent, "CompassStar", v(r * 0.17, 0.05, r * 0.17), origin * at(0, 0.215, 0) * turn(math.pi / 4), ivory, metal)
	star.CastShadow = false
end

local function flowers(parent: Instance, cf: CFrame, scale: number)
	local green = rgb(30, 119, 103)
	for i = 0, 2 do
		local branch = cf * turn(i * 2.0944)
		local height = scale * (0.72 + (i % 3) * 0.21)
		leaf(
			parent,
			branch * at(0, height * 0.55, scale * 0.63) * CFrame.Angles(-0.6, 0, 0),
			v(scale * 1.88, height * 1.45, scale * 2.47),
			if i % 2 == 0 then green else rgb(88, 165, 95),
			Enum.Material.Grass
		)
		local bud = branch * at(0, height, scale * 0.93)
		local blossom =
			Art.part(parent, "Blossom", v(0.97, 0.97, 0.97) * scale, bud, if i == 2 then ivory elseif i == 0 then gold else coral, Enum.Material.SmoothPlastic)
		blossom.Shape, blossom.CastShadow = Enum.PartType.Ball, false
	end
end

local function lamp(parent: Instance, cf: CFrame, bright: boolean)
	local glass = Art.part(parent, "Prism", v(1.3, 2.5, 1.3), cf * turn(math.pi / 4), if bright then rgb(255, 212, 122) else jade, light)
	for _, side in { -1, 1 } do
		Art.part(parent, "LampFrame", v(1.72, 0.26, 1.72), cf * at(0, side * 1.27, 0) * turn(math.pi / 4), gold, metal)
		Art.part(parent, "LampCap", v(1.1, 1.1, 1.1), cf * at(0, side * 1.49, 0) * CFrame.Angles(0, 0, math.pi / 4), navy, metal)
	end
	if bright then
		local halo = Instance.new("PointLight")
		halo.Color, halo.Range, halo.Brightness, halo.Shadows, halo.Parent = glass.Color, 13, 1.7, false, glass
	end
end

local function pennant(parent: Instance, cf: CFrame, cloth: Color3)
	Art.part(parent, "Finial", v(6.2, 0.3, 0.4), cf * at(0, 4, 0), gold, metal)
	Art.part(parent, "GardenSilk", v(5.2, 8, 0.16), cf, cloth, silk)
	Art.part(parent, "GardenTail", v(3.66, 3.66, 0.16), cf * at(0, -4, -0.02) * CFrame.Angles(0, 0, math.pi / 4), cloth, silk)
	for _, side in { -1, 1 } do
		Art.part(parent, "SilkEdge", v(0.16, 8, 0.1), cf * at(side * 2.37, 0, 0.1), gold, silk)
		Art.part(parent, "SilkEdge", v(0.16, 3.45, 0.1), cf * at(side * 1.19, -5.1, 0.1) * CFrame.Angles(0, 0, -side * math.pi / 4), gold, silk)
	end
	for i = 0, 1 do
		local face = cf * at(0, -0.2, 0.16 + i * 0.08) * CFrame.Angles(0, 0, math.pi / 4)
		local size = 2.55 - 0.59 * i
		Art.part(parent, "WovenStar", v(size, size, 0.1), face, if i == 0 then gold else navy, silk)
	end
	Art.part(parent, "WovenHeart", v(1.07, 1.07, 0.1), cf * at(0, -0.2, 0.32) * CFrame.Angles(0, 0, math.pi / 4), ivory, silk)
end

-- 結晶に八つの面を付ける。透明化と復帰は破壊演出と一緒に行う。
local function crystal(heart: BasePart)
	local mesh = Instance.new("BlockMesh")
	mesh.Scale, mesh.Parent = v(0.44, 0.56, 0.44), heart
	local tones = { rgb(39, 186, 222), rgb(154, 253, 255), rgb(34, 132, 216), rgb(68, 236, 225) }
	for _, side in { -1, 1 } do
		for i = 1, 4 do
			local facet = Instance.new("CornerWedgePart")
			facet.Name = "CrystalFacet"
			facet.Anchored, facet.CanCollide, facet.CanTouch, facet.CanQuery, facet.CastShadow = true, false, false, false, false
			facet.Material, facet.Transparency, facet.Reflectance = Enum.Material.SmoothPlastic, 0.055, 0.055
			facet.Size = v(2.18, 3.78, 2.18)
			facet.Color = if side == 1 then tones[i] else tones[5 - i]:Lerp(navy, 0.35)
			facet.CFrame = at(heart.CFrame.Position)
				* turn(i * math.pi / 2 + 0.25)
				* CFrame.Angles(if side == 1 then 0 else math.pi, 0, 0)
				* at(-1.09, 1.89, 1.09)
			facet.Parent = heart
		end
	end
end

-- 水面の縁の星と噴き上がる水滴。寿命と数を制限し、物理部品や更新処理を増やさない。
local function spring(parent: Instance, wall: BasePart)
	local pos = wall.CFrame.Position - v(0, wall.Size.X / 2, 0)
	local radius = wall.Size.Y / 2
	for i = 0, 7 do
		local cf = at(pos) * turn((i + 0.5) * math.pi / 4) * at(0, 0.25, radius * 1.19)
		flowers(parent, cf, 1.46)
	end
	local drops = Instance.new("Attachment")
	drops.Name = "BasinMist"
	drops.Position = wall.CFrame:PointToObjectSpace(pos + v(0, 4.9, 0))
	drops.Orientation = v(0, 0, -90)
	drops.Parent = wall
	local glint = Instance.new("ParticleEmitter")
	glint.Name = "WaterGlints"
	glint.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	glint.Color = ColorSequence.new(ivory, jade)
	glint.Size = NumberSequence.new(0.65, 0.22)
	glint.Speed = NumberRange.new(7, 10)
	glint.Lifetime = NumberRange.new(0.6, 0.93)
	glint.SpreadAngle = Vector2.new(49, 49)
	glint.LightEmission, glint.Rate, glint.Acceleration = 0.6, 14, v(0, -22, 0)
	glint.Parent = drops
end

local function crossing(parent: Instance, p: BasePart)
	local x = p.Size.X / 2
	for _, side in { -1, 1 } do
		local cf = p.CFrame * at(x * side, 0.25, 0)
		Art.part(parent, "GoldenKerb", v(0.38, 0.09, 8), cf, gold, metal)
		for _, bank in { -1, 1 } do
			local corner = cf * at(side * 1.4, 0, bank * 3)
			flowers(parent, corner * at(0, 1.9, 0), 1.12)
			Art.part(parent, "BeaconPost", v(1.4, 4, 1.4), corner * at(0, 2, 0), navy, metal)
			lamp(parent, corner * at(0, 4.9, 0), false)
		end
	end
end

local palette: { [string]: Color3 } = {
	WallPlinth = navy,
	StringCourse = gold,
	StoneCoping = rgb(63, 105, 135),
	PillarCap = gold,
	Merlon = rgb(222, 224, 212),
	TurretRoof = ocean,
	CastleSpire = navy,
	TurretFinial = gold,
	Tapestry = rgb(33, 119, 159),
	TapestryTrim = gold,
	TapestryEmblem = ivory,
	Altar = navy,
	AltarTrim = gold,
	BrazierBowl = gold,
	BrazierStand = navy,
	CanalBank = rgb(76, 123, 143),
	CarpetGoldBorder = gold,
	CarpetPathBorder = gold,
	RedCarpet = rgb(29, 99, 138),
	RoomCarpetPath = rgb(37, 128, 143),
	RoomCarpet = rgb(158, 46, 78),
	DoorMetalBand = gold,
	DoorHandle = gold,
	DoorLintelInset = gold,
	SortiePillar = navy,
	SortieArch = ocean,
}

local function hall(parent: Instance)
	for i = 0, 7 do
		local z = 60 + (i - 3.5) * 58
		compass(parent, at(0, 0.36, z), 7.45, ocean, false)
		for _, side in { -1, 1 } do
			for _, offset in { -6.7, 6.7 } do
				local cf = at(side * 15, 0, z + offset)
				disc(parent, cf * at(0, 0.04, 0), 2.98, gold, metal)
				disc(parent, cf * at(0, 0.08, 0), 2.68, navy, silk)
				flowers(parent, cf, 1.24)
				Art.part(parent, "LanternStem", v(0.46, 4.6, 0.46), cf * at(0, 2.3, 0), gold, metal)
				lamp(parent, cf * at(0, 5, 0), false)
			end
		end
	end
	for _, side in { -1, 1 } do
		for _, x in { 14, 23, 32 } do
			local cf = at(x * side, 0, -223.6)
			pennant(parent, cf * at(0, 11, 0), if x == 23 then ocean else navy)
			lamp(parent, cf * at(0, 5, 1), true)
			flowers(parent, cf * at(0, 0, 1.2), 1.72)
		end
		for _, y in { 3.5, 14.5 } do
			local panel = at(6 * side, y, -223.94) * CFrame.Angles(0, 0, math.pi / 4)
			Art.part(parent, "GateSeal", v(3.5, 3.5, 0.18), panel, gold, metal)
			Art.part(parent, "GateSeal", v(3.07, 3.07, 0.2), panel * at(0, 0, 0.08), navy, metal)
			Art.part(parent, "GateGem", v(1.5, 1.5, 0.22), panel * at(0, 0, 0.16), jade, light)
		end
		for _, z in { -214, -196 } do
			for dx = 0, 2 do
				flowers(parent, at((16 + dx * 3) * side, 0, z), 1.36)
			end
			lamp(parent, at(19 * side, 3.1, z), false)
		end
	end
	compass(parent, at(0, 0.33, -205), 11.5, ocean, true)
end

local function chamber(parent: Instance, guild: boolean)
	local color = if guild then rgb(48, 121, 152) else rgb(166, 62, 97)
	compass(parent, at(0, 0.18, -19), 9, color, true)
	compass(parent, at(0, 0.18, 17), 7, color, false)
	for _, s in { -1, 1 } do
		for _, d in { 25, 26 } do
			Art.part(parent, "Loom", v(if d == 25 then 0.16 else 0.48, 0.04, 73), at(s * d, 0.17, 0), gold, silk)
			Art.part(parent, "Loom", v(52, 0.04, if d == 25 then 0.16 else 0.48), at(0, 0.17, s * (d + 10)), gold, silk)
		end
		for _, z in { -30, -12, 6, 24 } do
			local edge = at(s * 28, 0, z) * turn(-s * math.pi / 2)
			pennant(parent, edge * at(0, 10, 0), color)
			lamp(parent, edge * at(0, 6, 1.8), true)
			flowers(parent, edge * at(0, 0, 1), 1.45)
		end
		if not guild then
			for _, x in { 12, 22 } do
				pennant(parent, at(x * s, 10, -40), if x == 12 then color else navy)
			end
		end
		for _, x in { 5.8, 23 } do
			flowers(parent, at(s * x, 0, -37.6), 1.68)
		end
		for _, z in { -22, 4 } do
			local rug = at(s * (if z == -22 then 16 else 15), 0.18, z)
			disc(parent, rug, 6.4, gold, metal)
			disc(parent, rug * at(0, 0.03, 0), 6.24, navy, silk)
			disc(parent, rug * at(0, 0.06, 0), 5.68, color, silk)
		end
		lamp(parent, at(s * 4, 7, -38), true)
	end
	Art.part(parent, "Mantel", v(11.2, 0.44, 3.2), at(0, 9, -39.8), gold, metal)
end

function Garden.finish(root: Instance)
	if root:FindFirstChild("LightGarden") then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "LightGarden"
	local kind = root:GetAttribute("RoomKind")
	local inside = kind ~= nil or root:GetAttribute("CastleInterior")
	local pillars = 0
	for _, p in root:GetDescendants() do
		if p.Name == "FountainCollider" and p:IsA("BasePart") then
			spring(folder, p)
		end
		if not p:IsA("BasePart") or p.Transparency >= 1 or p:GetAttribute("PreserveAssetAppearance") then
			continue
		end
		local name = p.Name
		if palette[name] then
			p.MaterialVariant = ""
			p.Color = palette[name]
		elseif name == "Carpet" then
			p.Color = if kind == "guild" then rgb(33, 83, 117) else rgb(139, 51, 81)
		elseif name == "Keepheart" then
			crystal(p)
			local base = at(p.CFrame.Position - v(0, 3.95, 0))
			disc(folder, base, 3.83, gold, metal)
			disc(folder, base * at(0, 0.04, 0), 3.62, ocean, metal)
			disc(folder, base * at(0, 0.08, 0), 2.9, jade, light)
			disc(folder, base * at(0, 0.12, 0), 2.7, navy, metal)
			compass(folder, at(p.CFrame.Position + v(0, -4.96, 7.6)), 15.8, ocean, true)
			for _, s in { -1, 1 } do
				for _, x in { 5.8, 13.5 } do
					local cf = at(p.CFrame.Position + v(x * s, -5, -8.6))
					pennant(folder, cf * at(0, 9, 0), if x == 5.8 then ocean else navy)
					flowers(folder, cf, 1.48)
					lamp(folder, cf * at(0, 4, 1), true)
				end
			end
		elseif name == "CanalBridge" then
			crossing(folder, p)
		elseif name == "Pillar" and not inside then
			pillars += 1
			if pillars % 4 == 0 then
				flowers(folder, at(p.CFrame.Position + v(0, p.Size.Y / 2, 0)), 1.22)
			else
				disc(folder, at(p.CFrame.Position + v(0, p.Size.Y / 2 + 0.04, 0)), 1.06, gold, metal)
			end
		elseif name == "BrazierFire" then
			lamp(folder, p.CFrame * at(0, 0.5, 0), false)
		elseif name:sub(1, 6) == "Floor_" or name == "StartFloor" then
			local feature = p:GetAttribute("Feature")
			p.MaterialVariant = ""
			p.Material = Enum.Material.Pavement
			p.Color = if feature == "symbol" then rgb(103, 136, 149) elseif feature == "hall" then rgb(159, 149, 135) else rgb(127, 146, 152)
		elseif name == "Wall" then
			p.Color = rgb(232, 231, 215)
		end
	end
	if kind then
		chamber(folder, kind == "guild")
	elseif inside then
		hall(folder)
	end
	folder.Parent = root
end
return Garden
