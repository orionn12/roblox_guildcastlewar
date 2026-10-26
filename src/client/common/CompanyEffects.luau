--!strict
-- 判定を持たない会社決定の演出。継続物は終了・死亡・モデル破棄で必ず除去する。
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")
local SkillLooks = require(script.Parent.SkillLooks)
local Effects = {}
function Effects.install(handlers: any, make: any)
	local active: { [() -> ()]: boolean } = {}
	handlers.companyClear = function()
		for stop in table.clone(active) do
			stop()
		end
	end
	local function root(model: Model?): BasePart?
		if not model then
			return nil
		end
		local ok, parent = pcall(function()
			return model.Parent
		end)
		return if ok and parent then model:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	end
	-- 氷結・火傷の見た目は StatusVisuals（属性から出す）へ移した（#175）
	-- ソウルリンクの線は1人2本まで（2026-10-21 会社）。線ごとに番号で管理する。
	type LinkLine = { target: Model, stop: () -> () }
	local links: { [Model]: { [number]: LinkLine } } = {}
	local buffs: { [Model]: { [string]: (() -> ())? } } = setmetatable({}, { __mode = "k" }) :: any

	local function track(duration: number, callback: (number) -> boolean, cleanup: () -> ()): () -> ()
		local at = os.clock()
		local done = false
		local connection: RBXScriptConnection?
		local function finish()
			if done then
				return
			end
			done = true
			active[finish] = nil
			if connection then
				connection:Disconnect()
			end
			cleanup()
		end
		connection = RunService.RenderStepped:Connect(function()
			local elapsed = os.clock() - at
			if elapsed >= duration or not callback(elapsed) then
				finish()
			end
		end)
		active[finish] = true
		return finish
	end
	local function line(a: Vector3, b: Vector3, color: Color3, width: number, duration: number): BasePart
		local p = make({
			Name = "CompanyEnergy",
			Size = Vector3.new(width, width, math.max(0.01, (a - b).Magnitude)),
			Color = color,
			CFrame = CFrame.lookAt((a + b) / 2, b),
		})
		Debris:AddItem(p, duration)
		return p
	end
	handlers.companyBolt = function(d: any)
		local target = root(d.model)
		if not target then
			return
		end
		local p = make({
			Name = "AllySpell",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * 0.55,
			Transparency = 0.35,
			Color = if d.kind == "drain" then Color3.fromRGB(175, 95, 230) else Color3.fromRGB(180, 235, 255),
			Position = d.from,
		})
		track(0.3, function(t)
			local r = root(d.model)
			if not r then
				return false
			end
			p.Position = d.from:Lerp(r.Position, t / 0.3)
			return true
		end, function()
			p:Destroy()
		end)
	end
	handlers.companyLinkCut = function(d: any)
		local own = links[d.model]
		local entry = own and own[d.id]
		if entry then
			entry.stop()
		end
	end
	handlers.companyLink = function(d: any)
		local own: { [number]: LinkLine } = links[d.model] or {}
		links[d.model] = own
		local id = tonumber(d.id) or 0
		-- 同じ相手へのつなぎ直しと3本目は、サーバーと同じく古い線を消す
		local ids: { number } = {}
		for other, entry in own do
			if entry.target == d.target then
				entry.stop()
			else
				table.insert(ids, other)
			end
		end
		table.sort(ids)
		while #ids >= 2 do
			local oldest = table.remove(ids, 1) :: number
			local entry = own[oldest]
			if entry then
				entry.stop()
			end
		end
		local a, b = root(d.model), root(d.target)
		if not a or not b then
			return
		end
		-- 緑の光の線：芯と、まわりの淡い光
		local p = line(a.Position, b.Position, Color3.fromRGB(150, 255, 160), 0.16, d.duration + 1)
		local glow = line(a.Position, b.Position, Color3.fromRGB(70, 230, 110), 0.55, d.duration + 1)
		glow.Name, glow.Transparency = "CompanyEnergyGlow", 0.7
		local shine = Instance.new("PointLight")
		shine.Color, shine.Range, shine.Brightness, shine.Parent = Color3.fromRGB(110, 255, 140), 8, 1.2, p
		local stop: () -> ()
		stop = track(d.duration, function(t)
			local ra, rb = root(d.model), root(d.target)
			if not ra or not rb or (ra.Position - rb.Position).Magnitude > d.range then
				return false
			end
			local ha, hb = d.model:FindFirstChildOfClass("Humanoid"), d.target:FindFirstChildOfClass("Humanoid")
			if not ha or not hb or ha.Health <= 0 or hb.Health <= 0 then
				return false
			end
			local length = (ra.Position - rb.Position).Magnitude
			local pulse = math.sin(t * 8)
			p.Size = Vector3.new(0.15 + pulse * 0.03, 0.15 + pulse * 0.03, length)
			glow.Size = Vector3.new(0.55 + pulse * 0.12, 0.55 + pulse * 0.12, length)
			p.CFrame = CFrame.lookAt((ra.Position + rb.Position) / 2, rb.Position)
			glow.CFrame = p.CFrame
			glow.Transparency = 0.68 + pulse * 0.08
			return true
		end, function()
			p:Destroy()
			glow:Destroy()
			local entry = own[id]
			if entry and entry.stop == stop then
				own[id] = nil
			end
			if next(own) == nil and links[d.model] == own then
				links[d.model] = nil
			end
		end)
		own[id] = { target = d.target, stop = stop }
	end
	-- ライト（2026-10-21 会社）：自分の上に光の玉が浮かび、その玉からまわりへ光を放つ
	handlers.companyLightOrb = function(d: any)
		local r = root(d.model)
		if not r then
			return
		end
		local duration = math.max(0.4, tonumber(d.duration) or 1.2)
		local radius = math.max(2, tonumber(d.radius) or 10)
		local orb = make({ Name = "LightOrb", Shape = Enum.PartType.Ball, Size = Vector3.one * 0.3, Color = Color3.fromRGB(255, 250, 225) })
		local halo = make({
			Name = "LightOrbHalo",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * 0.6,
			Color = Color3.fromRGB(255, 236, 160),
			Transparency = 0.6,
		})
		local shine = Instance.new("PointLight")
		shine.Color, shine.Range, shine.Brightness, shine.Shadows, shine.Parent = Color3.fromRGB(255, 246, 210), radius * 1.6, 0, false, orb
		local rays = Instance.new("ParticleEmitter")
		rays.Name = "LightOrbRays"
		rays.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		rays.Color = ColorSequence.new(Color3.fromRGB(255, 252, 230), Color3.fromRGB(255, 225, 140))
		rays.Rate = 70
		rays.Lifetime = NumberRange.new(0.4, 0.7)
		rays.Speed = NumberRange.new(radius * 1.2, radius * 1.8)
		rays.SpreadAngle = Vector2.new(180, 180)
		rays.LightEmission = 1
		rays.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0.1) })
		rays.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
		rays.Parent = orb
		track(duration, function(t)
			local body = root(d.model)
			if not body or d.model:GetAttribute("LightFieldUntil") == 0 then
				return false
			end
			local grow = math.clamp(t / 0.25, 0, 1)
			local fadeOut = math.clamp((duration - t) / 0.35, 0, 1)
			local center = body.Position + Vector3.new(0, 4.6 + math.sin(t * 4) * 0.12, 0)
			orb.Size = Vector3.one * (0.3 + 1.1 * grow)
			orb.CFrame = CFrame.new(center)
			orb.Transparency = 1 - fadeOut
			halo.Size = Vector3.one * (0.6 + 2.6 * grow + math.sin(t * 10) * 0.15)
			halo.CFrame = orb.CFrame
			halo.Transparency = 0.6 + 0.4 * (1 - fadeOut)
			shine.Brightness = 6 * grow * fadeOut
			rays.Enabled = t < duration - 0.35
			return true
		end, function()
			orb:Destroy()
			halo:Destroy()
		end)
	end
	handlers.companyBuff = function(d: any)
		if not root(d.model) then
			return
		end
		local previous: { [string]: (() -> ())? } = buffs[d.model] or {}
		buffs[d.model] = previous
		local priorStop = previous[d.kind]
		if priorStop then
			priorStop()
		end
		local color = if d.kind == "shield"
			then Color3.fromRGB(100, 245, 165)
			elseif d.kind == "guard" then Color3.fromRGB(60, 130, 255)
			elseif d.kind == "bless" then Color3.fromRGB(255, 226, 140)
			else Color3.fromRGB(155, 218, 255)
		local p = make({
			Name = "SpellBuff_" .. d.kind,
			Size = if d.kind == "fast" then Vector3.new(1.1, 0.2, 0.8) elseif d.kind == "guard" then Vector3.new(1.8, 1.8, 0.2) else Vector3.one * 0.45,
			Color = color,
			Transparency = 0.25,
		})
		if d.kind == "guard" or d.kind == "shield" then
			p.Shape = Enum.PartType.Ball
		end
		if d.kind == "shield" then
			p.Size, p.Transparency = Vector3.new(4.5, 6, 4.5), 0.8
		end
		-- ホーリーガード（2026-10-21 会社）：対象のまわりを青いベールが包む
		local veil = d.kind == "guard"
		if veil then
			p.Size, p.Transparency, p.Material = Vector3.new(5, 6.6, 5), 0.6, Enum.Material.ForceField
			local drift = Instance.new("ParticleEmitter")
			drift.Name = "GuardVeilMotes"
			drift.Texture = "rbxasset://textures/particles/sparkles_main.dds"
			drift.Color = ColorSequence.new(Color3.fromRGB(150, 205, 255), Color3.fromRGB(70, 130, 255))
			drift.Rate = 10
			drift.Lifetime = NumberRange.new(1, 1.6)
			drift.Speed = NumberRange.new(0.3, 0.8)
			drift.Acceleration = Vector3.new(0, 0.8, 0)
			drift.SpreadAngle = Vector2.new(180, 180)
			drift.LightEmission = 0.6
			drift.Size = NumberSequence.new(0.18)
			drift.Transparency =
				NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.3), NumberSequenceKeypoint.new(1, 1) })
			drift.Parent = p
		end
		-- ブレス（2026-10-21 会社：もっと天使らしく）：金色の光の輪を頭上に、白い羽を背中に
		local angel = d.kind == "bless"
		if angel then
			p.Shape, p.Size, p.Transparency = Enum.PartType.Cylinder, Vector3.new(0.08, 1.5, 1.5), 1
		end
		local ornaments: { { part: BasePart, offset: CFrame } } = {}
		local function ornament(name: string, size: Vector3, offset: CFrame, tint: Color3)
			local item = make({ Name = name, Size = size, Color = tint, Transparency = 0.2 })
			item.Parent = p
			table.insert(ornaments, { part = item, offset = offset })
		end
		if angel then
			-- 光の輪：小さな光の粒を輪に並べる（p は頭上の中心。円柱のX軸が上を向く）
			for i = 1, 18 do
				local a = i / 18 * math.pi * 2
				ornament("HaloBead", Vector3.one * 0.26, CFrame.new(0, math.cos(a) * 0.95, math.sin(a) * 0.95), Color3.fromRGB(255, 225, 120))
			end
			-- 羽：3枚ずつ重ねた白い羽根を、背中から斜め上へ広げる
			for _, side in { -1, 1 } do
				for i = 1, 4 do
					ornament(
						"AngelFeather",
						Vector3.new(0.6 - i * 0.07, 2.6 - i * 0.35, 0.1),
						CFrame.new(-2.3 + i * 0.32, side * (1.15 + i * 0.28), 0.7 + i * 0.04) * CFrame.Angles(0, 0, -side * (0.15 + i * 0.2)),
						Color3.fromRGB(250, 252, 255)
					)
				end
			end
		elseif d.kind == "fast" then
			p.Color = Color3.fromRGB(75, 150, 235)
			ornament("SpellbookPages", Vector3.new(0.98, 0.14, 0.72), CFrame.new(0, 0.15, 0), Color3.fromRGB(235, 244, 255))
			ornament("SpellbookClasp", Vector3.new(0.1, 0.1, 0.8), CFrame.new(0, 0.27, 0), Color3.fromRGB(170, 220, 255))
		end
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Brightness, light.Parent = color, 5, 0.4, p
		local stop: () -> ()
		stop = track(if d.kind == "fast" then math.huge else d.duration, function(t)
			local r = root(d.model)
			local human = if r then d.model:FindFirstChildOfClass("Humanoid") else nil
			if not r or not human or human.Health <= 0 then
				return false
			end
			if d.kind == "fast" and t > 0.2 and not d.model:GetAttribute("FastCastReady") then
				return false
			end
			local angle = t * 2
			p.CFrame = CFrame.new(r.Position + Vector3.new(math.cos(angle) * 1.5, 3 + math.sin(t * 3) * 0.15, math.sin(angle) * 1.5))
				* CFrame.Angles(0, -angle, 0)
			if d.kind == "shield" then
				p.CFrame = r.CFrame
			elseif veil then
				p.CFrame = r.CFrame
				p.Transparency = 0.58 + math.sin(t * 2.4) * 0.08
			elseif angel then
				-- 頭上の輪（円柱のX軸を上へ向けて水平にする）。羽はこの基準から背中へ下ろす
				p.CFrame = r.CFrame * CFrame.new(0, 3.0 + math.sin(t * 2) * 0.08, 0) * CFrame.Angles(0, 0, math.pi / 2)
			end
			for _, item in ornaments do
				item.part.CFrame = p.CFrame * item.offset
			end
			return true
		end, function()
			p:Destroy()
			local currentStop = previous[d.kind]
			if currentStop == stop then
				previous[d.kind] = nil
			end
		end)
		previous[d.kind] = stop
	end
	handlers.companyArea = function(d: any)
		local healing = d.kind == "healing" or d.kind == "sanctuary" or d.kind == "purify"
		local color = if healing
			then Color3.fromRGB(221, 231, 176)
			elseif d.kind == "quake" then Color3.fromRGB(96, 72, 50)
			elseif d.kind == "barrier" then Color3.fromRGB(65, 145, 255)
			else Color3.fromRGB(195, 229, 255)
		local radius = math.max(1, d.radius)
		if d.kind == "quake" then
			SkillLooks.gouge(d.pos, radius, d.duration, 10)
			return
		end
		local p = make({
			Name = "SpellArea_" .. d.kind,
			Shape = if d.kind == "barrier" or d.kind == "explosion" then Enum.PartType.Ball else Enum.PartType.Cylinder,
			Size = if d.kind == "barrier" or d.kind == "explosion" then Vector3.one * radius * 2 else Vector3.new(0.15, radius * 2, radius * 2),
			CFrame = CFrame.new(d.pos - Vector3.new(0, if d.kind == "barrier" or d.kind == "explosion" then 0 else 2.5, 0)) * CFrame.Angles(0, 0, math.pi / 2),
			Color = color,
			Transparency = if d.kind == "barrier" then 0.82 elseif d.kind == "light" then 0.86 else 0.8,
		})
		-- 縁を細い光の輪で見せる（板だけで視界を埋めない。#177）
		if d.kind == "light" or d.kind == "sanctuary" or d.kind == "healing" then
			SkillLooks.ring(d.pos - Vector3.new(0, 2.5, 0), radius * 0.7, Color3.fromRGB(255, 238, 167), 0.6, 1.5)
		end
		if d.kind == "sanctuary" then
			-- ギャラリーで好評だった聖域の光。薄い金色の輪と穏やかに上る光で味方を包む。
			local motes = Instance.new("ParticleEmitter")
			motes.Name = "SanctuaryMotes"
			motes.Texture = "rbxasset://textures/particles/sparkles_main.dds"
			motes.Color = ColorSequence.new(Color3.fromRGB(255, 243, 178), Color3.fromRGB(188, 218, 165))
			motes.Rate = 12
			motes.Lifetime = NumberRange.new(1.2, 2)
			motes.Speed = NumberRange.new(1, 2)
			motes.Acceleration = Vector3.new(0, 0.5, 0)
			motes.EmissionDirection = Enum.NormalId.Right
			motes.SpreadAngle = Vector2.new(22, 22)
			motes.LightEmission = 0.45
			motes.Size = NumberSequence.new(0.32)
			motes.Transparency =
				NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.25), NumberSequenceKeypoint.new(1, 1) })
			motes.Parent = p
		end
		track(d.duration, function(t)
			if d.model then
				local r = root(d.model)
				if not r then
					return false
				end
				p.Position = r.Position
			end
			if d.kind == "explosion" then
				p.Color = Color3.new(1, 1, 1)
				p.Size = Vector3.one * radius * 2 * (0.5 + t / d.duration)
				p.Transparency = math.clamp(t / d.duration, 0.15, 1)
			elseif d.kind == "healing" or d.kind == "purify" then
				local width = radius * 2 * (0.3 + 0.7 * t / d.duration)
				p.Size = Vector3.new(0.15, width, width)
				p.Transparency = 0.4 + 0.6 * t / d.duration
			else
				p.Transparency = (if d.kind == "barrier" then 0.82 elseif d.kind == "light" then 0.86 else 0.78) + math.sin(t * 5) * 0.05
			end
			return true
		end, function()
			p:Destroy()
		end)
	end
	-- 召雷（2026-10-20 会社）：とても速い10連打を1本の雷として見せる。的を追いかけ、連打のあいだ形を変えながら光り続ける
	handlers.companyLightning = function(d: any)
		local duration = math.max(0.25, tonumber(d.duration) or 0.25)
		local follow = if typeof(d.model) == "Instance" and d.model:IsA("Model") then root(d.model :: Model) else nil
		local center: Vector3 = d.pos
		local bolts: { BasePart } = {}
		local function redraw()
			for _, b in bolts do
				b:Destroy()
			end
			table.clear(bolts)
			if follow and follow.Parent then
				center = follow.Position
			end
			local previous = center + Vector3.new(0, 34, 0)
			for i = 1, 7 do
				local last = i == 7
				local nextPos = center
					+ Vector3.new(if last then 0 else math.random(-25, 25) / 10, 34 - i * 34 / 7, if last then 0 else math.random(-25, 25) / 10)
				table.insert(bolts, line(previous, nextPos, Color3.fromRGB(235, 245, 255), 0.42, duration + 0.2))
				local glow = line(previous, nextPos, Color3.fromRGB(140, 190, 255), 1.1, duration + 0.2)
				glow.Transparency = 0.6
				table.insert(bolts, glow)
				previous = nextPos
			end
		end
		redraw()
		track(duration, function(t)
			if math.floor(t / 0.06) ~= math.floor((t - 1 / 60) / 0.06) then
				redraw()
			end
			return true
		end, function()
			for _, b in bolts do
				b:Destroy()
			end
		end)
	end
	handlers.companyWater = function(d: any)
		local p = line(d.pos, d.pos + d.dir * d.range, Color3.fromRGB(105, 198, 255), 2.2, d.duration)
		p.Transparency = 0.4
		TweenService:Create(p, TweenInfo.new(d.duration), { Transparency = 1 }):Play()
	end
