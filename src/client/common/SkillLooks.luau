--!strict
-- 技ごとの演出と音（設計書 #177・#178。2026-10-17 ユーザー報告：演出がついていない技がある・音が弱い）。判定には関係しない。
--  ・技を出した瞬間（Fx の skill）：技の雰囲気に合う出だしの演出と音
--  ・詠唱中（cast）：魔法は着弾/設置予測地点に薄青の魔法陣、弓は弦を引く音、重い物理は砂ぼこり
--  ・当たった瞬間（hit）：種類・属性ごとの当たりの演出と音。大きいダメージは重い「ヒットストップ」の音を重ねる
--  ・範囲の炸裂（burst）：罠の爆発・毒の爆発などに、技の色の演出を足す
-- 自分の技・自分への攻撃は画面の音（大きめ）、ほかの人のものは場所の付いた音（遠いと小さい）。
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")

local Sfx = require(script.Parent.Sfx)
local CastRangeOverlay = require(script.Parent.CastRangeOverlay)

local SkillLooks = {}
local Weapons = require(game:GetService("ReplicatedStorage").Shared.Data.Weapons)
local castTargets: { [Model]: Vector3 } = {}
local castStops: { [Model]: () -> () } = {}
function SkillLooks.cancelCast(model: Model)
	if castStops[model] then
		castStops[model]()
	end
	castTargets[model] = nil
end
function SkillLooks.aimCast(model: Model, pos: Vector3)
	castTargets[model] = pos
end

type Profile = { fire: { string }?, hit: { string }?, flourish: string?, color: Color3?, pitch: number? }

local ELEMENT_COLOR: { [string]: Color3 } = {
	fire = Color3.fromRGB(255, 120, 40),
	water = Color3.fromRGB(90, 170, 255),
	wind = Color3.fromRGB(200, 255, 230),
	earth = Color3.fromRGB(176, 128, 74),
	light = Color3.fromRGB(255, 232, 150),
	dark = Color3.fromRGB(150, 80, 210),
	none = Color3.fromRGB(225, 225, 255),
}

local WHITE = Color3.fromRGB(255, 250, 235)
local POISON = Color3.fromRGB(90, 190, 60)
local SHADOW = Color3.fromRGB(70, 40, 110)
local HOLY = Color3.fromRGB(255, 225, 130)

