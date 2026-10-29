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
	if pos.Y < 0.5 then
		piece(parent, "VasePedestal", Vector3.new(2.4, 3, 2.4), pos + Vector3.new(0, 1.5, 0), wood, Enum.Material.Wood)
		pos += Vector3.new(0, 3, 0)
	end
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
	local ceiling = detail(parent, "RoomCeiling", Vector3.new(64, 2, 44), center + Vector3.new(side * 3, 23, 0), stone, Enum.Material.Slate)
	parent:SetAttribute("CutawayCenter", center + Vector3.new(side * 3, 0, 0))
	parent:SetAttribute("CutawaySize", Vector3.new(64, 22, 44))
	for _, dz in { -23, 23 } do
		detail(parent, "RoomRoofRim", Vector3.new(72, 2, 2), center + Vector3.new(0, 23, dz), stone, Enum.Material.Slate)
	end
	detail(parent, "RoomRoofRim", Vector3.new(7, 2, 44), center + Vector3.new(-side * 32.5, 23, 0), stone, Enum.Material.Slate)
	detail(parent, "RoomRoofRim", Vector3.new(1, 2, 44), center + Vector3.new(side * 35.5, 23, 0), stone, Enum.Material.Slate)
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
end

local function lounge(parent: Instance, center: Vector3, side: number)
	local furniture = Instance.new("Folder")
	furniture.Name, furniture.Parent = "ConversationSpace", parent
	piece(furniture, "LoungeRug", Vector3.new(25, 0.14, 22), center + Vector3.new(0, 0.16, 0), Color3.fromRGB(91, 41, 44), Enum.Material.Fabric).CanCollide =
		false
	local sofa = center + Vector3.new(side * 6, 0, 0)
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
	for _, dz in { -3.8, 3.8 } do
		local chair = center + Vector3.new(-side * 5.5, 0, dz)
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
end

local function roundTable(parent: Instance, center: Vector3)
	local group = Instance.new("Folder")
	group.Name, group.Parent = "RoundTableSpace", parent
	local top = piece(group, "RoundTable", Vector3.new(0.5, 6.8, 6.8), center + Vector3.new(0, 3.8, 0), wood, Enum.Material.WoodPlanks)
	top.Shape = Enum.PartType.Cylinder
	top.CFrame *= CFrame.Angles(0, 0, math.pi / 2)
	piece(group, "RoundTableFoot", Vector3.new(1.2, 3.5, 1.2), center + Vector3.new(0, 1.75, 0), wood, Enum.Material.Wood)
	vase(group, center + Vector3.new(0, 4.05, 0))
	for i = 0, 2 do
		local angle = i * math.pi * 2 / 3
		local pos = center + Vector3.new(math.sin(angle) * 4.8, 0, math.cos(angle) * 4.8)
		seat(group, pos + Vector3.new(0, 2.45, 0), angle)
		local cf = CFrame.lookAt(pos, center)
		piece(group, "RoundChairSeat", Vector3.new(2.8, 0.5, 2.8), pos + Vector3.new(0, 2, 0), wood, Enum.Material.Wood)
		local back = piece(group, "RoundChairBack", Vector3.new(2.8, 3, 0.4), pos + Vector3.new(0, 3, 0), wood, Enum.Material.Wood)
		back.CFrame = cf * CFrame.new(0, 3, 1.3)
		for _, x in { -1, 1 } do
			for _, z in { -1, 1 } do
				piece(group, "RoundChairLeg", Vector3.new(0.4, 1.8, 0.4), pos + Vector3.new(x, 0.9, z), wood, Enum.Material.Wood)
			end
		end
	end
end

-- 城の外側（#171・#172：ロビーの端や上から空が見えないよう、外壁の外にも城の棟・屋根・塔・地面を置く）
local function exterior(rootFolder: Instance)
	local f = Instance.new("Folder")
	f.Name, f.Parent = "CastleExterior", rootFolder
	Art.part(f, "CourtyardGround", Vector3.new(1600, 2, 1600), CFrame.new(0, -3, 30), stone, Enum.Material.Slate)
	for _, side in { -1, 1 } do
		Art.part(f, "CastleWing", Vector3.new(640, 24, 1280), CFrame.new(side * 486, 12, 60), stone, Enum.Material.Slate)
	end
	Art.part(f, "CastleWing", Vector3.new(324, 24, 440), CFrame.new(0, 12, 582), stone, Enum.Material.Slate)
	Art.part(f, "CastleWing", Vector3.new(324, 80, 440), CFrame.new(0, 40, -448), stone, Enum.Material.Slate)
