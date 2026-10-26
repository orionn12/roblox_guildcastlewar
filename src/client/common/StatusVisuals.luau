--!strict
-- 状態異常の見た目と音（設計書 #175。2026-10-17 ユーザー報告：もっと分かりやすく）。判定には関係しない。
--  毒　　：頭の上に濃い緑の泡がぶくぶく出て、はじける。「どく」の札
--  火傷　：体が燃える（炎・火の粉・ゆらぐ明かり・燃える音）
--  鈍足　：足のアイコン、足元に青い重りの輪
--  移動不可：足元に鎖の輪と、地面へつながる杭
--  スタン：頭の上を星が回る＋目が回る音
--  氷結　：氷の塊に閉じ込められる。解けると砕け散る音と破片
--  魔法詠唱不可：頭の上に紫の封印の紋
--  暗闇・光：頭のまわりに黒い霧／白い光
-- サーバーがキャラに付ける属性（Poisoned・Burning・Frozen・StatusStun・StatusRoot・StatusSlow・StatusSilence・Darkened・Blinded）を見て出す。
-- 頭の上には、かかっている状態異常のアイコンを横に並べて出す（重ならない）。
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Sfx = require(script.Parent.Sfx)
local Stealth = require(script.Parent.StealthView)

local StatusVisuals = {}

type Effect = { stop: () -> (), update: ((dt: number, body: BasePart, head: BasePart, t: number) -> ())? }

-- 表示の順番（頭の上のアイコンの並び）
local ORDER = { "stun", "freeze", "root", "slow", "silence", "poison", "burn", "darkness", "blind" }
local ATTR = {
	poison = "Poisoned",
	burn = "Burning",
	freeze = "Frozen",
	stun = "StatusStun",
	root = "StatusRoot",
	slow = "StatusSlow",
	silence = "StatusSilence",
	darkness = "Darkened",
	blind = "Blinded",
}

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

local function billboard(adornee: BasePart, size: UDim2, offset: Vector3): BillboardGui
	local bb = Instance.new("BillboardGui")
	bb.Adornee = adornee
	bb.Size = size
	bb.StudsOffset = offset
	bb.LightInfluence = 0
	bb.AlwaysOnTop = false
	bb.MaxDistance = 140
	bb.Parent = fxFolder()
	return bb
end

-- それぞれの状態異常の見た目 ------------------------------------------------

local builders: { [string]: (model: Model, body: BasePart, head: BasePart) -> Effect } = {}

builders.poison = function(_model, _body, _head)
	-- 濃い緑の泡が頭の上から湧いて、はじける
	local bubbles: { { p: Part, born: number, life: number, from: Vector3, drift: Vector3 } } = {}
	local nextBubble = 0
	return {
		update = function(_dt, _b, h, t)
			if t >= nextBubble and #bubbles < 9 then
				nextBubble = t + 0.14 + math.random() * 0.1
				local size = 0.35 + math.random() * 0.45
				local p = part({
					Name = "PoisonBubble",
					Shape = Enum.PartType.Ball,
					Size = Vector3.one * size,
					Color = if math.random() < 0.5 then Color3.fromRGB(46, 120, 40) else Color3.fromRGB(96, 168, 54),
					Transparency = 0.15,
					Material = Enum.Material.Glass,
				})
				table.insert(bubbles, {
					p = p,
					born = t,
					life = 0.7 + math.random() * 0.5,
					from = Vector3.new((math.random() - 0.5) * 1.4, 0.9, (math.random() - 0.5) * 1.4),
					drift = Vector3.new((math.random() - 0.5) * 0.6, 2.2 + math.random(), (math.random() - 0.5) * 0.6),
				})
			end
			for i = #bubbles, 1, -1 do
				local b = bubbles[i]
				local a = (t - b.born) / b.life
				if a >= 1 then
					-- はじける：一瞬ふくらんで消える
					local pop = b.p
					TweenService:Create(pop, TweenInfo.new(0.12), { Size = pop.Size * 1.8, Transparency = 1 }):Play()
					Debris:AddItem(pop, 0.15)
					table.remove(bubbles, i)
				else
					b.p.Position = h.Position + b.from + b.drift * a + Vector3.new(math.sin(t * 6 + i) * 0.15, 0, 0)
				end
			end
		end,
		stop = function()
			for _, b in bubbles do
				b.p:Destroy()
			end
			table.clear(bubbles)
		end,
	}
