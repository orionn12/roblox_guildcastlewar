--!strict
-- 通常・試合後とも同じ城内ロビー。主通路と各旗室の入口を空ける。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local WorldText = require(Shared.WorldText)
local Art = require(script.Parent.Parent.Common.MedievalArt)
local CollectionService = game:GetService("CollectionService")
local CastleLobby = {}
local stone = Color3.fromRGB(148, 139, 124)
local trim = Color3.fromRGB(189, 174, 145)
local wood = Color3.fromRGB(77, 49, 36)
local red = Color3.fromRGB(130, 28, 38)

local function piece(parent: Instance, name: string, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material): Part
	local p = Art.part(parent, name, size, CFrame.new(pos), color, material)
	p.CanCollide, p.CanQuery = true, true
	return p
end

local Layout = require(Shared.LobbyLayout)
CastleLobby.roomCenter = Layout.roomCenter

local function vase(parent: Instance, pos: Vector3)
	local pot =
		piece(parent, "FlowerVase", Vector3.new(0.95, 1.25, 0.95), pos + Vector3.new(0, 0.625, 0), Color3.fromRGB(68, 106, 118), Enum.Material.SmoothPlastic)
	pot.Shape = Enum.PartType.Ball
	piece(parent, "VaseRim", Vector3.new(0.65, 0.18, 0.65), pos + Vector3.new(0, 1.25, 0), trim, Enum.Material.Metal)
	for i = -1, 1 do
		local stem = pos + Vector3.new(i * 0.3, 1.8, i * 0.22)
		piece(parent, "FlowerStem", Vector3.new(0.14, 1.6, 0.14), stem, Color3.fromRGB(61, 97, 48), Enum.Material.Wood).CanCollide = false
		local bloom = piece(
			parent,
			"Flower",
			Vector3.new(0.65, 0.4, 0.65),
			stem + Vector3.new(0, 0.8, 0),
			Color3.fromRGB(195 + i * 20, 106, 117),
			Enum.Material.SmoothPlastic
		)
		bloom.Shape, bloom.CanCollide = Enum.PartType.Ball, false
	end
end

local function seat(parent: Instance, pos: Vector3, facing: number)
	local sitting = Instance.new("Seat")
	sitting.Name, sitting.Anchored, sitting.Size = "LoungeSeat", true, Vector3.new(2, 0.25, 2)
	sitting.Transparency = 1
	sitting.CFrame = CFrame.new(pos) * CFrame.Angles(0, facing, 0)
	sitting.Parent = parent
end

-- 室内の小物は通路・射線・着席を妨げない。
local function detail(parent: Instance, name: string, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material): Part
	local p = piece(parent, name, size, pos, color, material)
	p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
	return p
end