end

local function doorway(parent: Instance, x: number, startZ: number, finishZ: number, doorZ: number, name: string)
	for _, segment in { { startZ, doorZ - 6 }, { doorZ + 6, finishZ } } do
		local length = segment[2] - segment[1]
		if length > 0 then
			piece(parent, name, Vector3.new(2, 22, length), Vector3.new(x, 11, (segment[1] + segment[2]) / 2), stone, Enum.Material.Cobblestone)
		end
	end
	piece(parent, "DoorArch", Vector3.new(2, 8, 12), Vector3.new(x, 18, doorZ), stone, Enum.Material.Slate)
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
	for _, x in { -164, 164 } do
		piece(root, "OuterWall", Vector3.new(4, 24, 640), Vector3.new(x, 12, 60), stone, Enum.Material.Slate)
	end

	-- Seal the inaccessible perimeter behind the deployment gate and training room.
	piece(root, "SortieBackWall", Vector3.new(324, 80, 3), Vector3.new(0, 40, -226.5), stone, Enum.Material.Cobblestone)
	for _, side in { -1, 1 } do
		piece(root, "PracticeSideSeal", Vector3.new(122, 24, 2), Vector3.new(side * 101, 12, 299), stone, Enum.Material.Cobblestone)
		-- The practice wings are inaccessible masonry, not empty covered corridors.
		piece(root, "PracticeWingFill", Vector3.new(126, 24, 84), Vector3.new(side * 103, 12, 340), stone, Enum.Material.Slate)
		piece(root, "PracticeFrontSeal", Vector3.new(126, 24, 2), Vector3.new(side * 103, 12, 297), stone, Enum.Material.Slate)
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
		piece(room, "RoomCarpet", Vector3.new(69, 0.15, 44), c + Vector3.new(0, 0.18, 0), red, Enum.Material.Fabric).CanCollide = false
		for _, dz in { -23, 23 } do
			piece(room, "RoomDivider", Vector3.new(72, 22, 2), c + Vector3.new(0, 11, dz), stone, Enum.Material.Cobblestone)
		end
		-- 部屋の入口は中心の高さ。大広間から短い入口の通路で、まっすぐ入る（#173：縦の長い通路は撤去）
		doorway(room, side * 95, c.Z - 23, c.Z + 23, c.Z, "RoomPrivacyWall")
		-- 大広間から部屋の中までの赤い絨毯（金の縁）
		local x1, x2 = side * 8, side * 94
		local mid = Vector3.new((x1 + x2) / 2, 0, c.Z)
		local len = math.abs(x2 - x1)
		piece(room, "RoomCarpetPath", Vector3.new(len, 0.2, 6.5), mid + Vector3.new(0, 0.2, 0), red, Enum.Material.Fabric).CanCollide = false
		for _, dz in { -3.1, 3.1 } do
			piece(room, "CarpetPathBorder", Vector3.new(len, 0.22, 0.3), mid + Vector3.new(0, 0.22, dz), Color3.fromRGB(185, 145, 67), Enum.Material.Fabric).CanCollide =
				false
		end
		lounge(room, c + Vector3.new(side * 10, 0, 0), side)
		roundTable(room, c + Vector3.new(-side * 17, 0, -12))
		roomDetails(room, c, side)
		for _, dz in { -15, 15 } do
			vase(room, c + Vector3.new(side * 29, 0, dz))
		end
	end
	for _, side in { -1, 1 } do
		for i = 1, 7 do
			local center = Layout.roomCenter(if side < 0 then i else i + 8)
			detail(root, "RoomCoverJoin", Vector3.new(72, 2, 10), center + Vector3.new(0, 23, 29), stone, Enum.Material.Slate)
		end
		-- Continue the ceiling after the last room to the shared practice room.
		-- These fixed caps never participate in the occupied-room cutaway.
		detail(root, "RoomRowEndCover", Vector3.new(102, 2, 13), Vector3.new(side * 115, 23, 293.5), stone, Enum.Material.Slate)
		detail(root, "RoomRowStartCover", Vector3.new(71, 2, 59), Vector3.new(side * 130.5, 23, -196.5), stone, Enum.Material.Slate)
		detail(root, "PracticeWingCover", Vector3.new(126, 2, 80), Vector3.new(side * 103, 23, 340), stone, Enum.Material.Slate)
		detail(root, "OuterWallCoping", Vector3.new(4, 2, 526), Vector3.new(side * 164, 23, 37), stone, Enum.Material.Slate)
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
				local cap =
					detail(root, "MasonryCoping", Vector3.new(31, 2, z2 - z1), Vector3.new(side * 79.5, 23, (z1 + z2) / 2), trim, Enum.Material.Sandstone)
				CollectionService:AddTag(cap, "CameraOccluder")
			end
		end
		for _, z in { -3 * Layout.RoomPitch, Layout.RoomPitch, 3 * Layout.RoomPitch } do
			lounge(root, Vector3.new(side * 39, 0, z + Layout.RoomOffsetZ), side)
		end
		for _, z in { -4 * Layout.RoomPitch, -Layout.RoomPitch, Layout.RoomPitch } do
			vase(root, Vector3.new(side * 65, 0, z + Layout.RoomOffsetZ))
		end
	end
	local practice = Instance.new("Folder")
	practice.Name, practice.Parent = "PracticeRoom", root
	practice:SetAttribute("Center", Layout.PracticeCenter)
	piece(practice, "PracticeRoomFloor", Vector3.new(76, 0.12, 60), Vector3.new(0, 0.06, 330), trim, Enum.Material.Slate).CanCollide = false
	-- 2026-10-28 会社 #346：左右の壁と前後の壁の角にくぼみがあった。左右の壁を前後の壁の外側の面（z 298〜362）まで、
	-- 前後の壁を左右の壁の外側の面（x ±40）まで伸ばして、四隅をすき間なくつなぐ
	for _, x in { -39, 39 } do
		piece(practice, "RoomDivider", Vector3.new(2, 24, 64), Vector3.new(x, 12, 330), stone, Enum.Material.Cobblestone)
	end
	piece(practice, "RoomDivider", Vector3.new(80, 24, 2), Vector3.new(0, 12, 361), stone, Enum.Material.Cobblestone)
	for _, x in { -25, 25 } do
		piece(practice, "RoomDivider", Vector3.new(30, 24, 2), Vector3.new(x, 12, 299), stone, Enum.Material.Cobblestone)
		vase(practice, Vector3.new(x, 0, 293))
	end
	piece(practice, "DoorArch", Vector3.new(20, 10, 2), Vector3.new(0, 19, 299), stone, Enum.Material.Slate)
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
	local gold = Color3.fromRGB(183, 146, 78)
	for _, side in { -1, 1 } do
		local x = side * 6
		piece(root, "RoyalDoorLeaf", Vector3.new(11.7, 18, 0.5), Vector3.new(x, 9, -224.7), Color3.fromRGB(58, 37, 30), Enum.Material.Wood)
		for _, y in { 3.5, 14.5 } do
			piece(root, "DoorRaisedPanel", Vector3.new(8.5, 5.4, 0.3), Vector3.new(x, y, -224.3), Color3.fromRGB(84, 53, 35), Enum.Material.Wood)
		end
		for _, y in { 1, 9, 17 } do
			piece(root, "DoorMetalBand", Vector3.new(11.3, 0.24, 0.2), Vector3.new(x, y, -224), gold, Enum.Material.Metal)
		end
		piece(root, "DoorHandle", Vector3.new(0.22, 1.4, 0.35), Vector3.new(side * 0.9, 8, -223.8), gold, Enum.Material.Metal)
		piece(root, "SortiePillar", Vector3.new(2.4, 21, 2), Vector3.new(side * 13.2, 10.5, -224), trim, Enum.Material.Slate)
	end
	piece(root, "SortieArch", Vector3.new(29, 2.2, 2), Vector3.new(0, 20, -224), trim, Enum.Material.Slate)
	piece(root, "DoorLintelInset", Vector3.new(24, 0.18, 0.2), Vector3.new(0, 20, -222.9), gold, Enum.Material.Metal)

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

	require(script.Parent.Parent.Common.ApprovedScenery).lobby(root)
	require(script.Parent.Parent.Common.WorldStyle).fountain(root, Vector3.new(38, 0, 0))
	require(script.Parent.Parent.Common.WorldStyle).apply(root)
	return root
end

CastleLobby.furnish = lounge
CastleLobby.roundTable = roundTable
CastleLobby.vase = vase
return CastleLobby