-- 51技の演出と音（武器ID → 出だしの音・当たった音・出だしの演出・色）
SkillLooks.Profiles = {
	-- ウォーリアー（片手剣）
	sword_slash = { fire = { "swing" }, hit = { "slash" }, flourish = "dust", color = WHITE },
	sword_flash = { fire = { "whooshSlam", "swingHeavy" }, hit = { "slash", "thud" }, flourish = "flashLine", color = WHITE },
	sword_rush = { fire = { "whooshSlam", "swing" }, hit = { "slash" }, flourish = "afterimage", color = WHITE },
	sword_bash = { fire = { "swingHeavy" }, hit = { "clang", "punch" }, flourish = "dust", color = Color3.fromRGB(255, 220, 90) },
	sword_tornado = { fire = { "wind", "swing" }, hit = { "slash" }, flourish = "tornado", color = ELEMENT_COLOR.wind },
	-- ウォーリアー（両手剣）
	greatsword_howl = { fire = { "roar", "thud" }, flourish = "shockCone", color = Color3.fromRGB(255, 200, 170) },
	sword_cross = { fire = { "windLight", "swingHeavy" }, hit = { "slash" }, flourish = "windWave", color = ELEMENT_COLOR.wind },
	sword_spin = { fire = { "wind", "swingHeavy" }, hit = { "slash" }, flourish = "whirlBlades", color = ELEMENT_COLOR.wind },
	greatsword_slam = { fire = { "swingHeavy", "earthCrack", "thud" }, hit = { "rockThud" }, flourish = "slam", color = ELEMENT_COLOR.earth },
	sword_thrust = { fire = { "earthCrack", "debris" }, hit = { "rockThud" }, flourish = "fissure", color = ELEMENT_COLOR.earth },
	-- アーチャー（弓）
	bow_quick = { fire = { "arrow" }, hit = { "arrowHit" }, flourish = "bowFlash", color = WHITE },
	bow_pierce = { fire = { "arrow" }, hit = { "arrowHit", "thud" }, flourish = "snipeLine", color = Color3.fromRGB(255, 240, 180) },
	bow_repeat = { fire = { "arrow" }, hit = { "arrowHit" }, flourish = "bowFlash", color = WHITE },
	bow_snare = { fire = { "arrow", "chainShort" }, hit = { "arrowHit", "chains" }, flourish = "bowFlash", color = Color3.fromRGB(200, 170, 120) },
	bow_charge = { fire = { "whooshSlam", "arrow" }, hit = { "arrowHit", "punch" }, flourish = "chargeBurst", color = Color3.fromRGB(170, 220, 255) },
	-- アーチャー（罠）
	tool_trap = { fire = { "clamp" }, hit = { "trapSnap", "chainShort" }, flourish = "trapSet", color = Color3.fromRGB(150, 140, 120) },
	trap_ice = { fire = { "clamp" }, hit = { "iceCrack" }, flourish = "trapSet", color = ELEMENT_COLOR.water },
	trap_blast = { fire = { "clamp" }, hit = { "explosion" }, flourish = "trapSet", color = ELEMENT_COLOR.fire },
	trap_decoy = { fire = { "poof" }, flourish = "smokePuff", color = Color3.fromRGB(230, 220, 200) },
	trap_detonate = { fire = { "zap", "clamp" }, flourish = "detonatePulse", color = Color3.fromRGB(255, 160, 80) },
	-- シーフ（短剣）
	dagger_combo = { fire = { "stab" }, hit = { "stab" }, flourish = "daggerFlurry", color = Color3.fromRGB(255, 90, 90) },
	dagger_stab = { fire = { "whooshSlam", "stab" }, hit = { "stab", "thud" }, flourish = "pierce", color = Color3.fromRGB(255, 90, 90) },
	dagger_throw = { fire = { "knifeThrow" }, hit = { "stab" }, color = WHITE },
	dagger_poison = { fire = { "swing" }, hit = { "stab", "bubbles" }, flourish = "poisonSlash", color = POISON },
	dagger_impact = { fire = { "gurgle", "magicWhoosh" }, hit = { "explosion", "gurgle" }, flourish = "poisonPulse", color = POISON },
	-- シーフ（影）
	stealth_hide = { fire = { "airy" }, flourish = "shadowPuff", color = SHADOW },
	stealth_bind = { fire = { "airy", "chainShort" }, hit = { "chains" }, flourish = "shadowPuff", color = SHADOW },
	stealth_pin = { fire = { "airy" }, hit = { "chainShort", "clang" }, flourish = "shadowPuff", color = SHADOW },
	stealth_silence = { fire = { "poofShort" }, hit = { "spell" }, flourish = "shadowPuff", color = Color3.fromRGB(170, 100, 230) },
	stealth_step = { fire = { "airy", "poof" }, flourish = "shadowPuff", color = SHADOW },
	stealth_world = { fire = { "airy", "magicWhoosh" }, flourish = "shadowPuff", color = SHADOW, pitch = 0.7 },
	-- マジシャン（片手杖）
	staff_fireball = { fire = { "fireWhoosh" }, hit = { "fireBurst" }, flourish = "spark", color = ELEMENT_COLOR.fire },
	staff_wind = { fire = { "windLight" }, hit = { "windLight" }, flourish = "spark", color = ELEMENT_COLOR.wind },
	staff_drain = { fire = { "magicWhoosh" }, hit = { "airy" }, flourish = "spark", color = ELEMENT_COLOR.dark, pitch = 0.7 },
	staff_ice = { fire = { "magicWhoosh" }, hit = { "iceCrack" }, flourish = "spark", color = ELEMENT_COLOR.water, pitch = 1.3 },
	staff_missile = { fire = { "zap" }, hit = { "poofShort" }, flourish = "spark", color = Color3.fromRGB(200, 210, 255), pitch = 1.4 },
	-- マジシャン（両手杖）
	gstaff_meteor = { fire = { "fireWhoosh" }, flourish = "spark", color = ELEMENT_COLOR.fire, pitch = 0.7 },
	gstaff_quake = { fire = { "quake" }, hit = { "rockThud" }, color = ELEMENT_COLOR.earth },
	gstaff_explosion = { fire = { "shards" }, hit = { "explosionBig" }, flourish = "spark", color = Color3.fromRGB(240, 230, 255) },
	gstaff_thunder = { fire = { "thunder" }, hit = { "zap" }, flourish = "spark", color = Color3.fromRGB(210, 230, 255) },
	gstaff_water = { fire = { "water" }, hit = { "splash" }, flourish = "spark", color = ELEMENT_COLOR.water },
	-- ヒーラー（祈り）
	staff_heal = { fire = { "chime" }, flourish = "holyRise", color = Color3.fromRGB(140, 240, 160) },
	staff_sanctuary = { fire = { "holy" }, flourish = "holyRise", color = Color3.fromRGB(140, 240, 160) },
	staff_purify = { fire = { "bells" }, flourish = "holyRise", color = HOLY },
	prayer_link = { fire = { "shimmer" }, flourish = "holyRise", color = Color3.fromRGB(180, 230, 255) },
	prayer_quick = { fire = { "chime" }, flourish = "holyRise", color = Color3.fromRGB(140, 240, 160), pitch = 1.25 },
	-- ヒーラー（聖書）
	scripture_barrier = { fire = { "holy", "clang" }, flourish = "holyRise", color = Color3.fromRGB(120, 180, 255) },
	scripture_bless = { fire = { "bells" }, flourish = "holyRise", color = HOLY },
	scripture_fast = { fire = { "shimmer" }, flourish = "holyRise", color = Color3.fromRGB(150, 200, 255) },
	scripture_guard = { fire = { "clang", "shimmer" }, flourish = "holyRise", color = Color3.fromRGB(120, 180, 255) },
	scripture_light = { fire = { "shimmer", "holy" }, hit = { "chime" }, flourish = "holyRise", color = Color3.fromRGB(255, 250, 220) },
} :: { [string]: Profile }

-- 詠唱中の音と演出の種類
local CAST_KIND: { [string]: string } = {
	bow_quick = "bow",
	bow_pierce = "bow",
	bow_repeat = "bow",
	bow_snare = "bow",
	bow_charge = "bow",
	greatsword_slam = "heavy",
	sword_thrust = "heavy",
	sword_flash = "heavy",
	dagger_combo = "heavy",
	dagger_stab = "heavy",
}

local player = Players.LocalPlayer
local folder: Folder? = nil
local function fxFolder(): Folder
	local f = folder
	if f and f.Parent then
		return f
	end
	local made = workspace:FindFirstChild("LocalFx") :: Folder?
	if not made then
		local created = Instance.new("Folder")
		created.Name = "LocalFx"
		created.Parent = workspace
		made = created
	end
	folder = made
	return made :: Folder
end

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Material = Enum.Material.Neon
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = fxFolder()
	return p
end

-- Studio で演出を見直すときだけ、ゆっくり再生する（workspace の属性 FxReviewSlow。本番では 1）
local function slow(): number
	local v = workspace:GetAttribute("FxReviewSlow")
	return if type(v) == "number" and v > 0 and game:GetService("RunService"):IsStudio() then v else 1
end

local function fade(p: BasePart, seconds: number, goal: { [string]: any }?)
	local g: { [string]: any } = goal or {}
	g.Transparency = 1
	local t = seconds * slow()
	TweenService:Create(p, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), g):Play()
	Debris:AddItem(p, t + 0.05)
end

