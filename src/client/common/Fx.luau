--!strict
-- 戦闘の演出（クライアント側だけで描く）。判定には関係しない。
-- 若い層向けの手応え（設計書 4.4）：ダメージ数字、撃破の演出、ヒット音。

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Locale = require(Shared.Locale)
local Config = require(Shared.Config)
local ClientSettings = require(script.Parent.ClientSettings)
local StatusVisuals = require(script.Parent.StatusVisuals)
local SkillLooks = require(script.Parent.SkillLooks)
local Sfx = require(script.Parent.Sfx)

local Fx = {}
local started = false
local hitPoses: { [Instance]: CFrame } = setmetatable({}, { __mode = "k" }) :: any
local recoils: { [AnimationConstraint]: { model: Model, at: number, base: CFrame?, output: CFrame?, pitch: number, roll: number } } = {}
local hitTweens: { [Instance]: Tween } = setmetatable({}, { __mode = "k" }) :: any

local player = Players.LocalPlayer
local folder: Folder
local guildColors: { [string]: Color3 } = {}

local casts: { [Model]: { Instance } } = {}
local meteors: { [Model]: { origin: Vector3, target: Vector3, started: number, duration: number } } = {}
local projectiles: { [number]: { part: BasePart, origin: Vector3, dir: Vector3, speed: number, range: number, started: number } } = {}

function Fx.setGuildColors(map: { [string]: Color3 })
	guildColors = map
end

local function colorOf(guild: string?): Color3
	if guild and guildColors[guild] then
		return guildColors[guild]
	end
	return Color3.fromRGB(255, 240, 200)
end

local function myGuild(): string?
	return player:GetAttribute("GuildId") :: string?
end

local function play(id: string, volume: number?, pitch: number?)
	local s = Instance.new("Sound")
	s.SoundId = id
	-- 設定の効果音の大きさ（既定 0.5 で元の音量。設計書 11.8 U-1）
	s.Volume = (volume or 0.5) * ClientSettings.get().volume * 2
	if pitch then
		s.PlaybackSpeed = pitch
	end
	SoundService:PlayLocalSound(s)
	Debris:AddItem(s, 3)
end

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = folder
	return p
end

local function fade(p: BasePart, seconds: number, grow: Vector3?)
	-- Studio で演出を見直すときだけゆっくり（workspace の属性 FxReviewSlow。本番では 1）
	local review = workspace:GetAttribute("FxReviewSlow")
	if type(review) == "number" and review > 0 and RunService:IsStudio() then
		seconds *= review
	end
	local goal: { [string]: any } = { Transparency = 1 }
	if grow then
		goal.Size = grow
	end
	TweenService:Create(p, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
	Debris:AddItem(p, seconds + 0.05)
end

local function ring(pos: Vector3, radius: number, color: Color3, transparency: number): Part
	return part({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, radius * 2, radius * 2),
		CFrame = CFrame.new(pos.X, pos.Y - 2.6, pos.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Transparency = transparency,
	})
end

local function floatingText(pos: Vector3, text: string, color: Color3, size: number, isCrit: boolean?)
	local offset = Vector3.new(math.random(-10, 10) / 10, 3, 0)
	local anchor = part({ Size = Vector3.new(0.1, 0.1, 0.1), Transparency = 1, CFrame = CFrame.new(pos + offset) })
	local bb = Instance.new("BillboardGui")
	bb.Size = if isCrit then UDim2.new(0, 160, 0, 48) else UDim2.new(0, 120, 0, 40)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
	label.TextStrokeTransparency = if isCrit then 0.1 else 0.2
	if isCrit then
		label.TextStrokeColor3 = Color3.fromRGB(60, 20, 0)
	end
	label.Font = Enum.Font.GothamBlack
	label.TextSize = size
	label.Parent = bb

	local riseDistance = if isCrit then 5.5 else 4.0
	local duration = if isCrit then 1.05 else 0.9
	TweenService:Create(
		anchor,
		TweenInfo.new(duration, if isCrit then Enum.EasingStyle.Back else Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = anchor.CFrame + Vector3.new(0, riseDistance, 0) }
	):Play()
	TweenService:Create(label, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 })
		:Play()
	Debris:AddItem(anchor, duration + 0.1)
end

local function headOf(model: Model?): BasePart?
	if not model then
		return nil
	end
	return (model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")) :: BasePart?
end

local function tag(model: Model?, text: string, color: Color3, duration: number)
	local head = headOf(model)
	if not head then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 70, 0, 24)
	bb.StudsOffset = Vector3.new(0, 1.6, 0)
	bb.AlwaysOnTop = true
	bb.Parent = head
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = color
	label.BackgroundTransparency = 0.2
	label.Text = text
	label.TextColor3 = Color3.new(0, 0, 0)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.Parent = bb
	local c = Instance.new("UICorner")
	c.Parent = label
	Debris:AddItem(bb, duration)
end