end

builders.burn = function(_model, body, _head)
	local fire = Instance.new("Fire")
	fire.Name = "BurnFlames"
	fire.Size, fire.Heat = 5, 9
	fire.Color, fire.SecondaryColor = Color3.fromRGB(255, 110, 30), Color3.fromRGB(255, 220, 90)
	fire.Parent = body
	local embers = Instance.new("ParticleEmitter")
	embers.Name = "BurnEmbers"
	embers.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	embers.Color = ColorSequence.new(Color3.fromRGB(255, 170, 60))
	embers.LightEmission, embers.Rate = 1, 18
	embers.Speed, embers.Lifetime = NumberRange.new(2, 5), NumberRange.new(0.4, 0.9)
	embers.Size = NumberSequence.new(0.35, 0.05)
	embers.Acceleration = Vector3.new(0, 6, 0)
	embers.SpreadAngle = Vector2.new(40, 40)
	embers.Parent = body
	local light = Instance.new("PointLight")
	light.Name = "BurnGlow"
	light.Color, light.Range, light.Brightness, light.Shadows = Color3.fromRGB(255, 140, 50), 10, 1.2, false
	light.Parent = body
	local stopLoop = Sfx.loop("flameLoop", body)
	return {
		update = function(_dt, _b, _h, t)
			light.Brightness = 1 + math.sin(t * 17) * 0.35 + math.sin(t * 7) * 0.2
		end,
		stop = function()
			fire.Enabled = false
			embers.Enabled = false
			Debris:AddItem(fire, 1)
			Debris:AddItem(embers, 1)
			light:Destroy()
			stopLoop()
		end,
	}
end

builders.freeze = function(_model, _body, _head)
	-- 氷の塊（半透明の青い塊と、まわりのとがった氷）
	local block = part({
		Name = "FreezeBlock",
		Size = Vector3.new(4.2, 6.4, 4.2),
		Color = Color3.fromRGB(95, 175, 235),
		Material = Enum.Material.Ice,
		Transparency = 0.5,
	})
	local shards: { { p: Part, offset: CFrame } } = {}
	for i = 1, 7 do
		local a = i * math.pi * 2 / 7
		local p = part({
			Name = "FreezeShard",
			Size = Vector3.new(0.9, 2.6 + (i % 3) * 0.6, 0.9),
			Color = Color3.fromRGB(190, 235, 255),
			Material = Enum.Material.Ice,
			Transparency = 0.15,
		})
		table.insert(
			shards,
			{ p = p, offset = CFrame.new(math.cos(a) * 2.3, -1.8 + (i % 2) * 0.5, math.sin(a) * 2.3) * CFrame.Angles(math.cos(a) * 0.5, 0, math.sin(a) * 0.5) }
		)
	end
	return {
		update = function(_dt, b, _h, _t)
			block.CFrame = CFrame.new(b.Position)
			for _, s in shards do
				s.p.CFrame = CFrame.new(b.Position) * s.offset
			end
		end,
		stop = function()
			-- 先に氷を片付けてから、砕け散る演出（演出が失敗しても氷を残さない）
			local center = block.Position
			block:Destroy()
			for _, s in shards do
				s.p:Destroy()
			end
			for i = 1, 10 do
				local a = i * math.pi * 2 / 10
				local piece = part({
					Name = "IceFragment",
					Size = Vector3.new(0.6, 0.6, 0.6) * (0.6 + math.random()),
					Color = Color3.fromRGB(190, 235, 255),
					Material = Enum.Material.Ice,
					Position = center + Vector3.new(0, math.random() * 2 - 1, 0),
				})
				TweenService:Create(piece, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Position = center + Vector3.new(math.cos(a) * 5, -2, math.sin(a) * 5),
					Transparency = 1,
				}):Play()
				Debris:AddItem(piece, 0.55)
			end
			Sfx.at("iceShatter", center)
		end,
	}
