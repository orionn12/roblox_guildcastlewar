--!strict
-- ロビーの広場と施設（設計書 4.8）。
-- 施設に近づくと ProximityPrompt が出て、クライアントが画面を開く（属性 Opens に画面名）。
-- 出撃門は1つ。募集先は掲示板で選ぶ。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local WorldText = require(Shared.WorldText)
local MedievalArt = require(script.Parent.Parent.Common.MedievalArt)
local Progression = require(Shared.Progression)
local GuildStore = require(script.Parent.Parent.Common.GuildStore)
local CollectionService = game:GetService("CollectionService")

-- ランキング上位の大旗の位置（石畳の外側。北4・南4（出撃門を避ける）・東西1ずつ。家・木・通りに重ならない）
local RANK_BANNER_SPOTS: { Vector3 } = {}
for i = 1, 12 do
	local angle = math.rad(15 + (i - 1) * 30)
	table.insert(RANK_BANNER_SPOTS, Vector3.new(math.cos(angle) * 125, 0, math.sin(angle) * 125))
end
local rankBanners: { [number]: MedievalArt.Banner? } = {}
local rankBannerFolder: Folder? = nil
local weeklyBanners: { [number]: MedievalArt.Banner? } = {}
local weeklyBannerFolder: Folder? = nil
local WEEKLY_BANNER_SPOTS: { Vector3 } = {}
for i = 1, 3 do
	table.insert(WEEKLY_BANNER_SPOTS, Vector3.new(-42, 0, -30 * i))
	table.insert(WEEKLY_BANNER_SPOTS, Vector3.new(42, 0, -30 * i))
end

local LobbyWorld = {}

export type Entrance = {
	model: Model,
	cloth: BasePart,
	labels: { TextLabel },
	prompt: ProximityPrompt,
	guildId: string?,
}

local entrances: { Entrance } = {}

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

local function entrance(parent: Instance, index: number, pos: Vector3): Entrance
	local model = Instance.new("Model")
	model.Name = "FlagEntrance" .. index
	model.Parent = parent
	local base = part(model, "Base", Vector3.new(8, 1, 8), CFrame.new(pos + Vector3.new(0, 0.5, 0)), Color3.fromRGB(120, 110, 100), Enum.Material.Cobblestone)
	base.Transparency = 1
	base.CanCollide = false
	local cloth = part(model, "Cloth", Vector3.new(10, 2, 0.2), CFrame.new(pos + Vector3.new(0, 25, -3.2)), Color3.fromRGB(200, 200, 200), Enum.Material.Fabric)
	cloth.CanCollide = false
	local labels: { TextLabel } = {}
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 30
		gui.Parent = cloth
		local l = Instance.new("TextLabel")
		l.Size = UDim2.fromScale(1, 1)
		l.BackgroundTransparency = 1
		l.TextScaled = true
		l.Font = Enum.Font.GothamBold
		l.TextColor3 = Color3.new(1, 1, 1)
		l.TextStrokeTransparency = 0.3
		WorldText.set(l, "world.entranceEmpty")
		l.Parent = gui
		table.insert(labels, l)
	end
	local prompt = Instance.new("ProximityPrompt")
	WorldText.prompt(prompt, "world.entranceAction", "world.entranceObject")
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt:SetAttribute("Entrance", index)
	prompt:SetAttribute("Opens", "board")
	prompt.Parent = base
	return { model = model, cloth = cloth, labels = labels, prompt = prompt, guildId = nil }
end