local function particles(
	parent: Instance,
	name: string,
	texture: string,
	color: Color3,
	rate: number,
	speed: NumberRange,
	lifetime: NumberRange,
	size: number
): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name, e.Texture = name, texture
	e.Color = ColorSequence.new(color)
	e.Rate, e.Speed, e.Lifetime = rate, speed, lifetime
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, size * 0.2) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(0.6, 0.45), NumberSequenceKeypoint.new(1, 1) })
	e.SpreadAngle = Vector2.new(30, 30)
	e.LightEmission = 0.7
	e.Parent = parent
	return e
end

local handlers: { [string]: (any) -> () } = {}

handlers.proj = function(d)
	if d.weapon == "stealth_bind" or d.weapon == "stealth_pin" or d.weapon == "stealth_silence" then
		return
	end
	if d.weapon == "stealth_step" then
		return
	end
	local fire = d.weapon == "staff_fireball"
	local ice = d.weapon == "staff_ice"
	local holy = d.weapon == "staff_missile"
	local drain = d.weapon == "staff_drain"
	local arrow = d.weapon == "staff_missile" or (type(d.weapon) == "string" and string.sub(d.weapon, 1, 4) == "bow_")
	local color = if fire
		then Color3.fromRGB(255, 144, 53)
		elseif ice then Color3.fromRGB(139, 217, 241)
		elseif holy then Color3.fromRGB(215, 225, 255)
		elseif drain then Color3.fromRGB(160, 85, 205)
		else colorOf(d.guild)
	local p = part({
		Name = if fire
			then "Fireball"
			elseif ice then "IceShard"
			elseif d.weapon == "staff_missile" then "MagicMissile"
			elseif arrow then "ArrowShaft"
			else "SpellBolt",
		Shape = if ice or arrow then Enum.PartType.Block else Enum.PartType.Ball,
		Size = if ice then Vector3.new(0.4, 0.4, 2.2) elseif arrow then Vector3.new(0.12, 0.12, 2.5) else Vector3.new(1.4, 1.4, 1.4),
		CFrame = CFrame.new(d.origin),
		Color = if arrow and not holy then Color3.fromRGB(156, 115, 67) else color,
	})
	if d.weapon == "dagger_throw" then
		p.Name, p.Shape, p.Size, p.Color, p.Material =
			"ThrowingKnife", Enum.PartType.Block, Vector3.new(0.35, 0.12, 2), Color3.fromRGB(210, 219, 218), Enum.Material.Metal
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType, mesh.Parent = Enum.MeshType.Wedge, p
		local handle = part({ Name = "KnifeHandle", Size = Vector3.new(0.2, 0.2, 0.8), Color = Color3.fromRGB(71, 47, 35), Material = Enum.Material.Wood })
		handle:SetAttribute("KnifeOffset", CFrame.new(0, 0, 1.25))
		handle.CFrame, handle.Parent = p.CFrame * CFrame.new(0, 0, 1.25), p
	end
	if fire then
		p.Size = Vector3.new(0.65, 0.65, 0.65)
		p.Color = Color3.fromRGB(255, 236, 181)
		p.Transparency = 0.25
		local flame =
			particles(p, "FireballFlame", "rbxasset://textures/particles/fire_main.dds", color, 36, NumberRange.new(0.2, 0.6), NumberRange.new(0.12, 0.26), 1.8)
		flame.SpreadAngle = Vector2.new(80, 80)
		flame.Color = ColorSequence.new(Color3.fromRGB(255, 232, 172), Color3.fromRGB(205, 60, 15))
		flame.Rotation, flame.RotSpeed = NumberRange.new(-180, 180), NumberRange.new(-45, 45)
		local embers = particles(
			p,
			"FireballEmbers",
			"rbxasset://textures/particles/sparkles_main.dds",
			Color3.fromRGB(255, 182, 73),
			10,
			NumberRange.new(0.5, 1.5),
			NumberRange.new(0.15, 0.3),
			0.16
		)
		embers.SpreadAngle = Vector2.new(50, 50)
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Brightness, light.Parent = color, 7, 0.7, p
	elseif ice then
		p.Material, p.Transparency = Enum.Material.Glass, 0.15
		particles(p, "IceCrystals", "rbxasset://textures/particles/sparkles_main.dds", color, 6, NumberRange.new(0.2, 0.8), NumberRange.new(0.2, 0.4), 0.3)
	end
	local trail = Instance.new("Trail")
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.5, 0)
	a0.Parent = p
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.5, 0)
	a1.Parent = p
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.2
	if fire then
		trail.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
		trail.LightEmission = 1
	end
	trail.Color = ColorSequence.new(if arrow then colorOf(d.guild) else color)
	trail.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, if arrow then 0.2 else 0.7), NumberSequenceKeypoint.new(1, 0) })
	trail.Parent = p
	projectiles[d.id] = { part = p, origin = d.origin, dir = d.dir, speed = d.speed or 80, range = d.range or 60, started = os.clock() }
	Debris:AddItem(p, 5)
end