local function emitter(
	parent: Instance,
	texture: string,
	color: Color3,
	count: number,
	speed: NumberRange,
	life: NumberRange,
	size: number,
	light: number?
): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = texture
	e.Color = ColorSequence.new(color)
	e.Rate = 0
	e.Speed, e.Lifetime = speed, life
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, size * 0.2) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	e.LightEmission = light or 1
	e.SpreadAngle = Vector2.new(180, 180)
	e.Parent = parent
	e:Emit(count)
	return e
end

local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"

local function burstAt(pos: Vector3, color: Color3, texture: string, count: number, size: number, speed: number, light: number?)
	local anchor = part({ Name = "LookBurst", Size = Vector3.one * 0.1, Transparency = 1, Position = pos })
	emitter(anchor, texture, color, count, NumberRange.new(speed * 0.5, speed), NumberRange.new(0.3, 0.7), size, light)
	Debris:AddItem(anchor, 1.2)
end

-- 細い光の輪（板ではなく、短い光の棒を円に並べる）。広がりながら消える
local function ringAt(pos: Vector3, radius: number, color: Color3, seconds: number, grow: number?)
	local n = math.clamp(math.floor(radius * 4), 16, 40)
	local finalRadius = radius * (grow or 1.6)
	local holder = part({ Name = "LookRing", Size = Vector3.one * 0.1, Transparency = 1, Position = pos })
	local segments: { BasePart } = {}
	for i = 0, n - 1 do
		local a = (i + 0.5) * math.pi * 2 / n
		local seg = part({
			Name = "LookRingSegment",
			Size = Vector3.new(0.35, 0.18, radius * math.pi * 2 / n + 0.15),
			CFrame = CFrame.new(pos + Vector3.new(math.cos(a) * radius, 0, math.sin(a) * radius)) * CFrame.Angles(0, -a, 0),
			Color = color,
			Transparency = 0.1,
		})
		table.insert(segments, seg)
	end
	local t = seconds * slow()
	local started = os.clock()
	local conn: RBXScriptConnection? = nil
	conn = game:GetService("RunService").RenderStepped:Connect(function()
		local alpha = math.clamp((os.clock() - started) / t, 0, 1)
		local r = radius + (finalRadius - radius) * (1 - (1 - alpha) ^ 2)
		for i, seg in segments do
			local a = (i - 0.5) * math.pi * 2 / n
			seg.CFrame = CFrame.new(pos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)) * CFrame.Angles(0, -a, 0)
			seg.Size = Vector3.new(0.35 * (1 - alpha * 0.6), 0.18, r * math.pi * 2 / n + 0.15)
			seg.Transparency = 0.1 + alpha * 0.9
		end
		if alpha >= 1 then
			if conn then
				conn:Disconnect()
			end
			for _, seg in segments do
				seg:Destroy()
			end
			holder:Destroy()
		end
	end)
end

local function lineAt(a: Vector3, b: Vector3, color: Color3, width: number, seconds: number)
	local p = part({
		Name = "LookLine",
		Size = Vector3.new(width, width * 0.5, math.max(0.1, (b - a).Magnitude)),
		CFrame = CFrame.lookAt((a + b) / 2, b),
		Color = color,
		Transparency = 0.1,
	})
	fade(p, seconds, { Size = Vector3.new(width * 0.2, width * 0.1, (b - a).Magnitude) })
end

local function ground(pos: Vector3): Vector3
	return pos - Vector3.new(0, 2.7, 0)
end

local function flatDir(dir: any): Vector3
	if typeof(dir) ~= "Vector3" then
		return Vector3.new(0, 0, -1)
	end
	local f = Vector3.new(dir.X, 0, dir.Z)
	return if f.Magnitude > 0.01 then f.Unit else Vector3.new(0, 0, -1)
end

-- 出だしの演出 ---------------------------------------------------------------
local flourishes: { [string]: (origin: Vector3, dir: Vector3, color: Color3, d: any) -> () } = {}

flourishes.dust = function(origin, dir, _color, _d)
	burstAt(ground(origin) + dir * 3, Color3.fromRGB(170, 150, 120), SMOKE, 8, 2.2, 6, 0)
end

flourishes.flashLine = function(origin, dir, color, _d)
	lineAt(origin + dir * 1, origin + dir * 11, color, 0.6, 0.35)
	burstAt(origin + dir * 6, color, SPARK, 14, 0.6, 14)
end

flourishes.afterimage = function(origin, dir, color, _d)
	for i = 0, 3 do
		local ghost = part({
			Name = "AfterImage",
			Size = Vector3.new(2, 4.6, 1),
			CFrame = CFrame.lookAt(origin + dir * (i * 3), origin + dir * (i * 3 + 1)),
			Color = color,
			Transparency = 0.55 + i * 0.1,
			Material = Enum.Material.ForceField,
		})
		fade(ghost, 0.35 + i * 0.05)
	end
	burstAt(ground(origin), Color3.fromRGB(170, 150, 120), SMOKE, 6, 2, 5, 0)
end

flourishes.tornado = function(origin, dir, color, _d)
	-- 風の竜巻が前へ突き抜ける：渦を巻く白い弧の柱と、足元の砂ぼこり
	local stepCount = 7
	for k = 0, stepCount - 1 do
		task.delay(k * 0.045 * slow(), function()
			local at = origin + dir * (k * 3.2)
			for level = 0, 3 do
				for j = 0, 2 do
					local a = k * 1.1 + level * 0.9 + j * math.pi * 2 / 3
					local radius = 1.2 + level * 0.55
					local arc = part({
						Name = "TornadoArc",
						Size = Vector3.new(0.45, 0.3, 2.6 + level * 0.6),
						CFrame = CFrame.new(at + Vector3.new(0, level * 1.6 - 1.6, 0)) * CFrame.Angles(0, a, 0) * CFrame.new(radius, 0, 0),
						Color = if level % 2 == 0 then color else Color3.new(1, 1, 1),
						Transparency = 0.15,
					})
					fade(arc, 0.32, { CFrame = arc.CFrame * CFrame.Angles(0, 1.2, 0) })
				end
			end
			if k % 2 == 0 then
				burstAt(ground(at), Color3.fromRGB(200, 190, 170), SMOKE, 5, 2.4, 6, 0)
			end
		end)
	end