end

builders.stun = function(_model, _body, _head)
	-- 頭の上を回る3つの星
	local stars: { BillboardGui } = {}
	for _ = 1, 3 do
		local anchor = part({ Name = "StunStarAnchor", Size = Vector3.one * 0.1, Transparency = 1 })
		local bb = billboard(anchor, UDim2.fromOffset(18, 18), Vector3.zero)
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Text = "★"
		label.TextScaled = true
		label.TextColor3 = Color3.fromRGB(255, 225, 70)
		label.TextStrokeColor3 = Color3.fromRGB(120, 70, 0)
		label.TextStrokeTransparency = 0
		label.Font = Enum.Font.GothamBlack
		label.Parent = bb
		bb:SetAttribute("Anchor", true)
		bb.Name = "StunStar"
		table.insert(stars, bb)
	end
	return {
		update = function(_dt, _b, h, t)
			for i, bb in stars do
				local a = t * 4 + i * math.pi * 2 / 3
				local anchor = (bb.Adornee :: any) :: BasePart?
				if anchor then
					anchor.Position = h.Position + Vector3.new(math.cos(a) * 2, 1.6 + math.sin(t * 6 + i) * 0.2, math.sin(a) * 2)
				end
			end
		end,
		stop = function()
			for _, bb in stars do
				local anchor = bb.Adornee
				bb:Destroy()
				if anchor then
					anchor:Destroy()
				end
			end
		end,
	}
end

builders.root = function(_model, body, _head)
	-- 足元の鎖の輪と、地面に打ち込まれた杭へ伸びる鎖
	local links: { { p: Part, offset: CFrame } } = {}
	for ring = 0, 1 do
		for i = 1, 10 do
			local a = i * math.pi * 2 / 10
			local p = part({
				Name = "ChainLink",
				Size = Vector3.new(0.5, 0.22, 0.75),
				Color = Color3.fromRGB(80, 78, 74),
				Material = Enum.Material.Metal,
			})
			table.insert(links, {
				p = p,
				offset = CFrame.new(math.cos(a) * 1.4, -2.4 + ring * 0.7, math.sin(a) * 1.4) * CFrame.Angles(0, -a, if i % 2 == 0 then math.pi / 2 else 0),
			})
		end
	end
	local stakes: { BasePart } = {}
	local origin = body.Position
	for i = 1, 4 do
		local a = i * math.pi / 2 + math.pi / 4
		local base = origin + Vector3.new(math.cos(a) * 3.2, -2.6, math.sin(a) * 3.2)
		table.insert(
			stakes,
			part({ Name = "ChainStake", Size = Vector3.new(0.5, 1.4, 0.5), Color = Color3.fromRGB(60, 52, 44), Material = Enum.Material.Metal, Position = base })
		)
	end
	local tethers: { BasePart } = {}
	for _ = 1, 4 do
		table.insert(
			tethers,
			part({ Name = "ChainTether", Size = Vector3.new(0.18, 0.18, 1), Color = Color3.fromRGB(90, 88, 82), Material = Enum.Material.Metal })
		)
	end
	return {
		update = function(_dt, b, _h, t)
			local center = CFrame.new(b.Position) * CFrame.Angles(0, math.sin(t * 2) * 0.05, 0)
			for _, l in links do
				l.p.CFrame = center * l.offset
			end
			for i, tether in tethers do
				local from = stakes[i].Position + Vector3.new(0, 0.6, 0)
				local to = b.Position + Vector3.new(0, -2.3, 0)
				tether.Size = Vector3.new(0.18, 0.18, (to - from).Magnitude)
				tether.CFrame = CFrame.lookAt((from + to) / 2, to)
			end
		end,
		stop = function()
			for _, l in links do
				l.p:Destroy()
			end
			for _, s in stakes do
				s:Destroy()
			end
			for _, tether in tethers do
				tether:Destroy()
			end
		end,
	}