handlers.projEnd = function(d)
	local pr = projectiles[d.id]
	local color = if pr then pr.part.Color else Color3.fromRGB(255, 230, 180)
	if pr then
		projectiles[d.id] = nil
		pr.part:Destroy()
	end
	local b = part({ Shape = Enum.PartType.Ball, Size = Vector3.new(1, 1, 1), CFrame = CFrame.new(d.pos), Color = color, Transparency = 0.3 })
	fade(b, 0.25, Vector3.new(4, 4, 4))
end

handlers.melee = function(d)
	local color = colorOf(d.guild)
	local origin: Vector3 = d.origin
	if d.weapon == "staff_wind" then
		local frame = CFrame.lookAt(origin, origin + d.dir)
		for i = -1, 1 do
			local spear = part({
				Name = "WindLance",
				Size = Vector3.new(0.12, 0.24, d.range * 0.8),
				CFrame = frame * CFrame.new(i * 1.2, 0.2, -d.range * 0.5),
				Color = Color3.fromRGB(190, 245, 225),
				Transparency = 0.25,
			})
			TweenService:Create(spear, TweenInfo.new(0.35), { Transparency = 1, Size = Vector3.new(0.04, 0.04, d.range) }):Play()
			Debris:AddItem(spear, 0.4)
		end
		return
	end
	if d.weapon == "gstaff_flame" then
		local anchor = part({ Name = "GreatFlame", Size = Vector3.new(0.2, 0.2, 0.2), CFrame = CFrame.lookAt(origin, origin + d.dir), Transparency = 1 })
		local flame = particles(
			anchor,
			"FlameCone",
			"rbxasset://textures/particles/fire_main.dds",
			Color3.fromRGB(255, 151, 48),
			0,
			NumberRange.new(d.range * 1.8, d.range * 2.3),
			NumberRange.new(0.15, 0.4),
			2.4
		)
		flame.EmissionDirection, flame.SpreadAngle = Enum.NormalId.Front, Vector2.new(d.angle * 0.7, 15)
		flame.Acceleration = Vector3.new(0, 3, 0)
		flame:Emit(30)
		Debris:AddItem(anchor, 0.7)
		return
	end
	local look = SkillLooks.colorOf(d.weapon) or color:Lerp(Color3.fromRGB(255, 248, 218), 0.55)
	if d.angle >= 360 then
		-- 全方位：薄い光の面と、広がる細い光の輪（不透明な板で視界を埋めない）
		local r = ring(origin, d.range, look, 0.82)
		fade(r, 0.35, Vector3.new(0.3, d.range * 2.3, d.range * 2.3))
		SkillLooks.ring(origin - Vector3.new(0, 2.5, 0), d.range * 0.5, look, 0.4, 2.1)
		return
	end
	-- 刃先の曲線を短い弧へ分ける。放射状の板で視界を埋めない。
	local n = math.clamp(math.ceil(d.angle / 12), 3, 16)
	local base = math.atan2(d.dir.X, d.dir.Z)
	local function arcPoint(angle: number): Vector3
		local offset = Vector3.new(math.sin(angle), 0, math.cos(angle)) * d.range * 0.8
		if d.lateralRange then
			local along = d.dir * offset:Dot(d.dir)
			offset = along + (offset - along) * (d.lateralRange / d.range)
		end
		return origin + offset + Vector3.new(0, 0.6, 0)
	end
	for i = 0, n - 1 do
		local a = base + math.rad(-d.angle / 2 + d.angle * i / n)
		local b = base + math.rad(-d.angle / 2 + d.angle * (i + 1) / n)
		local first = arcPoint(a)
		local second = arcPoint(b)
		local mid = (first + second) * 0.5
		-- 刃の軌跡：太い光の弧と、内側の薄い残像（#177：演出をはっきり）
		local p = part({
			Name = "BladeArc",
			Size = Vector3.new(0.5, 0.25, (second - first).Magnitude + 0.1),
			CFrame = CFrame.lookAt(mid, second),
			Color = look,
			Transparency = 0.05 + i / n * 0.3,
		})
		fade(p, 0.28 + i / n * 0.1)
		local innerFirst = origin + (first - origin) * 0.62
		local innerSecond = origin + (second - origin) * 0.62
		local inner = part({
			Name = "BladeArcInner",
			Size = Vector3.new(0.9, 0.12, (innerSecond - innerFirst).Magnitude + 0.1),
			CFrame = CFrame.lookAt((innerFirst + innerSecond) * 0.5, innerSecond),
			Color = look,
			Transparency = 0.5 + i / n * 0.3,
		})
		fade(inner, 0.22)
	end
end

handlers.castInterrupted = function(d)
	if d.model then
		SkillLooks.cancelCast(d.model)
	end
	local parts = casts[d.model]
	if parts then
		for _, part in parts do
			part:Destroy()
		end
		casts[d.model] = nil
	end
end

handlers.castAim = function(d)
	if d.model and typeof(d.pos) == "Vector3" then
		SkillLooks.aimCast(d.model, d.pos)
	end
	local parts = casts[d.model]
	if not parts or typeof(d.pos) ~= "Vector3" then
		return
	end
	for _, item in parts do
		if item:IsA("BasePart") and item.Name == "CastArea" then
			item.CFrame = CFrame.new(d.pos.X, d.pos.Y - 2.6, d.pos.Z) * CFrame.Angles(0, 0, math.rad(90))
		end
	end