end

flourishes.shockCone = function(origin, dir, color, d)
	for k = 1, 3 do
		task.delay(k * 0.07, function()
			local n = 16
			local angle = d.angle or 160
			local base = math.atan2(dir.X, dir.Z)
			for i = 0, n - 1 do
				local a1 = base + math.rad(-angle / 2 + angle * i / n)
				local a2 = base + math.rad(-angle / 2 + angle * (i + 1) / n)
				local r = (d.range or 22) * k / 3
				local p1 = origin + Vector3.new(math.sin(a1), 0, math.cos(a1)) * r
				local p2 = origin + Vector3.new(math.sin(a2), 0, math.cos(a2)) * r
				lineAt(p1, p2, color, 0.5, 0.3)
			end
		end)
	end
end

flourishes.windWave = function(origin, dir, color, _d)
	local wave = part({
		Name = "WindCrescent",
		Size = Vector3.new(7, 0.3, 1.2),
		CFrame = CFrame.lookAt(origin + dir * 2, origin + dir * 3),
		Color = color,
		Transparency = 0.2,
	})
	TweenService:Create(wave, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = CFrame.lookAt(origin + dir * 18, origin + dir * 19),
		Transparency = 1,
		Size = Vector3.new(10, 0.1, 0.6),
	}):Play()
	Debris:AddItem(wave, 0.45)
	burstAt(ground(origin) + dir * 4, Color3.fromRGB(180, 160, 130), SMOKE, 6, 2, 8, 0)
end

flourishes.spinRing = function(origin, _dir, color, _d)
	for k = 0, 2 do
		task.delay(k * 0.08, function()
			ringAt(origin - Vector3.new(0, 1 - k * 0.6, 0), 3 + k, color, 0.35, 2.4)
		end)
	end
end

-- 大旋風（2026-10-20 会社）：攻撃中、自分の周りに刃を振り回しながら進む。
-- 3本の刃が体の周りを高速で回り、刃の通った跡に風の線を残す
flourishes.whirlBlades = function(origin, _dir, color, d)
	local model = if typeof(d) == "table" then d.model else nil
	local body = if typeof(model) == "Instance" then model:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	local duration = 0.8 * slow()
	local blades: { BasePart } = {}
	for _ = 1, 3 do
		table.insert(
			blades,
			part({
				Name = "WhirlBlade",
				Size = Vector3.new(0.5, 0.3, 5.6),
				Color = Color3.fromRGB(225, 235, 240),
				Material = Enum.Material.Metal,
				Transparency = 0,
			})
		)
		table.insert(blades, part({ Name = "WhirlBladeGlow", Size = Vector3.new(1.1, 0.12, 5.9), Color = color, Transparency = 0.2 }))
	end
	local started = os.clock()
	local lastTrail = 0
	local conn: RBXScriptConnection? = nil
	conn = game:GetService("RunService").RenderStepped:Connect(function()
		local t = os.clock() - started
		local center = if body and body.Parent then body.Position else origin
		if t >= duration then
			if conn then
				conn:Disconnect()
			end
			for _, b in blades do
				b:Destroy()
			end
			ringAt(center - Vector3.new(0, 1.5, 0), 4, color, 0.3, 1.8)
			return
		end
		local spin = t * 22
		for i = 1, 3 do
			local a = spin + (i - 1) * math.pi * 2 / 3
			local at = CFrame.new(center + Vector3.new(0, -0.6 + math.sin(t * 9 + i) * 0.3, 0))
				* CFrame.Angles(0, a, 0)
				* CFrame.new(0, 0, -3.8)
				* CFrame.Angles(0, math.pi / 2, 0)
			blades[i * 2 - 1].CFrame = at
			blades[i * 2].CFrame = at
		end
		if t - lastTrail > 0.06 then
			lastTrail = t
			ringAt(center - Vector3.new(0, 0.8, 0), 3.8, color, 0.25, 1.6)
		end
	end)
	Sfx.at("swingHeavy", origin, { pitch = 1.15, volume = 0.8 })
	task.delay(0.25 * slow(), function()
		Sfx.at("swing", origin, { pitch = 1.2, volume = 0.7 })
	end)
end

flourishes.slam = function(origin, _dir, color, _d)
	local g = ground(origin)
	for i = 1, 10 do
		local a = i * math.pi / 5 + math.random() * 0.3
		lineAt(g + Vector3.new(0, 0.1, 0), g + Vector3.new(math.cos(a) * 9, 0.1, math.sin(a) * 9), Color3.fromRGB(70, 50, 30), 0.35, 0.9)
	end
	ringAt(g + Vector3.new(0, 0.2, 0), 2, color, 0.45, 5)
	burstAt(g, Color3.fromRGB(160, 130, 95), SMOKE, 18, 3, 10, 0)
	for i = 1, 8 do
		local a = i * math.pi / 4
		local rock = part({
			Name = "SlamRock",
			Size = Vector3.new(0.8, 0.8, 0.8),
			Position = g + Vector3.new(0, 0.5, 0),
			Color = Color3.fromRGB(110, 90, 70),
			Material = Enum.Material.Rock,
		})
		fade(rock, 0.6, { Position = g + Vector3.new(math.cos(a) * 6, 2.5, math.sin(a) * 6) })
	end
end