end

function Effects.startVision()
	local player = game:GetService("Players").LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name, gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.DisplayOrder = "SpellVision", true, false, 1
	gui.Parent = player:WaitForChild("PlayerGui")
	local panels: { Frame } = {}
	for _, edge in
		{
			{ 0, 0, 0.48, 1, 0 },
			{ 0.52, 0, 0.48, 1, 180 },
			{ 0, 0, 1, 0.48, 90 },
			{ 0, 0.52, 1, 0.48, 270 },
		}
	do
		local p = Instance.new("Frame")
		p.Name = "SoftVisionEdge"
		p.BorderSizePixel, p.BackgroundTransparency = 0, 0.35
		p.Position = UDim2.fromScale(edge[1], edge[2])
		p.Size = UDim2.fromScale(edge[3], edge[4])
		p.Parent = gui
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = edge[5]
		gradient.Transparency =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(0.4, 0.6), NumberSequenceKeypoint.new(1, 1) })
		gradient.Parent = p
		table.insert(panels, p)
	end
	RunService.RenderStepped:Connect(function()
		local character = player.Character
		local sight = character and character:GetAttribute("TrueSight")
		local blind = not sight and character and character:GetAttribute("Blinded")
		local dark = not sight and character and character:GetAttribute("Darkened")
		gui.Enabled = blind == true or dark == true
		if gui.Enabled then
			for _, p in panels do
				p.BackgroundColor3 = if blind then Color3.fromRGB(245, 248, 255) else Color3.fromRGB(12, 8, 22)
			end
		end
	end)