end

handlers.cast = function(d)
	handlers.castInterrupted(d)
	if not (d.placeKind == "trap" and d.guild ~= myGuild()) then
		SkillLooks.cast(d)
	end
	local parts: { Instance } = {}
	casts[d.model] = parts
	-- 罠を置く場所は、敵には見せない（設計書 4.4：罠は自分のチームにだけ見える）

	local head = headOf(d.model)
	if head then
		local bb = Instance.new("BillboardGui")
		bb.Name = "CastProgress"
		bb.Size = UDim2.new(0, 60, 0, 8)
		bb.StudsOffset = Vector3.new(0, -4.6, 0) -- カメラが近いので足もとに（頭上は札とHPバー）
		bb.AlwaysOnTop = true
		bb.Parent = head
		table.insert(parts, bb)
		local back = Instance.new("Frame")
		back.Size = UDim2.fromScale(1, 1)
		back.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
		back.Parent = bb
		local fill = Instance.new("Frame")
		fill.Size = UDim2.fromScale(0, 1)
		fill.BackgroundColor3 = Color3.fromRGB(120, 200, 255)
		fill.BorderSizePixel = 0
		fill.Parent = back
		TweenService:Create(fill, TweenInfo.new(d.duration, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(1, 1) }):Play()
		Debris:AddItem(bb, d.duration)
	end
	task.delay(d.duration + 0.1, function()
		if casts[d.model] == parts then
			casts[d.model] = nil
		end
	end)
end

local function meteorGround(pos: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { folder }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(pos + Vector3.new(0, 12, 0), Vector3.new(0, -40, 0), params)
	return if hit then hit.Position else pos
end

local function meteorImpact(d)
	local ground = meteorGround(d.pos)
	local cam = workspace.CurrentCamera
	if cam and (cam.Focus.Position - ground).Magnitude > 180 then
		return
	end
	local anchor = part({ Name = "MeteorImpact", Size = Vector3.new(0.1, 0.1, 0.1), Position = ground + Vector3.new(0, 0.2, 0), Transparency = 1 })
	local dust = particles(
		anchor,
		"ImpactDust",
		"rbxasset://textures/particles/smoke_main.dds",
		Color3.fromRGB(141, 120, 94),
		0,
		NumberRange.new(7, 16),
		NumberRange.new(0.5, 1.1),
		4
	)
	dust.LightEmission = 0
	dust.SpreadAngle = Vector2.new(80, 80)
	dust:Emit(16)
	local embers = particles(
		anchor,
		"ImpactEmbers",
		"rbxasset://textures/particles/sparkles_main.dds",
		Color3.fromRGB(255, 159, 54),
		0,
		NumberRange.new(10, 22),
		NumberRange.new(0.3, 0.7),
		0.6
	)
	embers.Acceleration = Vector3.new(0, -30, 0)
	embers.SpreadAngle = Vector2.new(90, 90)
	embers:Emit(20)
	Debris:AddItem(anchor, 1.3)
	local scorch = ring(ground + Vector3.new(0, 2.68, 0), d.radius * 0.65, Color3.fromRGB(57, 43, 34), 0.3)
	scorch.Name, scorch.Material = "MeteorScorch", Enum.Material.Slate
	scorch.Size = Vector3.new(0.04, d.radius * 1.3, d.radius * 1.3)
	fade(scorch, 3)
	local shock = ring(ground + Vector3.new(0, 2.75, 0), 0.5, Color3.fromRGB(255, 172, 71), 0.25)
	shock.Name = "MeteorShockwave"
	fade(shock, 0.35, Vector3.new(0.15, d.radius * 2.5, d.radius * 2.5))
	for i = 1, 8 do
		local angle = i * math.pi / 4
		local offset = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local shard = part({
			Name = "MeteorFragment",
			Size = Vector3.new(0.65, 0.8, 1.1),
			CFrame = CFrame.new(ground + Vector3.new(0, 0.4, 0)) * CFrame.Angles(angle, angle, angle),
			Color = Color3.fromRGB(70, 59, 48),
			Material = Enum.Material.Rock,
		})
		TweenService:Create(
			shard,
			TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = ground + offset * (d.radius + i % 3) + Vector3.new(0, 0.7 + i % 2, 0), Transparency = 1 }
		):Play()
		Debris:AddItem(shard, 0.6)
	end
	local flash = Instance.new("PointLight")
	flash.Color, flash.Range, flash.Brightness = Color3.fromRGB(255, 148, 49), 18, 3
	flash.Parent = anchor
	TweenService:Create(flash, TweenInfo.new(0.25), { Brightness = 0 }):Play()
	Sfx.at("explosion", ground, { pitch = 0.85 })
end