local CastleLobby = require(script.Parent.CastleLobby)
local roomBanners: { [number]: MedievalArt.Banner } = {}
local interiorBanners: { [number]: { MedievalArt.Banner } } = {}
function LobbyWorld.build(): Folder
	local root = CastleLobby.build()
	table.clear(entrances)
	for _, banners in interiorBanners do
		for _, banner in banners do
			banner.model:Destroy()
		end
	end
	table.clear(interiorBanners)
	table.clear(roomBanners)
	table.clear(rankBanners)
	table.clear(weeklyBanners)
	table.clear(RANK_BANNER_SPOTS)
	table.clear(WEEKLY_BANNER_SPOTS)
	local flagFolder = Instance.new("Folder")
	flagFolder.Name, flagFolder.Parent = "FlagEntrances", root
	table.insert(entrances, entrance(flagFolder, 1, require(Shared.LobbyLayout).SortiePosition))
	LobbyWorld.setEntrance(1, nil)
	for i = 1, 16 do
		local c = require(Shared.LobbyLayout).roomEntrance(i)
		local side = if c.X < 0 then -1 else 1
		roomBanners[i] = MedievalArt.banner(root, CFrame.new(c + Vector3.new(-side * 5, 0, -9)) * CFrame.Angles(0, side * math.pi / 2, 0), 0.85)
		roomBanners[i].model.Name = "TeamRoomBanner" .. i
		interiorBanners[i] = {}
		for slot = 1, 3 do
			local center = require(Shared.LobbyLayout).roomCenter(i)
			local banner = MedievalArt.banner(root, CFrame.new(center + Vector3.new((slot - 2) * 16, 0, -17)), 0.65)
			banner.model.Name = "InteriorGuildFlag" .. i .. "_" .. slot
			banner.model.Parent = nil
			table.insert(interiorBanners[i], banner)
		end
	end
	local ranks = Instance.new("Folder")
	ranks.Name, ranks.Parent = "RankBanners", root
	rankBannerFolder = ranks
	local weekly = Instance.new("Folder")
	weekly.Name, weekly.Parent = "WeeklyRankBanners", root
	weeklyBannerFolder = weekly
	for i = 1, 12 do
		table.insert(RANK_BANNER_SPOTS, Vector3.new((if (i - 1) % 6 < 3 then -1 else 1) * (22 + ((i - 1) % 3) * 16), 0, -214 + math.floor((i - 1) / 6) * 16))
	end
	for i = 1, 6 do
		table.insert(WEEKLY_BANNER_SPOTS, Vector3.new((if i <= 3 then -1 else 1) * (22 + ((i - 1) % 3) * 16), 0, -182))
	end
	LobbyWorld.setFlagRooms({})
	return root
end

function LobbyWorld.setFlagRooms(teams: { any })
	if not workspace:FindFirstChild("Lobby") then
		return
	end
	for i, banner in roomBanners do
		local team = teams[i]
		local guild = if team then GuildStore.get(team.flagGuildId or team.id) else nil
		local mark = if team and team.mark then team.mark elseif guild then guild.mark else nil
		local definition = mark and Progression.MarkSymbols[mark.symbol]
		local guildIds = if guild then GuildStore.allianceMembers(guild) else {}
		if guild and #guildIds == 0 then
			guildIds = { guild.id }
		end
		table.sort(guildIds)
		for slot, inside in interiorBanners[i] do
			local member = if guildIds[slot] then GuildStore.get(guildIds[slot]) else nil
			inside.model.Parent = if member then workspace.Lobby else nil
			if member then
				local symbol = member.mark and Progression.MarkSymbols[member.mark.symbol]
				local color = Progression.FlagColors[member.colorIndex] or Progression.FlagColors[1]
				MedievalArt.setBanner(inside, {
					name = member.name,
					color = Color3.fromRGB(table.unpack(color.rgb)),
					symbolIcon = symbol and symbol.icon,
					imageId = member.mark and member.mark.image,
				})
				inside.model:SetAttribute("GuildId", member.id)
			end
		end
		banner.model:SetAttribute("TeamId", if team then team.id else "")
		MedievalArt.setBanner(banner, {
			name = if team then team.name else "空き",
			color = if team then Color3.fromRGB(team.color[1], team.color[2], team.color[3]) else Color3.fromRGB(97, 78, 67),
			imageId = if mark then mark.image elseif team then team.image else nil,
			symbolIcon = if definition then definition.icon elseif not team then "—" else nil,
		})
	end
end