flourishes.fissure = function(origin, dir, color, _d)
	local g = ground(origin)
	for k = 1, 9 do
		task.delay(k * 0.035, function()
			local at = g + dir * (k * 3)
			local spike = part({
				Name = "FissureSpike",
				Size = Vector3.new(1.8, 0.2, 1.8),
				CFrame = CFrame.new(at) * CFrame.Angles(0, k, 0.3),
				Color = Color3.fromRGB(120, 95, 70),
				Material = Enum.Material.Rock,
			})
			TweenService:Create(spike, TweenInfo.new(0.12), { Size = Vector3.new(1.8, 3.6, 1.8) }):Play()
			task.delay(0.5, function()
				if spike.Parent then
					fade(spike, 0.3)
				end
			end)
			burstAt(at, color, SMOKE, 3, 1.6, 4, 0)
		end)
	end
	lineAt(g + Vector3.new(0, 0.1, 0), g + dir * 28 + Vector3.new(0, 0.1, 0), Color3.fromRGB(60, 40, 25), 0.5, 1.2)
end

flourishes.bowFlash = function(origin, dir, color, _d)
	burstAt(origin + dir * 1.5, color, SPARK, 6, 0.5, 8)
end

flourishes.snipeLine = function(origin, dir, color, _d)
	lineAt(origin + dir, origin + dir * 58, color, 0.25, 0.4)
	burstAt(origin + dir * 1.5, color, SPARK, 12, 0.7, 10)
end

-- チャージアロー（2026-10-20 会社：自分中心に見えないように）：前へ飛ぶ太い矢の軌跡と、弓の先の小さな光だけ
flourishes.chargeBurst = function(origin, dir, color, _d)
	lineAt(origin + dir * 1.5, origin + dir * 48, color, 0.45, 0.35)
	lineAt(origin + dir * 1.5, origin + dir * 48, Color3.new(1, 1, 1), 0.15, 0.25)
	burstAt(origin + dir * 1.5, color, SPARK, 8, 0.5, 10)
end

flourishes.trapSet = function(origin, dir, color, d)
	local at = if typeof(d.target) == "Vector3" then d.target else origin + dir * 10.8
	ringAt(ground(at) + Vector3.new(0, 0.15, 0), 2.5, color, 0.6, 1.2)
end

flourishes.smokePuff = function(origin, dir, color, _d)
	burstAt(origin + dir * 2, color, SMOKE, 16, 3, 6, 0)
end

flourishes.detonatePulse = function(origin, _dir, color, _d)
	ringAt(ground(origin) + Vector3.new(0, 0.2, 0), 2, color, 0.5, 6)
end

flourishes.daggerFlurry = function(origin, dir, color, _d)
	for k = 0, 4 do
		task.delay(k * 0.05, function()
			local side = Vector3.new(-dir.Z, 0, dir.X) * ((math.random() - 0.5) * 2)
			local at = origin + dir * 2.5 + side
			lineAt(at - side * 1.2 + Vector3.new(0, 1, 0), at + side * 1.2 - Vector3.new(0, 1, 0), color, 0.25, 0.18)
		end)
	end
end

flourishes.pierce = function(origin, dir, color, _d)
	lineAt(origin, origin + dir * 7, color, 0.45, 0.3)
	burstAt(origin + dir * 6, color, SPARK, 10, 0.6, 10)
end

flourishes.poisonSlash = function(origin, dir, _color, _d)
	burstAt(origin + dir * 3, POISON, SPARK, 14, 0.7, 8)
	burstAt(origin + dir * 3, Color3.fromRGB(60, 120, 40), SMOKE, 6, 2, 4, 0)
end

flourishes.poisonPulse = function(origin, _dir, _color, _d)
	ringAt(ground(origin) + Vector3.new(0, 0.2, 0), 3, POISON, 0.8, 18)
end

flourishes.shadowPuff = function(origin, _dir, color, _d)
	burstAt(origin, color, SMOKE, 14, 2.6, 5, 0)
	burstAt(origin, Color3.fromRGB(150, 90, 220), SPARK, 8, 0.5, 6)
end

flourishes.spark = function(origin, dir, color, _d)
	burstAt(origin + dir * 1.5, color, SPARK, 10, 0.6, 8)
end

flourishes.holyRise = function(origin, _dir, color, _d)
	local anchor = part({ Name = "HolyRise", Size = Vector3.one * 0.1, Transparency = 1, Position = ground(origin) })
	local e = emitter(anchor, SPARK, color, 24, NumberRange.new(4, 8), NumberRange.new(0.6, 1.1), 0.6)
	e.SpreadAngle = Vector2.new(25, 25)
	e.EmissionDirection = Enum.NormalId.Top
	e:Emit(1)
	Debris:AddItem(anchor, 1.4)
	ringAt(ground(origin) + Vector3.new(0, 0.15, 0), 2.5, color, 0.6, 1.8)
end

-- 公開する入口 -----------------------------------------------------------------

-- Fx からも使う：細い光の輪と、技の色
SkillLooks.ring = ringAt
function SkillLooks.colorOf(weapon: any): Color3?
	local profile = SkillLooks.Profiles[tostring(weapon)]
	return profile and profile.color
end

local function isMine(model: any): boolean
	return model ~= nil and model == player.Character
end

local function sound(names: { string }?, pos: Vector3?, mine: boolean, pitch: number?, volume: number?)
	if not names then
		return
	end
	for i, name in names do
		local opts = { pitch = pitch, volume = (volume or 1) * (if i == 1 then 1 else 0.8) }
		if mine or not pos then
			Sfx.play(name, opts)
		else
			Sfx.at(name, pos, opts)
		end
	end
end

-- 技を出した瞬間
function SkillLooks.skill(d: any)
	local profile = SkillLooks.Profiles[tostring(d.weapon)]
	if not profile or typeof(d.origin) ~= "Vector3" then
		return
	end
	local dir = flatDir(d.dir)
	sound(profile.fire, d.origin, isMine(d.model), profile.pitch)
	local f = profile.flourish and flourishes[profile.flourish]
	if f then
		f(d.origin, dir, profile.color or WHITE, d)
	end
end