handlers.burst = function(d)
	SkillLooks.burst(d)
	if d.weapon == "gstaff_meteor" then
		meteorImpact(d)
		return
	end
	if d.weapon == "stealth_poison" then
		local ground = meteorGround(d.pos)
		local anchor = part({
			Name = "PoisonCloud",
			Size = Vector3.new(d.radius * 1.5, 0.2, d.radius * 1.5),
			Position = ground + Vector3.new(0, 0.3, 0),
			Transparency = 1,
		})
		local fog = particles(
			anchor,
			"PoisonMist",
			"rbxasset://textures/particles/smoke_main.dds",
			Color3.fromRGB(119, 159, 65),
			10,
			NumberRange.new(0.6, 1.4),
			NumberRange.new(0.8, 1.5),
			3
		)
		fog.LightEmission, fog.SpreadAngle = 0.1, Vector2.new(80, 80)
		fog.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.75), NumberSequenceKeypoint.new(0.4, 0.8), NumberSequenceKeypoint.new(1, 1) })
		local edge = ring(ground + Vector3.new(0, 2.75, 0), d.radius, Color3.fromRGB(127, 170, 73), 0.8)
		fade(edge, 4)
		task.delay(4, function()
			if fog.Parent then
				fog.Enabled = false
			end
		end)
		Debris:AddItem(anchor, 5.6)
		return
	end
	if d.weapon == "gstaff_chain" then
		local ground = meteorGround(d.pos)
		for i = 1, 6 do
			local angle = i * math.pi / 3
			local stone = part({
				Name = "BindingStone",
				Size = Vector3.new(0.6, 0.3, 0.6),
				Position = ground + Vector3.new(math.cos(angle) * d.radius * 0.6, 0.1, math.sin(angle) * d.radius * 0.6),
				Color = Color3.fromRGB(107, 91, 73),
				Material = Enum.Material.Slate,
			})
			TweenService:Create(stone, TweenInfo.new(0.18), { Size = Vector3.new(0.7, 3, 0.7), Position = stone.Position + Vector3.new(0, 1.4, 0) }):Play()
			task.delay(0.7, function()
				if stone.Parent then
					fade(stone, 0.3)
				end
			end)
		end
	end
	-- 炸裂：薄い光の面と細い光の輪、短い光の柱（不透明な板で視界を埋めない。#177）
	local color = SkillLooks.colorOf(d.weapon) or colorOf(d.guild)
	local r = ring(d.pos, d.radius, color, 0.8)
	fade(r, 0.45, Vector3.new(0.3, d.radius * 2.4, d.radius * 2.4))
	SkillLooks.ring(d.pos - Vector3.new(0, 2.5, 0), d.radius * 0.6, color, 0.45, 1.9)
	local col = part({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(10, d.radius * 0.35, d.radius * 0.35),
		CFrame = CFrame.new(d.pos + Vector3.new(0, 3, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Transparency = 0.6,
	})
	fade(col, 0.35)
end

handlers.meteor = function(d)
	local target = meteorGround(d.pos)
	local cam = workspace.CurrentCamera
	if cam and (cam.Focus.Position - target).Magnitude > 180 then
		return
	end
	local active = 0
	for _ in meteors do
		active += 1
	end
	if active >= 24 then
		return
	end
	local color = Color3.fromRGB(255, 134, 35)
	local warning = ring(target + Vector3.new(0, 2.75, 0), d.radius, color, 0.7)
	warning.Name = "MeteorWarning"
	Debris:AddItem(warning, d.duration)
	local model = Instance.new("Model")
	model.Name, model.Parent = "FallingMeteor", folder
	local rock = part({
		Name = "MoltenCore",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(3.5, 3.5, 3.5),
		Position = Vector3.zero,
		Color = color,
	})
	rock.Parent = model
	model.PrimaryPart = rock
	for i = 1, 7 do
		local angle = i * math.pi * 2 / 7
		local crust = part({
			Name = "MeteorCrust",
			Size = Vector3.new(2.1, 2.4, 2),
			CFrame = CFrame.new(math.cos(angle) * 1.3, (i % 3 - 1) * 0.7, math.sin(angle) * 1.3) * CFrame.Angles(angle, angle * 0.7, angle * 1.2),
			Color = Color3.fromRGB(57 + i * 3, 48 + i * 2, 41),
			Material = Enum.Material.Rock,
		})
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Scale = Vector3.new(1, 0.82 + i % 3 * 0.08, 1.1)
		mesh.Parent = crust
		crust.Parent = model
	end
	local flame =
		particles(rock, "MeteorFlame", "rbxasset://textures/particles/fire_main.dds", color, 32, NumberRange.new(2, 4), NumberRange.new(0.15, 0.3), 2.3)
	flame.Color = ColorSequence.new(Color3.fromRGB(255, 222, 158), Color3.fromRGB(196, 55, 16))
	flame.Acceleration = Vector3.new(0, 26, 0)
	local smoke = particles(
		rock,
		"MeteorSmoke",
		"rbxasset://textures/particles/smoke_main.dds",
		Color3.fromRGB(71, 66, 61),
		5,
		NumberRange.new(2, 4),
		NumberRange.new(0.2, 0.35),
		1.8
	)
	smoke.LightEmission = 0
	smoke.Acceleration = Vector3.new(0, 14, 0)
	local a, b = Instance.new("Attachment"), Instance.new("Attachment")
	a.Position = Vector3.new(-1.4, 0, 0)
	b.Position = Vector3.new(1.4, 0, 0)
	a.Parent, b.Parent = rock, rock
	local trail = Instance.new("Trail")
	trail.Name, trail.Attachment0, trail.Attachment1 = "MeteorFireTail", a, b
	trail.Color, trail.Lifetime, trail.LightEmission = ColorSequence.new(color, Color3.fromRGB(255, 223, 126)), 0.25, 1
	trail.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(1, 1) })
	trail.Parent = rock
	local light = Instance.new("PointLight")
	light.Color, light.Range, light.Brightness, light.Parent = color, 12, 0.8, rock
	local origin = target + Vector3.new(-12, 55, 8)
	model:PivotTo(CFrame.new(origin))
	meteors[model] = { origin = origin, target = target, started = os.clock(), duration = math.max(0.1, d.duration) }
	Debris:AddItem(model, d.duration + 0.05)