end

function Effects.startAilments()
	local Shared = game:GetService("ReplicatedStorage").Shared
	local Locale = require(Shared.Locale)
	local Stealth = require(script.Parent.StealthView)
	local labels: { [Model]: BillboardGui } = {}
	local nextUpdate = 0
	RunService.RenderStepped:Connect(function()
		if os.clock() < nextUpdate then
			return
		end
		nextUpdate = os.clock() + 0.2
		for model, gui in labels do
			local ok, parent = pcall(function()
				return model.Parent
			end)
			local human = if ok and parent then model:FindFirstChildOfClass("Humanoid") else nil
			if not human or human.Health <= 0 or not model:GetAttribute("Poisoned") then
				gui:Destroy()
				labels[model] = nil
			else
				gui.Enabled = Stealth.visible(model)
			end
		end
		for _, model in workspace:GetChildren() do
			if model:IsA("Model") and model:GetAttribute("Combatant") and model:GetAttribute("Poisoned") and not labels[model] then
				local body = model:FindFirstChild("HumanoidRootPart") :: BasePart?
				local human = model:FindFirstChildOfClass("Humanoid")
				if not body or not human or human.Health <= 0 then
					continue
				end
				local gui = Instance.new("BillboardGui")
				gui.Name, gui.Adornee, gui.Size, gui.StudsOffset = "PoisonIndicator", body, UDim2.fromOffset(80, 28), Vector3.new(0, 3.5, 0)
				gui.MaxDistance, gui.AlwaysOnTop, gui.Enabled = 70, false, Stealth.visible(model)
				local text = Instance.new("TextLabel")
				text.BackgroundTransparency, text.Size, text.TextSize = 1, UDim2.fromScale(1, 1), 22
				text.Text, text.TextColor3, text.TextStrokeTransparency = Locale.t("effect.poison"), Color3.fromRGB(140, 235, 100), 0.2
				text.Parent = gui
				gui.Parent = workspace:FindFirstChild("LocalFx") or workspace
				labels[model] = gui
			end
		end
	end)
end
return Effects