-- 当たった瞬間（種類・属性ごと。大きいダメージは重い音を重ねる＝ヒットストップの手応え）
function SkillLooks.hit(d: any)
	if typeof(d.pos) ~= "Vector3" then
		return
	end
	local amount = tonumber(d.amount) or 0
	local mine = isMine(d.attacker) or isMine(d.victim)
	if d.tick then
		-- 毒・火傷の継続ダメージ
		local victim = d.victim
		if typeof(victim) == "Instance" and victim:GetAttribute("Poisoned") then
			sound({ "gurgle" }, d.pos, mine, nil, 0.7)
			burstAt(d.pos + Vector3.new(0, 1.5, 0), POISON, SPARK, 6, 0.5, 4)
		elseif typeof(victim) == "Instance" and victim:GetAttribute("Burning") then
			sound({ "sizzle" }, d.pos, mine, nil, 0.7)
		end
		return
	end
	if amount <= 0 then
		return
	end
	local profile = SkillLooks.Profiles[tostring(d.weapon)]
	local element = tostring(d.element or "none")
	local color = (profile and profile.color) or ELEMENT_COLOR[element] or WHITE
	local names = profile and profile.hit
	if not names then
		names = if d.damageType == "physical_melee"
			then { "slash" }
			elseif d.damageType == "physical_ranged" then { "arrowHit" }
			elseif element == "fire" then { "fireBurst" }
			elseif element == "water" then { "splash" }
			elseif element == "wind" then { "windLight" }
			elseif element == "earth" then { "rockThud" }
			elseif element == "light" then { "chime" }
			elseif element == "dark" then { "airy" }
			else { "poofShort" }
	end
	sound(names, d.pos, mine)
	-- 重い一撃：重い音と大きな光（ヒットストップの手応え）
	-- 2026-10-20 会社：攻撃を受けた側には必ず打撃音（くらったことが音で分かる）。強い攻撃ほど重く
	if amount >= 60 then
		sound({ "punch", "thud" }, d.pos, mine, 0.8, 1.1)
	elseif amount >= 30 then
		sound({ "bodyHit", "punch" }, d.pos, mine)
	else
		sound({ "bodyHit" }, d.pos, mine, 1.1, 0.75)
	end
	local texture = if element == "fire" then FIRE else SPARK
	burstAt(d.pos, color, texture, math.clamp(math.floor(amount / 6), 6, 22), if amount >= 60 then 1 else 0.6, 12)
	if d.damageType == "physical_melee" then
		local slash = part({
			Name = "HitSlash",
			Size = Vector3.new(0.3, 0.15, 3.6),
			CFrame = CFrame.new(d.pos) * CFrame.Angles(math.random() * 3, math.random() * 3, math.random() * 3),
			Color = color,
			Transparency = 0.05,
		})
		fade(slash, 0.18, { Size = Vector3.new(0.05, 0.05, 4.6) })
	end
end