end

handlers.dash = function(d)
	local from: Vector3, to: Vector3 = d.from, d.to
	local len = (to - from).Magnitude
	if len < 0.5 then
		return
	end
	local p = part({
		Size = Vector3.new(1.2, 0.3, len),
		CFrame = CFrame.lookAt((from + to) / 2, to),
		Color = Color3.fromRGB(255, 255, 255),
		Transparency = 0.4,
	})
	fade(p, 0.3)
end

-- ヒットストップ（2026-10-20 会社）：当たった瞬間、当てた側と受けた側のアニメーションを一瞬止める
local stopped: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local function hitStop(model: any, seconds: number)
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		return
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	local untilAt = os.clock() + seconds
	local already = stopped[model]
	stopped[model] = math.max(untilAt, already or 0)
	if already and already > os.clock() then
		return -- すでに止まっている：延長だけ
	end
	local ok, tracks = pcall(function()
		return animator:GetPlayingAnimationTracks()
	end)
	if not ok then
		return
	end
	local speeds: { [AnimationTrack]: number } = {}
	for _, track in tracks do
		speeds[track] = track.Speed
		track:AdjustSpeed(0)
	end
	local function resume()
		local wait = (stopped[model] or 0) - os.clock()
		if wait > 0.005 then
			task.delay(wait, resume)
			return
		end
		stopped[model] = nil
		for track, speed in speeds do
			pcall(function()
				if track.IsPlaying then
					track:AdjustSpeed(speed)
				end
			end)
		end
	end
	task.delay(seconds, resume)
end

handlers.hit = function(d)
	local victim = d.victim
	if (tonumber(d.amount) or 0) > 0 and not d.tick then
		-- 当たった瞬間に相手が消えていることもある（そのときは止めない）
		pcall(hitStop, victim, Config.Combat.HitStopSeconds)
		pcall(hitStop, d.attacker, Config.Combat.AttackerHitStopSeconds)
	end
	if typeof(victim) == "Instance" and victim.Parent then
		if d.symbol and victim:IsA("BasePart") then
			local base = hitPoses[victim] or victim.CFrame
			hitPoses[victim] = base
			victim.CFrame = base * CFrame.Angles(0, 0, math.rad(5))
			TweenService:Create(victim, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = base }):Play()
		elseif victim:IsA("Model") and not victim:GetAttribute("Downed") then
			local pitch, roll = math.rad(-7), math.rad(3)
			local root = victim:FindFirstChild("HumanoidRootPart") :: BasePart?
			-- 攻撃した側がすでに消えていることもある（消えた部品には触らない）
			local attackerOk, attacker = pcall(function()
				return if typeof(d.attacker) == "Instance"
						and d.attacker.Parent
						and d.attacker:IsA("Model")
					then d.attacker:FindFirstChild("HumanoidRootPart")
					else nil
			end)
			if not attackerOk then
				attacker = nil
			end
			if root and attacker and attacker:IsA("BasePart") then
				local direction = root.Position - attacker.Position
				if direction.Magnitude > 0.01 then
					local localDirection = root.CFrame:VectorToObjectSpace(direction.Unit)
					-- のけぞり（2026-10-20 会社：攻撃をくらったことがはっきり分かるように大きく）
					local strength = math.rad(math.clamp(10 + (tonumber(d.amount) or 0) * 0.08, 10, 22))
					pitch, roll = localDirection.Z * strength, -localDirection.X * strength * 0.7
				end
			end
			local joint = victim:FindFirstChild("Waist", true) or victim:FindFirstChild("RootJoint", true)
			if joint and joint:IsA("Motor6D") then
				local base = hitPoses[joint] or joint.C0
				hitPoses[joint] = base
				if hitTweens[joint] then
					hitTweens[joint]:Cancel()
				end
				joint.C0 = base * CFrame.Angles(pitch, 0, roll)
				local tween = TweenService:Create(joint, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { C0 = base })
				hitTweens[joint] = tween
				tween:Play()
			elseif joint and joint:IsA("AnimationConstraint") then
				local previous = recoils[joint]
				recoils[joint] = {
					model = victim,
					at = os.clock(),
					base = if previous then previous.base else nil,
					output = if previous then previous.output else nil,
					pitch = pitch,
					roll = roll,
				}
			end
			local outline = victim:FindFirstChild("SideOutline")
			if outline and outline:IsA("Highlight") then
				outline.FillColor = Color3.fromRGB(255, 235, 210)
				outline.FillTransparency = 0.55
				TweenService:Create(outline, TweenInfo.new(0.2), { FillTransparency = 1 }):Play()
			end
		end
	end
	local myChar = player.Character
	local byMe = d.attacker ~= nil and d.attacker == myChar
	local toMe = d.victim ~= nil and d.victim == myChar
	local amount = tonumber(d.amount) or 0
	if amount > 0 then
		local impact = part({
			Name = "HitImpact",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.6, 0.6, 0.6),
			CFrame = CFrame.new(d.pos),
			Color = Color3.fromRGB(255, 220, 165),
			Transparency = 0.15,
		})
		fade(impact, 0.12, Vector3.new(2.2, 2.2, 2.2))
	end
	-- 条件で威力が上がった一撃（2026-10-20 会社）：金色で大きく、クリティカルの音
	local boosted = d.boosted == true
	local isCrit = boosted or (byMe and amount >= 100)
	local color = if boosted
		then Color3.fromRGB(255, 196, 40)
		elseif toMe then Color3.fromRGB(255, 90, 90)
		elseif isCrit then Color3.fromRGB(255, 230, 60)
		elseif byMe then Color3.fromRGB(255, 220, 80)
		else Color3.fromRGB(240, 240, 240)
	local size = if boosted then 44 elseif isCrit then 36 elseif byMe then 30 elseif toMe then 26 else 20
	if boosted and typeof(d.pos) == "Vector3" then
		Sfx.at("shards", d.pos, { volume = 1.1 })
		Sfx.at("punch", d.pos, { pitch = 0.7, volume = 1.2 })
	end
	if d.structure then
		color = Color3.fromRGB(200, 170, 120)
	end
	local displayed = if amount > 0 then math.max(1, math.floor(amount + 0.5)) else 0
	local text = if isCrit then `💥 {displayed}` else tostring(displayed)
	floatingText(d.pos, text, color, size, isCrit)
	-- 技ごとの当たりの演出と音（#177・#178）
	SkillLooks.hit(d)