local function roomDetails(parent: Instance, center: Vector3, side: number)
	for _, dz in { -21.7, 21.7 } do
		detail(parent, "RoomWainscot", Vector3.new(57, 3.2, 0.4), center + Vector3.new(0, 1.8, dz), wood, Enum.Material.WoodPlanks)
		detail(parent, "WainscotRail", Vector3.new(57, 0.3, 0.7), center + Vector3.new(0, 3.5, dz), trim, Enum.Material.Wood)
	end
	local ceiling = detail(parent, "RoomCeiling", Vector3.new(72, 2, 46), center + Vector3.new(0, 23, 0), stone, Enum.Material.Cobblestone)
	ceiling.CanQuery = true
	ceiling:SetAttribute("RoomRoof", true)
	ceiling.CastShadow = false
	ceiling:SetAttribute("CameraCutaway", true)
	CollectionService:AddTag(ceiling, "CameraOccluder")
	local roomLight = Instance.new("SurfaceLight")
	roomLight.Name, roomLight.Face = "RoomWarmLight", Enum.NormalId.Bottom
	roomLight.Color, roomLight.Brightness, roomLight.Range, roomLight.Angle = Color3.fromRGB(245, 224, 192), 1.5, 40, 160
	roomLight.Shadows, roomLight.Parent = false, ceiling
	for _, dz in { -21, 21 } do
		local mount = center + Vector3.new(side * 14, 7, dz)
		detail(parent, "CandleSconce", Vector3.new(1.6, 0.3, 1), mount, Color3.fromRGB(82, 66, 42), Enum.Material.Metal)
		local candle = detail(
			parent,
			"SconceCandle",
			Vector3.new(0.35, 1.2, 0.35),
			mount + Vector3.new(0, 0.65, 0),
			Color3.fromRGB(221, 207, 167),
			Enum.Material.SmoothPlastic
		)
		local flame = detail(
			parent,
			"SconceFlame",
			Vector3.new(0.2, 0.45, 0.2),
			candle.Position + Vector3.new(0, 0.8, 0),
			Color3.fromRGB(255, 190, 100),
			Enum.Material.Neon
		)
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Brightness, light.Shadows, light.Parent = flame.Color, 24, 1.1, false, flame
	end
	require(script.Parent.Parent.Common.WorldStyle).prop(parent, "Cabinet", CFrame.new(center + Vector3.new(-side * 20, 0, -19.5)), 1)
	require(script.Parent.Parent.Common.WorldStyle).prop(parent, "RoundChest", CFrame.new(center + Vector3.new(side * 17, 0, 19.3)), 1.15)
	local shelf = center + Vector3.new(side * 22, 0, -20.7)
	for _, y in { 1, 3, 5 } do
		detail(parent, "BookShelf", Vector3.new(10, 0.35, 1.6), shelf + Vector3.new(0, y, 0), wood, Enum.Material.Wood)
	end
	for i = 1, 8 do
		local book = detail(
			parent,
			"BoundBook",
			Vector3.new(0.8, 1.2 + i % 3 * 0.2, 1.1),
			shelf + Vector3.new(i - 4.5, 3.8, 0),
			if i % 2 == 0 then Color3.fromRGB(55, 80, 73) else Color3.fromRGB(113, 47, 42),
			Enum.Material.Leather
		)
		book.CFrame *= CFrame.Angles(0, 0, math.rad((i % 3 - 1) * 5))
	end
end

local function lounge(parent: Instance, center: Vector3, side: number)
	local furniture = Instance.new("Folder")
	furniture.Name, furniture.Parent = "ConversationSpace", parent
	piece(furniture, "LoungeRug", Vector3.new(25, 0.14, 22), center + Vector3.new(0, 0.16, 0), Color3.fromRGB(94, 62, 58), Enum.Material.Fabric).CanCollide =
		false
	local sofa = center + Vector3.new(side * 9, 0, 0)
	piece(furniture, "SofaBase", Vector3.new(4, 1, 12), sofa + Vector3.new(0, 1, 0), wood, Enum.Material.Wood)
	piece(furniture, "SofaCushion", Vector3.new(4, 1, 10), sofa + Vector3.new(0, 2, 0), red, Enum.Material.Fabric)
	piece(furniture, "SofaBack", Vector3.new(0.8, 4.2, 12), sofa + Vector3.new(side * 2, 2.5, 0), wood, Enum.Material.Wood)
	for _, dz in { -3.3, 0, 3.3 } do
		local pillow = detail(
			furniture,
			"SofaPillow",
			Vector3.new(0.7, 1.8, 2.4),
			sofa + Vector3.new(side * 1.1, 3.3, dz),
			Color3.fromRGB(167, 111, 59),
			Enum.Material.Fabric
		)
		pillow.CFrame *= CFrame.Angles(0, 0, side * math.rad(12))
	end
	for _, dz in { -3.3, 0, 3.3 } do
		seat(furniture, sofa + Vector3.new(0, 2.65, dz), side * math.pi / 2)
	end
	for _, dz in { -5.7, 5.7 } do
		piece(furniture, "SofaArm", Vector3.new(4.6, 1.2, 0.8), sofa + Vector3.new(0, 3, dz), trim, Enum.Material.Wood)
	end
	for _, dz in { -9, 9 } do
		local chair = center + Vector3.new(-side * 7, 0, dz)
		seat(furniture, chair + Vector3.new(0, 2.45, 0), -side * math.pi / 2)
		if not require(script.Parent.Parent.Common.WorldStyle).prop(furniture, "Chair", CFrame.new(chair) * CFrame.Angles(0, -side * math.pi / 2, 0), 1.2) then
			piece(furniture, "ChairSeat", Vector3.new(3.5, 0.65, 3.5), chair + Vector3.new(0, 2, 0), Color3.fromRGB(136, 89, 57), Enum.Material.Fabric)
			piece(furniture, "ChairBack", Vector3.new(0.65, 4.4, 3.6), chair + Vector3.new(-side * 1.8, 3.4, 0), wood, Enum.Material.Wood)
			detail(furniture, "ChairBackCushion", Vector3.new(0.16, 2.4, 2.7), chair + Vector3.new(-side * 1.43, 3.6, 0), red, Enum.Material.Fabric)
			for _, dx in { -1.3, 1.3 } do
				for _, z in { -1.3, 1.3 } do
					piece(furniture, "ChairLeg", Vector3.new(0.5, 1.7, 0.5), chair + Vector3.new(dx, 0.85, z), wood, Enum.Material.Wood)
				end
			end
		end
	end
	if not require(script.Parent.Parent.Common.WorldStyle).prop(furniture, "Table", CFrame.new(center) * CFrame.Angles(0, math.pi / 2, 0), 1.35) then
		piece(furniture, "CoffeeTable", Vector3.new(6, 0.6, 8), center + Vector3.new(0, 2.7, 0), wood, Enum.Material.WoodPlanks)
		for _, dx in { -2.3, 2.3 } do
			for _, dz in { -3.1, 3.1 } do
				piece(furniture, "TableLeg", Vector3.new(0.65, 2.4, 0.65), center + Vector3.new(dx, 1.2, dz), wood, Enum.Material.Wood)
			end
		end
	end
	vase(furniture, center + Vector3.new(0, 4.1, 0))
	detail(furniture, "TableBook", Vector3.new(1.6, 0.25, 2.1), center + Vector3.new(1, 3.15, -2.1), Color3.fromRGB(61, 84, 73), Enum.Material.Leather)
	local cup = detail(
		furniture,
		"CeramicCup",
		Vector3.new(0.7, 0.8, 0.7),
		center + Vector3.new(-1.8, 3.5, 2),
		Color3.fromRGB(205, 190, 159),
		Enum.Material.SmoothPlastic
	)
	cup.Shape = Enum.PartType.Cylinder
	cup.CFrame *= CFrame.Angles(0, 0, math.pi / 2)