-- 閉じた城内の一室。屋外への入口・木の天井梁は作らない。戦闘はできない
local function hallShell(root: Instance, w: number, d: number, h: number, floorColor: Color3, floorMat: Enum.Material, wallColor: Color3)
	part(root, "Ground", Vector3.new(400, 2, 400), CFrame.new(0, -1.5, 0), wallColor, Enum.Material.Cobblestone)
	part(root, "RoomFloor", Vector3.new(w, 1, d), CFrame.new(0, -0.5, 0), floorColor, floorMat)
	for _, side in { -1, 1 } do
		part(root, "RoomWall", Vector3.new(2, h, d + 2), CFrame.new(side * (w / 2 + 1), h / 2, 0), wallColor, Enum.Material.Cobblestone)
		MedievalArt.part(
			root,
			"WallPlinth",
			Vector3.new(2.6, 1.4, d + 2),
			CFrame.new(side * (w / 2 + 1), 0.7, 0),
			Color3.fromRGB(110, 102, 90),
			Enum.Material.Slate
		)
	end
	part(root, "RoomWall", Vector3.new(w + 4, h, 2), CFrame.new(0, h / 2, -(d / 2 + 1)), wallColor, Enum.Material.Cobblestone)
	-- Reserved guild/private servers are sealed interiors; leaving uses the room menu.
	part(root, "RoomWall", Vector3.new(w + 4, h, 2), CFrame.new(0, h / 2, d / 2 + 1), wallColor, Enum.Material.Cobblestone)
	for _, side in { -1, 1 } do
		part(root, "StoneSurround", Vector3.new(120, h, d + 244), CFrame.new(side * (w / 2 + 62), h / 2, 0), wallColor, Enum.Material.Cobblestone)
		part(root, "StoneSurround", Vector3.new(w + 4, h, 120), CFrame.new(0, h / 2, side * (d / 2 + 62)), wallColor, Enum.Material.Cobblestone)
	end
	local ceiling = part(root, "RoomCollisionCeiling", Vector3.new(w + 4, 1, d + 4), CFrame.new(0, h + 0.5, 0), wallColor, Enum.Material.Cobblestone)
	ceiling.Transparency, ceiling.CanQuery, ceiling.CanTouch, ceiling.CastShadow = 1, false, false, false
	require(script.Parent.Parent.Common.WorldStyle).roomLight(root, w - 4, d - 4, h)
	local spawn = Instance.new("SpawnLocation")
	spawn.Anchored, spawn.Size, spawn.CFrame = true, Vector3.new(8, 1, 8), CFrame.new(0, 0.5, d / 2 - 8)
	spawn.Transparency, spawn.CanCollide, spawn.Neutral, spawn.Duration = 1, false, true, 0
	spawn.Parent = root
	for _, piece in root:GetDescendants() do
		if piece:IsA("BasePart") and (piece.Name == "RoofBeam" or piece.Name == "RoomWall" or piece.Name == "Pillar" or piece.Name == "DoorLintel") then
			piece.CanQuery = true
			CollectionService:AddTag(piece, "CameraOccluder")
		end
	end
end

local function longTable(root: Instance, cf: CFrame, length: number)
	local style = require(script.Parent.Parent.Common.WorldStyle)
	local detailed = style.prop(root, "Table", cf * CFrame.new(0, 0, -13.5) * CFrame.Angles(0, math.pi / 2, 0), 1)
	if detailed then
		for _, z in { -4.5, 4.5, 13.5 } do
			style.prop(root, "Table", cf * CFrame.new(0, 0, z) * CFrame.Angles(0, math.pi / 2, 0), 1)
		end
	else
		MedievalArt.part(root, "LongTable", Vector3.new(4, 0.5, length), cf * CFrame.new(0, 3, 0), Color3.fromRGB(110, 72, 44), Enum.Material.WoodPlanks).CanCollide =
			true
		for _, z in { -length / 2 + 1, length / 2 - 1 } do
			for _, x in { -1.5, 1.5 } do
				MedievalArt.part(root, "TableLeg", Vector3.new(0.5, 2.8, 0.5), cf * CFrame.new(x, 1.4, z), Color3.fromRGB(80, 52, 32), Enum.Material.Wood)
			end
		end
	end
	for _, side in { -1, 1 } do
		MedievalArt.part(
			root,
			"Bench",
			Vector3.new(1.4, 0.4, length - 1),
			cf * CFrame.new(side * 3.2, 1.6, 0),
			Color3.fromRGB(100, 66, 40),
			Enum.Material.WoodPlanks
		)
	end
	for z = -length / 2 + 3, length / 2 - 3, 6 do
		MedievalArt.part(root, "Candle", Vector3.new(0.3, 0.9, 0.3), cf * CFrame.new(0, 3.7, z), Color3.fromRGB(236, 226, 200), Enum.Material.SmoothPlastic)
		local flame =
			MedievalArt.part(root, "CandleFlame", Vector3.new(0.25, 0.4, 0.25), cf * CFrame.new(0, 4.35, z), Color3.fromRGB(255, 180, 80), Enum.Material.Neon)
		flame.CastShadow = false
		MedievalArt.part(root, "Tankard", Vector3.new(0.6, 0.8, 0.6), cf * CFrame.new(1, 3.65, z + 1.5), Color3.fromRGB(150, 140, 120), Enum.Material.Metal)
		MedievalArt.part(root, "Platter", Vector3.new(1.4, 0.15, 1.4), cf * CFrame.new(-1, 3.3, z - 1.2), Color3.fromRGB(180, 170, 150), Enum.Material.Metal)
	end