end

builders.slow = function(_model, _body, _head)
	-- 足元の青い重りの輪（ゆっくり脈打つ）
	local ringPart = part({
		Name = "SlowRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.12, 4.2, 4.2),
		Color = Color3.fromRGB(90, 150, 235),
		Transparency = 0.45,
	})
	local inner = part({
		Name = "SlowRingInner",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.14, 2.6, 2.6),
		Color = Color3.fromRGB(60, 100, 190),
		Transparency = 0.6,
	})
	return {
		update = function(_dt, b, _h, t)
			local ground = CFrame.new(b.Position + Vector3.new(0, -2.75, 0)) * CFrame.Angles(0, 0, math.pi / 2)
			local pulse = 1 + math.sin(t * 3) * 0.08
			ringPart.CFrame = ground
			ringPart.Size = Vector3.new(0.12, 4.2 * pulse, 4.2 * pulse)
			inner.CFrame = ground
		end,
		stop = function()
			ringPart:Destroy()
			inner:Destroy()
		end,
	}
end

builders.silence = function(_model, _body, _head)
	-- 頭の上の紫の封印の紋（回る輪と×）
	local seal = part({
		Name = "SilenceSeal",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, 2.6, 2.6),
		Color = Color3.fromRGB(165, 90, 225),
		Transparency = 0.35,
	})
	local bars: { BasePart } = {}
	for _ = 1, 2 do
		table.insert(bars, part({ Name = "SilenceCross", Size = Vector3.new(0.25, 0.12, 2.2), Color = Color3.fromRGB(220, 160, 255), Transparency = 0.1 }))
	end
	return {
		update = function(_dt, _b, h, t)
			local top = CFrame.new(h.Position + Vector3.new(0, 2.2, 0)) * CFrame.Angles(0, t * 1.5, 0)
			seal.CFrame = top * CFrame.Angles(0, 0, math.pi / 2)
			bars[1].CFrame = top * CFrame.Angles(0, math.pi / 4, 0)
			bars[2].CFrame = top * CFrame.Angles(0, -math.pi / 4, 0)
		end,
		stop = function()
			seal:Destroy()
			for _, bar in bars do
				bar:Destroy()
			end
		end,
	}
end

local function cloud(color: Color3, emission: number): (model: Model, body: BasePart, head: BasePart) -> Effect
	return function(_model, _body, head)
		local anchor = part({ Name = "StatusCloud", Size = Vector3.one * 0.1, Transparency = 1, Position = head.Position })
		local e = Instance.new("ParticleEmitter")
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new(color)
		e.LightEmission, e.Rate = emission, 14
		e.Speed, e.Lifetime = NumberRange.new(0.5, 1.2), NumberRange.new(0.6, 1.1)
		e.Size = NumberSequence.new(1.6, 2.6)
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
		e.SpreadAngle = Vector2.new(180, 180)
		e.Parent = anchor
		return {
			update = function(_dt, _b, h, _t)
				anchor.Position = h.Position
			end,
			stop = function()
				e.Enabled = false
				Debris:AddItem(anchor, 1.2)
			end,
		}
	end
end
builders.darkness = cloud(Color3.fromRGB(40, 20, 60), 0)
builders.blind = cloud(Color3.fromRGB(255, 255, 240), 0.8)

-- かかったときの音（場所の付いた音）
local APPLY_SOUND: { [string]: { string } } = {
	poison = { "bubbles" },
	burn = { "fireBurst", "sizzle" },
	freeze = { "iceCrack" },
	stun = { "clang", "birds" },
	root = { "chains" },
	slow = { "shimmerFall" },
	silence = { "poofShort", "spell" },
	darkness = { "airy" },
	blind = { "shimmer" },
}

-- 治ったときの音（氷結は砕ける音を builders.freeze で鳴らす）
local CLEAR_SOUND: { [string]: { string } } = {
	poison = { "windLight" },
	burn = { "sizzle" },
	stun = { "poofShort" },
	root = { "chainShort" },
	slow = { "windLight" },
	silence = { "chime" },
	darkness = { "windLight" },
	blind = { "windLight" },
}