end

-- 城の外側（#171・#172：ロビーの端や上から空が見えないよう、外壁の外にも城の棟・屋根・塔・地面を置く）
local slate = stone
local function roofRidge(parent: Instance, center: Vector3, width: number, length: number, height: number, alongZ: boolean)
	-- 切妻の屋根（2枚の石板）。width は棟と直角の幅、length は棟の長さ
	local rise = width * 0.32
	local run = width / 2
	local slope = math.sqrt(run * run + rise * rise)
	local angle = math.atan(rise / run)
	for _, side in { -1, 1 } do
		local cf = CFrame.new(center + Vector3.new(0, height + rise / 2, 0))
		if alongZ then
			cf *= CFrame.new(side * run / 2, 0, 0) * CFrame.Angles(0, 0, -side * angle)
			Art.part(parent, "WingRoof", Vector3.new(slope + 1, 1, length), cf, slate, Enum.Material.Cobblestone)
			-- 瓦の段（棟と平行の筋）で屋根らしく
			for k = 1, math.floor(slope / 5) do
				Art.part(parent, "RoofCourse", Vector3.new(0.5, 0.35, length), cf * CFrame.new(-slope / 2 + k * 5, 0.6, 0), stone, Enum.Material.Cobblestone).CastShadow =
					false
			end
		else
			cf *= CFrame.new(0, 0, side * run / 2) * CFrame.Angles(side * angle, 0, 0)
			Art.part(parent, "WingRoof", Vector3.new(length, 1, slope + 1), cf, slate, Enum.Material.Cobblestone)
			for k = 1, math.floor(slope / 5) do
				Art.part(parent, "RoofCourse", Vector3.new(length, 0.35, 0.5), cf * CFrame.new(0, 0.6, -slope / 2 + k * 5), stone, Enum.Material.Cobblestone).CastShadow =
					false
			end
		end
	end
	Art.part(
		parent,
		"WingRidge",
		if alongZ then Vector3.new(1.4, 1.2, length + 1) else Vector3.new(length + 1, 1.2, 1.4),
		CFrame.new(center + Vector3.new(0, height + rise + 0.3, 0)),
		stone,
		Enum.Material.Cobblestone
	)