end

local function fireplace(root: Instance, cf: CFrame)
	MedievalArt.part(root, "Hearth", Vector3.new(10, 9, 3), cf * CFrame.new(0, 4.5, 0), Color3.fromRGB(150, 138, 118), Enum.Material.Cobblestone).CanCollide =
		true
	MedievalArt.part(root, "HearthOpening", Vector3.new(5, 4, 0.4), cf * CFrame.new(0, 2.2, 1.4), Color3.fromRGB(30, 22, 18), Enum.Material.Slate)
	MedievalArt.part(root, "Mantel", Vector3.new(11, 0.8, 3.6), cf * CFrame.new(0, 5.2, 0.3), Color3.fromRGB(176, 165, 140), Enum.Material.Sandstone)
	local fire = MedievalArt.part(root, "HearthFire", Vector3.new(3, 1.6, 0.6), cf * CFrame.new(0, 1, 1.5), Color3.fromRGB(255, 130, 50), Enum.Material.Neon)
	fire.Transparency = 1
	local flame = Instance.new("ParticleEmitter")
	flame.Name, flame.Texture = "HearthFlames", "rbxasset://textures/particles/fire_main.dds"
	flame.Rate, flame.Speed, flame.Lifetime = 18, NumberRange.new(1.5, 3), NumberRange.new(0.35, 0.65)
	flame.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.8), NumberSequenceKeypoint.new(1, 0.1) })
	flame.Color = ColorSequence.new(Color3.fromRGB(255, 226, 150), Color3.fromRGB(181, 54, 14))
	flame.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	flame.LightEmission, flame.SpreadAngle = 0.7, Vector2.new(15, 15)
	flame.Parent = fire
	local light = Instance.new("PointLight")
	light.Color, light.Range, light.Brightness = Color3.fromRGB(255, 182, 110), 20, 1.2
	light.Parent = fire
end