-- 頭の上のアイコンの列 ---------------------------------------------------------

-- 全体の管理 -----------------------------------------------------------------

type Tracked = { effects: { [string]: Effect }, chips: { [string]: Frame }, icons: BillboardGui?, row: Frame? }
-- 弱い参照にしない（Roblox ではインスタンスの Lua 側の参照が回収されて作り直されることがあり、
-- 片付けが漏れて泡や札が残る・二重にできる）。いなくなったモデルは見直しのたびに片付ける
local tracked: { [Model]: Tracked } = {}

local function clearModel(model: Model)
	local t = tracked[model]
	if not t then
		return
	end
	for _, e in t.effects do
		pcall(e.stop)
	end
	if t.icons then
		t.icons:Destroy()
	end
	tracked[model] = nil
end

local function alive(model: Model): (BasePart?, BasePart?)
	local ok, parent = pcall(function()
		return model.Parent
	end)
	if not ok or not parent then
		return nil, nil
	end
	local human = model:FindFirstChildOfClass("Humanoid")
	if not human or human.Health <= 0 or model:GetAttribute("Downed") then
		return nil, nil
	end
	local body = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	local head = (model:FindFirstChild("Head") or body) :: BasePart?
	return body, head
end

function StatusVisuals.refresh(model: Model)
	local body, head = alive(model)
	if not body or not head then
		clearModel(model)
		return
	end
	local visible = Stealth.visible(model)
	local entry = tracked[model]
	for _, kind in ORDER do
		local on = visible and model:GetAttribute(ATTR[kind]) == true
		local have = entry and entry.effects[kind]
		if on and not have then
			if not entry then
				entry = { effects = {}, chips = {} }
				tracked[model] = entry
			end
			local e = entry :: Tracked
			local ok, effect = pcall(builders[kind], model, body, head)
			if ok then
				e.effects[kind] = effect
			end
		elseif not on and have then
			local e = entry :: Tracked
			pcall(have.stop)
			local clear = CLEAR_SOUND[kind]
			if clear and visible then
				for _, name in clear do
					Sfx.at(name, body.Position, { volume = 0.6 })
				end
			end
			e.effects[kind] = nil
			local chip = e.chips[kind]
			if chip then
				chip:Destroy()
				e.chips[kind] = nil
			end
		end
	end
	if entry and next(entry.effects) == nil then
		clearModel(model)
	end
end

local started = false
function StatusVisuals.start()
	if started then
		return
	end
	started = true
	-- 見直しの間隔はフレームの経過時間で数える（os.clock だと試験の模擬時間で進まない）
	local sinceScan = math.huge
	RunService.RenderStepped:Connect(function(dt: number)
		local t = os.clock()
		sinceScan += dt
		if sinceScan >= 0.12 then
			sinceScan = 0
			for _, model in CollectionService:GetTagged("Combatant") do
				if model:IsA("Model") and model:GetAttribute("Combatant") then
					StatusVisuals.refresh(model)
				end
			end
			for _, model in workspace:GetChildren() do
				if model:IsA("Model") and (model:GetAttribute("Combatant") or tracked[model]) then
					StatusVisuals.refresh(model)
				end
			end
			for model in table.clone(tracked) do
				local ok, inside = pcall(function()
					return model:IsDescendantOf(workspace)
				end)
				if not ok or not inside then
					clearModel(model)
				end
			end
		end
		for model, entry in tracked do
			local body, head = alive(model)
			if body and head then
				for _, e in entry.effects do
					if e.update then
						pcall(e.update, dt, body, head, t)
					end
				end
			end
		end
	end)
end

-- かかった瞬間の音（Fx の status から呼ぶ）
function StatusVisuals.onApplied(model: Model?, kind: string)
	local body = model and model:FindFirstChild("HumanoidRootPart") :: BasePart?
	local list = APPLY_SOUND[kind]
	if not body or not list then
		return
	end
	for _, name in list do
		Sfx.at(name, body.Position)
	end
end

return StatusVisuals