end

-- 技を出した瞬間（#177・#178：技ごとの出だしの演出と音）
handlers.skill = function(d)
	if d.weapon == "stealth_hide" and d.guild ~= myGuild() then
		return -- 潜伏した瞬間の演出を敵に見せない
	end
	local trapLike = type(d.weapon) == "string" and d.weapon ~= "trap_decoy" and (string.sub(d.weapon, 1, 5) == "trap_" or d.weapon == "tool_trap")
	if trapLike and d.guild ~= myGuild() then
		return -- 罠を仕掛けたことを敵に見せない
	end
	SkillLooks.skill(d)
end

handlers.heal = function(d)
	if d.amount >= 2 then
		floatingText(d.pos, "+" .. d.amount, Color3.fromRGB(110, 240, 130), 18)
	end
end

-- 状態異常：見た目（泡・炎・星・鎖・氷・封印）と頭の上のアイコンは StatusVisuals が属性から出す。ここではかかった瞬間の音（#175）
handlers.status = function(d)
	StatusVisuals.onApplied(d.model, tostring(d.kind))
end

handlers.buff = function(d)
	local root = d.model and d.model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local scripture = d.weapon == "scripture_bless" or d.weapon == "scripture_guard"
	local prayer = d.weapon == "staff_heal"
	local color = if prayer
		then Color3.fromRGB(157, 235, 164)
		elseif scripture then Color3.fromRGB(244, 202, 113)
		elseif d.weapon == "banner_charge" then Color3.fromRGB(120, 255, 160)
		else Color3.fromRGB(120, 180, 255)
	local r = ring(root.Position, 3, color, 0.5)
	fade(r, 0.6, Vector3.new(0.3, 8, 8))
	if scripture or prayer then
		local glow = part({
			Name = if prayer then "PrayerLight" else "ScriptureSeal",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.4, 0.4, 0.4),
			Position = root.Position + Vector3.new(0, 2.8, 0),
			Color = color,
			Transparency = 1,
		})
		local motes = particles(
			glow,
			"ScriptureMotes",
			"rbxasset://textures/particles/sparkles_main.dds",
			color,
			0,
			NumberRange.new(0.8, 2),
			NumberRange.new(0.5, 1),
			0.4
		)
		motes.SpreadAngle = Vector2.new(90, 90)
		motes:Emit(12)
		Debris:AddItem(glow, 1.1)
	end
	tag(
		d.model,
		if scripture or prayer then Locale.itemName(d.weapon) else Locale.t(if d.weapon == "banner_charge" then "buff.speed" else "buff.guard"),
		color,
		d.duration
	)
end