-- ルームの建物を建てる（room は MatchBridge.Room）
function LobbyWorld.buildRoom(room: { [string]: any }): Folder
	local old = workspace:FindFirstChild("Lobby")
	if old then
		old:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = "Lobby"
	root.Parent = workspace
	root:SetAttribute("RoomKind", room.kind)
	if room.kind == "guild" then
		local board = Instance.new("Folder")
		board.Name, board.Parent = "GuildRecordBoard", root
		local frame = part(board, "MonitorFrame", Vector3.new(0.7, 11.5, 19), CFrame.new(-28.9, 9.2, 12), Color3.fromRGB(36, 43, 51), Enum.Material.Metal)
		frame.CanCollide = false
		local screen =
			part(board, "RecordScreen", Vector3.new(0.16, 10.5, 18), CFrame.new(-28.47, 9.2, 12), Color3.fromRGB(228, 237, 238), Enum.Material.SmoothPlastic)
		screen.CanCollide, screen.CastShadow = false, false
		local display = Instance.new("SurfaceGui")
		display.Name, display.Face, display.CanvasSize = "RecordDisplay", Enum.NormalId.Right, Vector2.new(1200, 700)
		display.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		display.LightInfluence, display.Brightness = 0, 1
		display.Parent = screen
		local title = Instance.new("TextLabel")
		title.Name, title.Size, title.Position = "RecordTitle", UDim2.fromScale(0.9, 0.16), UDim2.fromScale(0.05, 0.035)
		title.BackgroundTransparency, title.TextColor3, title.TextSize = 1, Color3.fromRGB(36, 54, 67), 86
		title.Font, title.TextXAlignment = Enum.Font.GothamBold, Enum.TextXAlignment.Left
		title.Parent = display
		WorldText.set(title, "room.recordTitle")
		for i, key in { "room.recordWins", "room.recordCaptures", "room.recordUnranked" } do
			local row = Instance.new("Frame")
			row.Name, row.Size, row.Position = "Record" .. i, UDim2.fromScale(0.9, 0.2), UDim2.fromScale(0.05, 0.22 + (i - 1) * 0.24)
			row.BackgroundColor3, row.BackgroundTransparency, row.BorderSizePixel = Color3.fromRGB(199, 215, 219), 0.55, 0
			row:SetAttribute("RecordKey", key)
			row.Parent = display
			local label = Instance.new("TextLabel")
			label.Name, label.Size, label.Position = "RecordValue", UDim2.fromScale(0.93, 1), UDim2.fromScale(0.035, 0)
			label.BackgroundTransparency, label.TextColor3 = 1, Color3.fromRGB(30, 57, 69)
			label.TextSize, label.Font, label.TextXAlignment = 86, Enum.Font.GothamBold, Enum.TextXAlignment.Left
			label.TextScaled = true
			local textLimit = Instance.new("UITextSizeConstraint")
			textLimit.MinTextSize, textLimit.MaxTextSize, textLimit.Parent = 40, 86, label
			label.Parent = row
			WorldText.set(label, "common.loadingShort")
		end
		local indicator =
			part(board, "MonitorIndicator", Vector3.new(0.2, 0.14, 0.5), CFrame.new(-28.49, 3.6, 19.8), Color3.fromRGB(115, 197, 183), Enum.Material.Neon)
		indicator.CanCollide, indicator.CastShadow = false, false

		-- ギルドの大広間：赤い絨毯、長い食卓、上座の大旗、暖炉とシャンデリア
		local w, d, h = 60, 84, 16
		hallShell(root, w, d, h, Color3.fromRGB(128, 120, 106), Enum.Material.Slate, Color3.fromRGB(168, 156, 134))
		MedievalArt.part(root, "CarpetTrim", Vector3.new(9, 0.06, d - 13), CFrame.new(0, 0.03, 4), Color3.fromRGB(201, 158, 72), Enum.Material.Fabric)
		MedievalArt.part(root, "Carpet", Vector3.new(8, 0.08, d - 14), CFrame.new(0, 0.05, 4), Color3.fromRGB(132, 36, 34), Enum.Material.Fabric)
		for _, x in { -15, 15 } do
			longTable(root, CFrame.new(x, 0, 6), 40)
		end
		part(root, "Dais", Vector3.new(26, 1.6, 12), CFrame.new(0, 0.8, -d / 2 + 7), Color3.fromRGB(150, 140, 120), Enum.Material.Marble)
		if not require(script.Parent.Parent.Common.WorldStyle).prop(root, "Throne", CFrame.new(0, 1.6, -d / 2 + 4.5), 1.1) then
			MedievalArt.part(root, "HighSeat", Vector3.new(3.4, 7, 1), CFrame.new(0, 5, -d / 2 + 4), Color3.fromRGB(96, 60, 36), Enum.Material.WoodPlanks)
			MedievalArt.part(
				root,
				"HighSeatCushion",
				Vector3.new(3.2, 0.6, 3),
				CFrame.new(0, 3.2, -d / 2 + 5.5),
				Color3.fromRGB(132, 36, 34),
				Enum.Material.Fabric
			)
		end
		-- ギルドの大旗（RO風。ロビー・城と同じもの）
		local banner = MedievalArt.banner(root, CFrame.new(0, 1.6, -d / 2 + 2.2), 1.35)
		local g = if type(room.guildId) == "string" then GuildStore.get(room.guildId) else nil
		if g then
			local def = Progression.MarkSymbols[g.mark and g.mark.symbol or 1]
			local color = (Progression.FlagColors[g.colorIndex] or Progression.FlagColors[1]).rgb
			MedievalArt.setBanner(banner, {
				name = g.name,
				color = Color3.fromRGB(color[1], color[2], color[3]),
				symbolIcon = if def then def.icon else nil,
				imageId = g.mark and g.mark.image,
			})
		end
		for _, x in { -11, 11 } do
			MedievalArt.lantern(root, CFrame.new(x, 6, -d / 2 + 1))
		end
		fireplace(root, CFrame.new(-w / 2 + 1.5, 0, -12) * CFrame.Angles(0, math.pi / 2, 0))
		fireplace(root, CFrame.new(w / 2 - 1.5, 0, -12) * CFrame.Angles(0, -math.pi / 2, 0))
		MedievalArt.crates(root, CFrame.new(24, 0, 35))
		MedievalArt.crates(root, CFrame.new(-24, 0, 35) * CFrame.Angles(0, math.pi, 0))
	else
		-- プライベートルーム：小さな酒場（木の床、カウンター、丸い卓、暖炉）
		local w, d, h = 50, 50, 13
		hallShell(root, w, d, h, Color3.fromRGB(130, 92, 58), Enum.Material.WoodPlanks, Color3.fromRGB(200, 186, 156))
		part(root, "BarCounter", Vector3.new(24, 3.6, 3), CFrame.new(-4, 1.8, -d / 2 + 7), Color3.fromRGB(110, 72, 44), Enum.Material.WoodPlanks)
		MedievalArt.part(root, "BarTop", Vector3.new(24.6, 0.4, 3.6), CFrame.new(-4, 3.8, -d / 2 + 7), Color3.fromRGB(86, 56, 34), Enum.Material.Wood)
		for i = 0, 5 do
			MedievalArt.part(
				root,
				"Tankard",
				Vector3.new(0.6, 0.8, 0.6),
				CFrame.new(-14 + i * 4, 4.4, -d / 2 + 7),
				Color3.fromRGB(150, 140, 120),
				Enum.Material.Metal
			)
		end
		for i = 0, 3 do
			local keg = MedievalArt.part(
				root,
				"Keg",
				Vector3.new(3, 2.4, 2.4),
				CFrame.new(-14 + i * 6, 1.3, -d / 2 + 2) * CFrame.Angles(0, math.pi / 2, 0),
				Color3.fromRGB(112, 76, 46),
				Enum.Material.WoodPlanks
			)
			keg.Shape = Enum.PartType.Cylinder
		end
		for _, pos in { Vector3.new(-12, 0, 4), Vector3.new(10, 0, 0), Vector3.new(-6, 0, 16), Vector3.new(12, 0, 15) } do
			local top = MedievalArt.part(
				root,
				"RoundTable",
				Vector3.new(0.4, 6, 6),
				CFrame.new(pos + Vector3.new(0, 3, 0)) * CFrame.Angles(0, 0, math.pi / 2),
				Color3.fromRGB(116, 78, 48),
				Enum.Material.WoodPlanks
			)
			top.Shape = Enum.PartType.Cylinder
			top.CanCollide = true
			MedievalArt.part(
				root,
				"TableLeg",
				Vector3.new(0.8, 2.8, 0.8),
				CFrame.new(pos + Vector3.new(0, 1.4, 0)),
				Color3.fromRGB(80, 52, 32),
				Enum.Material.Wood
			)
			for k = 0, 3 do
				local a = k * math.pi / 2 + 0.4
				local stool = MedievalArt.part(
					root,
					"Stool",
					Vector3.new(1.6, 1.6, 1.6),
					CFrame.new(pos + Vector3.new(math.cos(a) * 4.5, 0.9, math.sin(a) * 4.5)) * CFrame.Angles(0, 0, math.pi / 2),
					Color3.fromRGB(100, 66, 40),
					Enum.Material.Wood
				)
				stool.Shape = Enum.PartType.Cylinder
			end
			local flame = MedievalArt.part(
				root,
				"CandleFlame",
				Vector3.new(0.3, 0.5, 0.3),
				CFrame.new(pos + Vector3.new(0, 3.6, 0)),
				Color3.fromRGB(255, 190, 90),
				Enum.Material.Neon
			)
			flame.CastShadow = false
		end
		fireplace(root, CFrame.new(w / 2 - 1.5, 0, -6) * CFrame.Angles(0, -math.pi / 2, 0))
		MedievalArt.part(root, "NoticeBoard", Vector3.new(0.4, 4, 6), CFrame.new(-w / 2 + 0.3, 5, 10), Color3.fromRGB(120, 86, 52), Enum.Material.WoodPlanks)
		for i = 0, 2 do
			MedievalArt.part(
				root,
				"Notice",
				Vector3.new(0.45, 1.4, 1.2),
				CFrame.new(-w / 2 + 0.35, 5 + (i % 2) * 0.6, 8.2 + i * 1.8),
				Color3.fromRGB(233, 218, 182),
				Enum.Material.Fabric
			)
		end
	end
	local style = require(script.Parent.Parent.Common.WorldStyle)
	for _, side in { -1, 1 } do
		style.prop(root, "RoundChest", CFrame.new(side * 20, 0, 19), 1.1)
		style.prop(root, "Vase", CFrame.new(side * 20, 0, -20), 1.4)
	end
	style.prop(root, "Cabinet", CFrame.new(-22, 0, -29), 1)
	style.apply(root)
	return root