-- 詠唱中
function SkillLooks.cast(d: any)
	local model = d.model
	local body = if typeof(model) == "Instance" then model:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	local duration = tonumber(d.duration) or 0
	if not body or duration < 0.2 then
		return
	end
	local id = tostring(d.weapon)
	-- 12/4ユーザー：大魔法などの魔法陣は自分が使っても見える（前はアースクエイクだけ魔法陣を出していなかった）
	local kind = CAST_KIND[id]
	local mine = isMine(model)
	if kind == "bow" then
		sound({ "bowDraw" }, body.Position, mine)
		return
	end
	if kind == "heavy" then
		burstAt(ground(body.Position), Color3.fromRGB(170, 150, 120), SMOKE, 10, 2.4, 3, 0)
		return
	end
	local weapon = Weapons.byId[id]
	if not weapon or weapon.damageType ~= "magic" or typeof(d.pos) ~= "Vector3" then
		return
	end
	SkillLooks.cancelCast(model)
	castTargets[model] = d.pos
	-- 魔法陣は足元ではなく、サーバーが示す着弾/設置予測地点へ。
	-- 11/28ユーザー（#445・#437を上書き）：細かい部品を並べた線（小刻みな切れ目）はやめ、技のゲージと同じ光り方にする。
	-- 平らな板の上に、なめらかな細い芯の線（青白）と、その外へ薄く漏れる青い光（色の光・にじみ）を重ねる。全体は薄め。
	-- 11/29ユーザー（#448）：技のゲージのように、線から外へ少しずつ薄れて広がる光にする。広がりすぎず、目立ちすぎず、濃くしない。
	local CORE = Color3.fromRGB(214, 236, 255)
	local GLOW = Color3.fromRGB(140, 196, 255)
	local areaRadius = tonumber(d.radius) or 0
	local scale = math.clamp(areaRadius / 3.2, 1, 6)
	local outer = 3.2 * scale
	local PIXELS = 40 -- 1スタッドあたりの画素。線の太さは画素で決めるので、魔法陣が大きくても細いまま
	local circle = part({
		Name = "CastCircle",
		Size = Vector3.new(outer * 2 + 1, 0.05, outer * 2 + 1),
		Transparency = 1,
		Material = Enum.Material.SmoothPlastic,
	})
	local gui = Instance.new("SurfaceGui")
	gui.Name, gui.Face, gui.LightInfluence, gui.AlwaysOnTop = "CastCircleLight", Enum.NormalId.Top, 0, false
	gui.SizingMode, gui.PixelsPerStud = Enum.SurfaceGuiSizingMode.PixelsPerStud, PIXELS
	gui.Parent = circle
	local margin = 0.5 / (outer * 2 + 1)
	local function group(name: string): Frame
		local f = Instance.new("Frame")
		f.Name, f.BackgroundTransparency, f.AnchorPoint = name, 1, Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromScale(0.5, 0.5)
		f.Size = UDim2.fromScale(1 - margin * 2, 1 - margin * 2)
		f.Parent = gui
		return f
	end
	-- 芯の線＋外へ少しずつ薄れる光を、同じ形の枠を重ねて作る（UIStrokeは枠1つに1本だけ効くため）。
	-- 光の帯は線を中心に内と外の両側へ同じだけ広がる（輪は枠を帯の幅（画素は整数）だけ小さくし、星の辺は高さ0の線の両側に半分ずつ）。
	local GLOW_LAYERS: { { width: number, color: Color3, alpha: number } } = {
		{ width = 1.6, color = CORE, alpha = 0.62 }, -- 芯の細い線（青白）
		{ width = 5, color = GLOW, alpha = 0.26 }, -- 線のすぐ外の色の光
		{ width = 10, color = GLOW, alpha = 0.15 },
		{ width = 16, color = GLOW, alpha = 0.09 },
		{ width = 24, color = GLOW, alpha = 0.05 }, -- いちばん外のにじみ（帯の幅0.6スタッドまで。11/29 Studioで0.35/0.6/1.0を比べ、0.6が広がりすぎず見える）
	}
	local function glowLine(parent: Instance, name: string, position: UDim2, size: UDim2, rotation: number, round: boolean, strength: number)
		for i, layer in GLOW_LAYERS do
			local f = Instance.new("Frame")
			f.Name = if i == 1 then name else name .. "Glow" .. i
			f.BackgroundTransparency, f.AnchorPoint = 1, Vector2.new(0.5, 0.5)
			f.Position = position
			f.Size, f.Rotation = if round then size + UDim2.fromOffset(-math.round(layer.width), -math.round(layer.width)) else size, rotation
			if round then
				local corner = Instance.new("UICorner")
				corner.CornerRadius, corner.Parent = UDim.new(1, 0), f
			end
			local stroke = Instance.new("UIStroke")
			stroke.Name, stroke.Color = "Light", layer.color
			stroke.Thickness = if round then layer.width else layer.width / 2
			stroke.Transparency = 1 - layer.alpha * strength
			stroke.Parent = f
			f.Parent = parent
		end
	end
	local rings = group("Rings")
	local star = group("Star")
	glowLine(rings, "Outer", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1, 1), 0, true, 0.75)
	glowLine(rings, "Middle", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(2.7 / 3.2, 2.7 / 3.2), 0, true, 0.55)
	glowLine(star, "Inner", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1.4 / 3.2, 1.4 / 3.2), 0, true, 0.55)
	-- 六芒星（2つの三角形）。辺は線（高さ0の枠）にして、同じ光り方にする
	local starR = 2.6 / 3.2 / 2 -- 枠の大きさに対する割合
	local sideLength = starR * math.sqrt(3)
	for tri = 0, 1 do
		for k = 0, 2 do
			local angle = math.rad(k * 120 + tri * 60 + 90)
			local cx, cy = 0.5 + math.cos(angle) * starR / 2, 0.5 - math.sin(angle) * starR / 2
			glowLine(star, "StarEdge", UDim2.fromScale(cx, cy), UDim2.new(sideLength, 0, 0, 0), 90 - math.deg(angle), false, 0.45)
		end
	end
	local started = os.clock()
	local conn: RBXScriptConnection? = nil
	local stopped = false
	local rangeOverlay = CastRangeOverlay.new()
	local function stop()
		if stopped then
			return
		end
		stopped = true
		if conn then
			conn:Disconnect()
		end
		circle:Destroy()
		rangeOverlay.destroy()
		castStops[model], castTargets[model] = nil, nil
	end
	castStops[model] = stop
	conn = game:GetService("RunService").RenderStepped:Connect(function()
		local t = os.clock() - started
		if t >= duration or not body.Parent then
			stop()
			return
		end
		-- 出はじめは小さく、すぐ広がる
		local grow = math.min(1, t / 0.18)
		local at = CFrame.new(ground(castTargets[model] or d.pos) + Vector3.new(0, 0.12, 0))
		rangeOverlay.update(at.Position, outer * grow)
		local width = math.max(0.2, (outer * 2 + 1) * grow)
		circle.Size = Vector3.new(width, 0.05, width)
		circle.CFrame = at
		-- 外の輪と星を逆向きにゆっくり回す
		rings.Rotation = math.deg(t * 0.9 / scale)
		star.Rotation = -math.deg(t * 0.6)
	end)
	if duration >= 0.5 then
		sound({ "spell" }, body.Position, mine, nil, 0.8)
	end
end

-- 技の続きの出来事の音（#178：発動の瞬間だけでなく、雷の1本ずつ・地震の揺れ・罠の作動・回避なども鳴らす）
local function bodyOf(model: any): BasePart?
	if typeof(model) ~= "Instance" then
		return nil
	end
	return model:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function repeatSound(names: { string }, pos: Vector3, every: number, seconds: number, volume: number)
	task.spawn(function()
		local t = 0
		while t < seconds do
			task.wait(every)
			t += every
			sound(names, pos, false, nil, volume)
		end
	end)
end

function SkillLooks.event(d: any)
	local t = d.t
	if t == "companyLightning" and typeof(d.pos) == "Vector3" then
		sound({ "thunder" }, d.pos, false, 1 + (math.random() - 0.5) * 0.2, 0.8)
	elseif t == "companyArea" and typeof(d.pos) == "Vector3" then
		local duration = tonumber(d.duration) or 0
		if d.kind == "quake" then
			-- 揺れ続ける間、地鳴りと岩の音
			repeatSound({ "debris" }, d.pos, 0.5, duration, 0.6)
			repeatSound({ "rockThud" }, d.pos, 1.5, duration, 0.7)
		elseif d.kind == "sanctuary" then
			repeatSound({ "chime" }, d.pos, 1, duration, 0.35)
		elseif d.kind == "barrier" then
			sound({ "shimmer" }, d.pos, false, 0.8, 0.6)
		end
	elseif t == "companyBuff" then
		local body = bodyOf(d.model)
		if body then
			local names = if d.kind == "guard"
				then { "clang", "shimmer" }
				elseif d.kind == "shield" then { "shimmer" }
				elseif d.kind == "fast" then { "magicWhoosh" }
				else { "chime" }
			sound(names, body.Position, isMine(d.model), nil, 0.6)
		end
	elseif t == "companyBolt" then
		local body = bodyOf(d.model)
		if body then
			sound(if d.kind == "drain" then { "gurgle" } else { "shimmerFall" }, body.Position, isMine(d.model), nil, 0.6)
		end
	elseif t == "companyLink" then
		local body = bodyOf(d.target)
		if body then
			sound({ "shimmer" }, body.Position, isMine(d.target) or isMine(d.model), 1.2, 0.5)
		end
	elseif t == "basicEvade" then
		local body = bodyOf(d.model)
		if body then
			sound({ "windLight" }, body.Position, isMine(d.model), 1.3, 0.8)
		end
	elseif t == "basicIntimidate" and typeof(d.pos) == "Vector3" then
		sound({ "roar" }, d.pos, false, 0.9, 0.9)
	elseif t == "basicShadowLink" then
		local body = bodyOf(d.target)
		if body then
			sound({ "chains" }, body.Position, isMine(d.target), 0.8, 0.8)
		end
	end