end

local function exteriorTower(parent: Instance, pos: Vector3, radius: number, height: number)
	local body = Art.part(
		parent,
		"LobbyTower",
		Vector3.new(height, radius * 2, radius * 2),
		CFrame.new(pos + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2),
		stone,
		Enum.Material.Cobblestone
	)
	body.Shape = Enum.PartType.Cylinder
	local steps = 12
	for i = 0, steps - 1 do
		local d = (radius * 2 + 3) * (1 - i / steps)
		local roof = Art.part(
			parent,
			"LobbyTowerRoof",
			Vector3.new(radius * 0.28, d, d),
			CFrame.new(pos + Vector3.new(0, height + 0.5 + i * radius * 0.28, 0)) * CFrame.Angles(0, 0, math.pi / 2),
			slate,
			Enum.Material.Slate
		)
		roof.Shape = Enum.PartType.Cylinder
	end
end

local function exterior(rootFolder: Instance)
	local f = Instance.new("Folder")
	f.Name, f.Parent = "CastleExterior", rootFolder
	-- 下は城の中庭の地面（どこから見下ろしても空が見えない）
	Art.part(f, "CourtyardGround", Vector3.new(1600, 2, 1600), CFrame.new(0, -3, 30), stone, Enum.Material.Cobblestone)
	-- 外壁の上の胸壁（石の凸凹）
	for _, x in { -162, 162 } do
		for z = -256, 316, 8 do
			Art.part(f, "OuterMerlon", Vector3.new(3.4, 3, 4), CFrame.new(x, 33.5, z), trim, Enum.Material.Cobblestone)
		end
	end
	for _, z in { -260, 380 } do
		for x = -156, 156, 8 do
			Art.part(f, "OuterMerlon", Vector3.new(4, 3, 3.4), CFrame.new(x, 33.5, z), trim, Enum.Material.Cobblestone)
		end
	end
	-- 東西・南北の棟（外壁の外に、石の建物と切妻の屋根が続く）
	for _, side in { -1, 1 } do
		local cx = side * 204
		Art.part(f, "CastleWing", Vector3.new(82, 28, 668), CFrame.new(cx, 14, 30), stone, Enum.Material.Cobblestone)
		roofRidge(f, Vector3.new(cx, 0, 30), 82, 668, 28, true)
		-- 煙突と屋根窓（屋根の上の目印）
		for z = -220, 280, 70 do
			Art.part(f, "WingChimney", Vector3.new(5, 12, 5), CFrame.new(cx + side * 14, 49, z), Color3.fromRGB(139, 100, 82), Enum.Material.Brick)
			Art.part(f, "ChimneyCap", Vector3.new(6.4, 1, 6.4), CFrame.new(cx + side * 14, 55.5, z), trim, Enum.Material.Sandstone)
		end
		for z = -240, 300, 36 do
			Art.part(f, "WingWindow", Vector3.new(0.4, 6, 3), CFrame.new(side * 163.4, 22, z), Color3.fromRGB(40, 36, 32), Enum.Material.Slate)
		end
	end
	for _, z in { -302, 362 } do
		Art.part(f, "CastleWing", Vector3.new(326, 28, 82), CFrame.new(0, 14, z), stone, Enum.Material.Cobblestone)
		roofRidge(f, Vector3.new(0, 0, z), 82, 326, 28, false)
	end
	for _, x in { -204, 204 } do
		for _, z in { -302, 362 } do
			exteriorTower(f, Vector3.new(x, 0, z), 18, 50)
		end
	end
	for _, z in { -150, 30, 210 } do
		for _, x in { -246, 246 } do
			exteriorTower(f, Vector3.new(x, 0, z), 11, 40)
		end
	end
end