handlers.place = function(d)
	if d.kind == "trap" and d.guild ~= myGuild() then
		return -- 敵の罠を置いたときの光も出さない
	end
	SkillLooks.place(d)
	local p = part({
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(2, 2, 2),
		CFrame = CFrame.new(d.pos + Vector3.new(0, 1, 0)),
		Color = colorOf(d.guild),
		Transparency = 0.3,
	})
	fade(p, 0.4, Vector3.new(7, 7, 7))
end

handlers["break"] = function(d)
	local p =
		part({ Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), CFrame = CFrame.new(d.pos), Color = Color3.fromRGB(180, 140, 90), Transparency = 0.2 })
	fade(p, 0.5, Vector3.new(9, 9, 9))
end

handlers.knock = function(d)
	local c = player.Character
	local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.AssemblyLinearVelocity = d.velocity
	end
end

-- 罠は自分のチームにだけ見える：サーバーでは透明で置かれるので、自分のチームの罠だけ画面で見えるようにする
local function showTrap(part: Instance)
	if not part:IsA("BasePart") or part:GetAttribute("Kind") ~= "trap" then
		return
	end
	local guild = myGuild()
	part.Transparency = if guild ~= nil and part:GetAttribute("GuildId") == guild then 0.15 else 1
end

local function watchTraps()
	local CollectionService = game:GetService("CollectionService")
	for _, p in CollectionService:GetTagged("Placeable") do
		showTrap(p)
	end
	CollectionService:GetInstanceAddedSignal("Placeable"):Connect(showTrap)
	-- 自分のチームが決まった・替わったときに見え方を直す
	player:GetAttributeChangedSignal("GuildId"):Connect(function()
		for _, p in CollectionService:GetTagged("Placeable") do
			showTrap(p)
		end
	end)
end

-- 演出の部品。2つ目の引数（残す秒数）があれば、その秒数で片付ける（無いと部品が残り続ける）
local function effectPart(props: { [string]: any }, life: number?): Part
	local p = part(props)
	if life then
		Debris:AddItem(p, life + 0.05)
	end
	return p
end
require(script.Parent.CompanyEffects).install(handlers, effectPart)
require(script.Parent.BasicEffects).install(handlers, effectPart)

function Fx.start()
	if started then
		return
	end
	started = true
	require(script.Parent.SoldierMotion).start()
	require(script.Parent.CompanyEffects).startVision()
	StatusVisuals.start()
	-- 新R15の関節はC0を変更できない。Animator評価後にTransformへ短い反動を重ねる。
	RunService.PreSimulation:Connect(function()
		for joint, recoil in recoils do
			local elapsed = os.clock() - recoil.at
			local current = joint.Transform
			local ownsTransform = recoil.output ~= nil and current:FuzzyEq(recoil.output, 0.00001)
			local base = if ownsTransform and recoil.base then recoil.base else current
			if elapsed >= 0.18 or not joint.Parent or recoil.model:GetAttribute("Downed") then
				if joint.Parent and ownsTransform then
					joint.Transform = base
				end
				recoils[joint] = nil
			else
				local strength = (1 - elapsed / 0.18) ^ 2
				local output = base * CFrame.Angles(recoil.pitch * strength, 0, recoil.roll * strength)
				joint.Transform = output
				-- エンジンのプロパティに保持された精度で比較する（計算値と丸めが異なる場合がある）。
				recoil.base, recoil.output = base, joint.Transform
			end
		end
	end)
	watchTraps()
	folder = Instance.new("Folder")
	folder.Name = "LocalFx"
	folder.Parent = workspace
	Net.event("Fx").OnClientEvent:Connect(function(d: any)
		local h = handlers[d.t]
		if h then
			local ok, err = pcall(function()
				h(d)
			end)
			if not ok then
				warn("[Fx]", d.t, err)
			end
		end
		-- 続きの出来事の音（#178）
		local okSound, errSound = pcall(function()
			SkillLooks.event(d)
		end)
		if not okSound then
			warn("[Fx]", d.t, errSound)
		end
	end)
	RunService.RenderStepped:Connect(function()
		local t = os.clock()
		for model, meteor in meteors do
			local alpha = math.clamp((t - meteor.started) / meteor.duration, 0, 1)
			if alpha >= 1 or not model.Parent then
				model:Destroy()
				meteors[model] = nil
			else
				model:PivotTo(CFrame.new(meteor.origin:Lerp(meteor.target, alpha ^ 1.6)) * CFrame.Angles(alpha * 3, alpha * 2, alpha))
			end
		end
		for id, pr in projectiles do
			local traveled = (t - pr.started) * pr.speed
			if traveled >= pr.range or not pr.part.Parent then
				pr.part:Destroy()
				projectiles[id] = nil
			else
				local position = pr.origin + pr.dir * traveled
				pr.part.CFrame = CFrame.lookAt(position, position + pr.dir)
				for _, child in pr.part:GetChildren() do
					if child:IsA("BasePart") then
						local offset = child:GetAttribute("KnifeOffset")
						if typeof(offset) == "CFrame" then
							child.CFrame = pr.part.CFrame * offset
						end
					end
				end
			end
		end
	end)
end

Fx.play = play
Fx.floatingText = floatingText

return Fx