end

-- 罠が作動した音（見えている罠だけ。Fx 側で見え方を判定してから呼ぶ）
function SkillLooks.trapTriggered(pos: Vector3)
	sound({ "trapSnap", "clamp" }, pos, false, nil, 0.9)
end

-- 地面をえぐる地震（2026-10-20 会社：アースクエイク・アースインパクト）。
-- 揺れのたびに、範囲の中で岩の板が斜めに突き上がって土煙を上げ、また沈む。中心はえぐれた穴
local ROCKS = { Color3.fromRGB(112, 90, 66), Color3.fromRGB(96, 80, 64), Color3.fromRGB(128, 112, 92), Color3.fromRGB(84, 70, 56) }
function SkillLooks.gouge(center: Vector3, radius: number, duration: number, pulses: number)
	local floor = ground(center)
	local every = math.max(0.15, duration / math.max(1, pulses))
	for k = 0, pulses - 1 do
		task.delay(k * every * slow(), function()
			local count = math.clamp(math.floor(radius / 2.5), 4, 9)
			for _ = 1, count do
				local a = math.random() * math.pi * 2
				local dist = math.sqrt(math.random()) * radius * 0.9
				local at = floor + Vector3.new(math.cos(a) * dist, 0, math.sin(a) * dist)
				local size = Vector3.new(1.6 + math.random() * 2.4, 0.8 + math.random() * 1.2, 2.2 + math.random() * 3)
				local tilt = CFrame.Angles(math.rad(math.random(-50, 50)), math.random() * math.pi * 2, math.rad(math.random(-45, 45)))
				local slab = part({
					Name = "QuakeSlab",
					Size = size,
					CFrame = CFrame.new(at - Vector3.new(0, size.Y, 0)) * tilt,
					Color = ROCKS[math.random(1, #ROCKS)],
					Material = Enum.Material.Rock,
					Transparency = 0,
				})
				local up = CFrame.new(at + Vector3.new(0, size.Y * 0.35, 0)) * tilt
				game:GetService("TweenService")
					:Create(slab, TweenInfo.new(0.12 * slow(), Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = up })
					:Play()
				task.delay(0.45 * slow(), function()
					if slab.Parent then
						fade(slab, 0.5, { CFrame = up - Vector3.new(0, size.Y * 1.2, 0), Transparency = 0.6 })
					end
				end)
				burstAt(at, Color3.fromRGB(150, 125, 95), SMOKE, 4, 2.2, 5, 0)
			end
			-- 飛び散る石つぶて
			for _ = 1, 6 do
				local a = math.random() * math.pi * 2
				local chip = part({
					Name = "QuakeDebris",
					Size = Vector3.one * (0.4 + math.random() * 0.4),
					Position = floor + Vector3.new(0, 0.5, 0),
					Color = ROCKS[math.random(1, #ROCKS)],
					Material = Enum.Material.Rock,
				})
				local r = radius * (0.3 + math.random() * 0.6)
				fade(chip, 0.6, { Position = floor + Vector3.new(math.cos(a) * r, 2 + math.random() * 3, math.sin(a) * r), Transparency = 1 })
			end
		end)
	end
end

-- 範囲の炸裂に足す演出
function SkillLooks.burst(d: any)
	if typeof(d.pos) ~= "Vector3" then
		return
	end
	local id = tostring(d.weapon)
	if id == "trap_blast" then
		burstAt(d.pos, ELEMENT_COLOR.fire, FIRE, 30, 2.2, 14)
		burstAt(d.pos, Color3.fromRGB(80, 70, 60), SMOKE, 12, 3, 8, 0)
		sound({ "explosion" }, d.pos, false)
	elseif id == "trap_ice" then
		burstAt(d.pos, ELEMENT_COLOR.water, SPARK, 20, 0.8, 8)
		sound({ "iceCrack" }, d.pos, false)
	elseif id == "tool_trap" then
		sound({ "trapSnap" }, d.pos, false)
	elseif id == "dagger_impact" then
		burstAt(d.pos, POISON, SMOKE, 16, 3, 8, 0.2)
		sound({ "explosion", "bubbles" }, d.pos, false)
	elseif id == "greatsword_slam" then
		-- アースインパクト：たたきつけた周りの地面をえぐる（1回の大きな揺れ）
		SkillLooks.gouge(d.pos, math.max(8, tonumber(d.radius) or 13), 0.3, 1)
	elseif id == "gstaff_quake" then
		burstAt(d.pos, Color3.fromRGB(160, 130, 95), SMOKE, 10, 3, 6, 0)
	elseif id == "staff_fireball" then
		burstAt(d.pos, ELEMENT_COLOR.fire, FIRE, 20, 1.8, 10)
		sound({ "fireBurst" }, d.pos, false)
	end
end

-- 設置したとき
function SkillLooks.place(d: any)
	if typeof(d.pos) == "Vector3" then
		sound({ "clamp" }, d.pos, false, nil, 0.8)
	end
end

return SkillLooks