-- 開口を残して壁を分割する。
local function doorway(parent: Instance, x: number, startZ: number, finishZ: number, doorZ: number, name: string)
	for _, segment in { { startZ, doorZ - 6 }, { doorZ + 6, finishZ } } do
		local length = segment[2] - segment[1]
		if length > 0 then
			piece(parent, name, Vector3.new(2, 18, length), Vector3.new(x, 9, (segment[1] + segment[2]) / 2), stone, Enum.Material.Cobblestone)
		end
	end
	piece(parent, "DoorArch", Vector3.new(2.6, 4, 14), Vector3.new(x, 16, doorZ), trim, Enum.Material.Sandstone)
end

function CastleLobby.build(): Folder
	local old = workspace:FindFirstChild("Lobby")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name, root.Parent = "Lobby", workspace
	root:SetAttribute("CastleInterior", true)
	piece(root, "CastleFloor", Vector3.new(324, 2, 640), Vector3.new(0, -1, 60), stone, Enum.Material.Slate)
	local carpetNorth, carpetSouth = Layout.SortiePosition.Z + 5, Layout.PracticeCenter.Z - 30
	local carpetLength, carpetCenter = carpetSouth - carpetNorth, (carpetSouth + carpetNorth) / 2
	piece(root, "RedCarpet", Vector3.new(16, 0.16, carpetLength), Vector3.new(0, 0.18, carpetCenter), red, Enum.Material.Fabric).CanCollide = false
	for _, x in { -7.6, 7.6 } do
		piece(
			root,
			"CarpetGoldBorder",
			Vector3.new(0.3, 0.18, carpetLength),
			Vector3.new(x, 0.21, carpetCenter),
			Color3.fromRGB(185, 145, 67),
			Enum.Material.Fabric
		).CanCollide =
			false
	end

	-- 外壁は高く（#171）。外側には城の棟が続く（exterior）
	for _, x in { -162, 162 } do
		piece(root, "OuterWall", Vector3.new(3, 32, 640), Vector3.new(x, 16, 60), stone, Enum.Material.Cobblestone)
	end
	for _, z in { -260, 380 } do
		piece(root, "OuterWall", Vector3.new(324, 32, 3), Vector3.new(0, 16, z), stone, Enum.Material.Cobblestone)
	end
	-- Seal the inaccessible perimeter behind the deployment gate and training room.
	piece(root, "SortieBackWall", Vector3.new(324, 32, 3), Vector3.new(0, 16, -226.5), stone, Enum.Material.Cobblestone)
	for _, side in { -1, 1 } do
		piece(root, "PracticeSideSeal", Vector3.new(123, 22, 3), Vector3.new(side * 101.5, 11, 299), stone, Enum.Material.Cobblestone)
	end
	exterior(root)
	for i = 1, 16 do
		local c = CastleLobby.roomCenter(i)
		local side = if c.X < 0 then -1 else 1
		local room = Instance.new("Folder")
		room.Name, room.Parent = "FlagRoom" .. i, root
		room:SetAttribute("CameraCutawayRoom", true)
		room:SetAttribute("RoomIndex", i)
		room:SetAttribute("Center", c)
		room:SetAttribute("Entrance", Layout.roomEntrance(i))
		room:SetAttribute("RoomSize", Vector3.new(72, 22, 46))
		piece(room, "RoomCarpet", Vector3.new(50, 0.15, 36), c + Vector3.new(0, 0.18, 0), Color3.fromRGB(91, 41, 44), Enum.Material.Fabric).CanCollide = false
		for _, dz in { -23, 23 } do
			piece(room, "RoomDivider", Vector3.new(72, 22, 2), c + Vector3.new(0, 11, dz), stone, Enum.Material.Cobblestone)
		end
		-- 部屋の入口は中心の高さ。大広間から短い入口の通路で、まっすぐ入る（#173：縦の長い通路は撤去）
		doorway(room, side * 95, c.Z - 23, c.Z + 23, c.Z, "RoomPrivacyWall")
		-- 大広間から部屋の中までの赤い絨毯（金の縁）
		local x1, x2 = side * 8, side * 121
		local mid = Vector3.new((x1 + x2) / 2, 0, c.Z)
		local len = math.abs(x2 - x1)
		piece(room, "RoomCarpetPath", Vector3.new(len, 0.2, 6.5), mid + Vector3.new(0, 0.2, 0), red, Enum.Material.Fabric).CanCollide = false
		for _, dz in { -3.1, 3.1 } do
			piece(room, "CarpetPathBorder", Vector3.new(len, 0.22, 0.3), mid + Vector3.new(0, 0.22, dz), Color3.fromRGB(185, 145, 67), Enum.Material.Fabric).CanCollide =
				false
		end
		lounge(room, c + Vector3.new(side * 10, 0, 0), side)
		roomDetails(room, c, side)
		for _, dz in { -15, 15 } do
			vase(room, c + Vector3.new(side * 24, 0, dz))
		end
	end
	-- 大広間と部屋の間は厚い石組み（通路は作らない）。部屋ごとの入口の通路だけを空ける
	for _, side in { -1, 1 } do
		local edges = { -240 }
		for i = 1, 8 do
			local z = CastleLobby.roomCenter(if side < 0 then i else i + 8).Z
			table.insert(edges, z - 6)
			table.insert(edges, z + 6)
		end
		table.insert(edges, 296)
		for k = 1, #edges, 2 do
			local z1, z2 = edges[k], edges[k + 1]
			if z2 - z1 > 0.5 then
				local mass =
					piece(root, "HallMasonry", Vector3.new(31, 22, z2 - z1), Vector3.new(side * 79.5, 11, (z1 + z2) / 2), stone, Enum.Material.Cobblestone)
				CollectionService:AddTag(mass, "CameraOccluder")
				local cap = detail(
					root,
					"MasonryCoping",
					Vector3.new(32, 0.8, z2 - z1 + 0.4),
					Vector3.new(side * 79.5, 22.4, (z1 + z2) / 2),
					trim,
					Enum.Material.Sandstone
				)
				CollectionService:AddTag(cap, "CameraOccluder")
			end
		end
		for _, z in { -3 * Layout.RoomPitch, Layout.RoomPitch, 3 * Layout.RoomPitch } do
			lounge(root, Vector3.new(side * 39, 0, z + Layout.RoomOffsetZ), side)
		end
		for _, z in { -4 * Layout.RoomPitch, -Layout.RoomPitch, Layout.RoomPitch } do
			vase(root, Vector3.new(side * 49, 0, z + Layout.RoomOffsetZ))
		end
	end
	local practice = Instance.new("Folder")
	practice.Name, practice.Parent = "PracticeRoom", root
	practice:SetAttribute("Center", Layout.PracticeCenter)
	piece(practice, "PracticeRoomFloor", Vector3.new(76, 0.12, 60), Vector3.new(0, 0.06, 330), trim, Enum.Material.Slate).CanCollide = false
	for _, x in { -39, 39 } do
		piece(practice, "RoomDivider", Vector3.new(2, 18, 62), Vector3.new(x, 9, 330), stone, Enum.Material.Cobblestone)
	end
	piece(practice, "RoomDivider", Vector3.new(80, 18, 2), Vector3.new(0, 9, 361), stone, Enum.Material.Cobblestone)
	for _, x in { -25, 25 } do
		piece(practice, "RoomDivider", Vector3.new(30, 18, 2), Vector3.new(x, 9, 299), stone, Enum.Material.Cobblestone)
		vase(practice, Vector3.new(x, 0, 293))
	end
	piece(practice, "DoorArch", Vector3.new(22, 4, 3), Vector3.new(0, 16, 299), trim, Enum.Material.Sandstone)
	for _, x in { -58, 58 } do
		-- 柱は部屋の入口の間（絨毯の道をふさがない）
		for z = -4 * Layout.RoomPitch, 4 * Layout.RoomPitch, Layout.RoomPitch do
			piece(root, "PillarBase", Vector3.new(4.5, 1.5, 4.5), Vector3.new(x, 0.75, z), trim, Enum.Material.Sandstone)
			piece(root, "Pillar", Vector3.new(2.4, 20, 2.4), Vector3.new(x, 10, z), stone, Enum.Material.Marble)
			piece(root, "PillarCapital", Vector3.new(4, 1, 4), Vector3.new(x, 20, z), trim, Enum.Material.Sandstone)
			local lamp = piece(root, "Lantern", Vector3.new(0.6, 1.1, 0.6), Vector3.new(x * 0.91, 7, z), Color3.fromRGB(255, 205, 138), Enum.Material.Neon)
			lamp.Transparency = 0.3
			lamp.CanCollide = false
			local light = Instance.new("PointLight")
			light.Color, light.Brightness, light.Range, light.Shadows = lamp.Color, 0.8, 20, false
			light.Parent = lamp
		end
	end
	local gold = Color3.fromRGB(220, 169, 64)
	for _, x in { -15, 15 } do
		piece(root, "GatePedestal", Vector3.new(5, 2, 5), Vector3.new(x, 1, -224), trim, Enum.Material.Marble)
		for _, y in { 3, 17, 21 } do
			piece(root, "GateGoldCapital", Vector3.new(4.2, 0.65, 4), Vector3.new(x, y, -223.8), gold, Enum.Material.Metal)
		end
		piece(root, "GateRoyalColumn", Vector3.new(2.6, 18, 2.6), Vector3.new(x, 11, -224), stone, Enum.Material.Marble)
	end
	for i = -3, 3 do
		local crown =
			piece(root, "GateCrown", Vector3.new(1.4, 2.4 + (3 - math.abs(i)) * 0.6, 1.2), Vector3.new(i * 2.8, 22, -223.3), gold, Enum.Material.Metal)
		crown.CanCollide = false
	end
	piece(root, "GateGoldLintel", Vector3.new(33, 0.8, 3), Vector3.new(0, 20, -223.8), gold, Enum.Material.Metal)
	for _, x in { -11, 11 } do
		piece(root, "SortiePillar", Vector3.new(3, 18, 3), Vector3.new(x, 9, -224.5), trim, Enum.Material.Sandstone)
	end
	piece(root, "SortieArch", Vector3.new(25, 3, 3), Vector3.new(0, 18, -224.5), trim, Enum.Material.Sandstone)
	local glow = piece(root, "SortieGlow", Vector3.new(18, 14, 0.2), Vector3.new(0, 7, -225), Color3.fromRGB(233, 178, 91), Enum.Material.Neon)
	glow.CanCollide, glow.Transparency = false, 0.75
	for _, p in root:GetDescendants() do
		if
			p:IsA("BasePart")
			and (
				p.Name == "OuterWall"
				or p.Name == "DoorSide"
				or p.Name == "DoorArch"
				or p.Name == "RoomDivider"
				or p.Name == "HallPrivacyWall"
				or p.Name == "RoomPrivacyWall"
				or p.Name == "HallMasonry"
				or p.Name == "Pillar"
				or p.Name == "SortieArch"
			)
		then
			CollectionService:AddTag(p, "CameraOccluder")
		end
	end
	local spawn = Instance.new("SpawnLocation")
	spawn.Name, spawn.Anchored, spawn.Size, spawn.CFrame = "HallSpawn", true, Vector3.new(10, 1, 10), CFrame.new(0, 0.5, 40)
	spawn.Transparency, spawn.CanCollide, spawn.Neutral, spawn.Duration = 1, false, true, 0
	spawn.Parent = root
	local plate = piece(root, "HallTitle", Vector3.new(20, 3, 0.3), Vector3.new(0, 16, -225), wood, Enum.Material.Wood)
	local gui = Instance.new("SurfaceGui")
	gui.Face, gui.Parent = Enum.NormalId.Back, plate
	local label = Instance.new("TextLabel")
	label.Size, label.BackgroundTransparency, label.TextScaled, label.TextColor3 = UDim2.fromScale(1, 1), 1, true, trim
	label.Parent = gui
	WorldText.set(label, "world.deployGate")
	for _, side in { -1, 1 } do
		for _, z in { -140, -24, 92, 208 } do
			local planter = Vector3.new(side * 54, 0, z)
			piece(root, "StoneFlowerPlanter", Vector3.new(5, 1.4, 3.5), planter + Vector3.new(0, 0.7, 0), trim, Enum.Material.Cobblestone)
			for dx = -1, 1 do
				vase(root, planter + Vector3.new(dx * 1.4, 1.4, 0))
			end
		end
	end
	require(script.Parent.Parent.Common.ApprovedScenery).lobby(root)
	require(script.Parent.Parent.Common.WorldStyle).apply(root)
	return root
end

return CastleLobby