end

function LobbyWorld.setRoomRecord(record: { [string]: any })
	local root = workspace:FindFirstChild("Lobby")
	local board = root and root:FindFirstChild("GuildRecordBoard")
	if not board then
		return
	end
	for _, row in board:GetDescendants() do
		local key = row:GetAttribute("RecordKey") :: string
		if not key then
			continue
		end
		local n = if row.Name == "Record1" then record.wins elseif row.Name == "Record2" then record.captures else record.rank
		if row.Name == "Record3" and record.rank then
			key = "room.recordRank"
		end
		for _, label in row:GetDescendants() do
			if label:IsA("TextLabel") then
				WorldText.set(label, key, { n = n })
			end
		end
	end
end

-- ランキング上位のギルドを大旗に掲げる（1位から順に。対象がいない位置には旗を立てない）
function LobbyWorld.setRankBanners(list: { any }, weekly: boolean?) -- GuildStore.RankEntry の並び（name・color・symbol を使う）
	local folder: Folder? = if weekly then weeklyBannerFolder else rankBannerFolder
	local banners: { [number]: MedievalArt.Banner? } = if weekly then weeklyBanners else rankBanners
	local spots: { Vector3 } = if weekly then WEEKLY_BANNER_SPOTS else RANK_BANNER_SPOTS
	if not folder or not folder.Parent then
		return
	end
	for i, pos in spots do
		local banner = banners[i]
		local g = list[i]
		if g then
			if not banner then
				banner = MedievalArt.banner(folder, CFrame.lookAt(pos, pos + Vector3.new(0, 0, 1)), 1.1)
				banners[i] = banner
			end
			assert(banner, "ranking banner")
			local prompt = banner.model:FindFirstChild("RankInspect", true) :: ProximityPrompt?
			if not prompt then
				local anchor = banner.model:FindFirstChildWhichIsA("BasePart", true)
				assert(anchor, "ranking banner has a prompt anchor")
				local created = Instance.new("ProximityPrompt")
				created.Name, created.MaxActivationDistance, created.RequiresLineOfSight = "RankInspect", 12, false
				created.KeyboardKeyCode, created.GamepadKeyCode = Enum.KeyCode.E, Enum.KeyCode.ButtonX
				created.Parent = anchor
				prompt = created
			end
			assert(prompt, "ranking inspection prompt exists")
			prompt:SetAttribute("RankingGuildName", g.name)
			prompt:SetAttribute("RankingPoints", g.points or 0)
			prompt:SetAttribute("RankingWeekly", weekly == true)
			prompt:SetAttribute("RankingPosition", i)
			WorldText.prompt(prompt, "rank.inspect", if weekly then "rank.weekly" else "rank.total", { rank = i })
			local def = Progression.MarkSymbols[g.symbol or 1]
			MedievalArt.setBanner(banner, {
				name = `{i}. {g.name}`,
				color = Color3.fromRGB(g.color[1], g.color[2], g.color[3]),
				symbolIcon = if def then def.icon else nil,
				imageId = g.image,
			})
		elseif banner then
			banner.model:Destroy()
			banners[i] = nil
		end
	end
end

function LobbyWorld.entrances(): { Entrance }
	return entrances
end

-- 入口にフラッグを割り当てる（nil なら空き）
function LobbyWorld.setEntrance(index: number, flag: { guildId: string, name: string, color: { number }, players: number, temporary: boolean? }?)
	local e = entrances[index]
	if not e then
		return
	end
	e.guildId = if flag then flag.guildId else nil
	e.cloth.Color = Color3.fromRGB(143, 105, 64)
	for _, l in e.labels do
		WorldText.set(l, "world.deployGate")
	end
	e.prompt.Enabled = true
	WorldText.prompt(e.prompt, "world.open", "world.deployGate")
	return
end

return LobbyWorld
