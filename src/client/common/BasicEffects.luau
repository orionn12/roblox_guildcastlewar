--!strict
-- 設置物の発見は見る人ごとに保持。サーバーの命中判定には使わない。
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local SkillLooks = require(script.Parent.SkillLooks)
local player = Players.LocalPlayer
local E = {}
function E.install(handlers: any, make: any)
	handlers.basicShadowPin = function(d: any)
		local body = d.target and d.target:FindFirstChild("HumanoidRootPart")
		if not body then
			return
		end
		local pos = body.Position - Vector3.new(0, 2.7, 0)
		local shadow = make({
			Name = "PinnedShadow",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3.5, 0.06, 2.5),
			Position = pos,
			Color = Color3.fromRGB(28, 22, 35),
			Transparency = 0.35,
		}, 1)
		local pin = make({
			Name = "ShadowPinNeedle",
			Size = Vector3.new(0.16, 3, 0.16),
			CFrame = CFrame.new(pos + Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, 0, 0.3),
			Color = Color3.fromRGB(142, 114, 172),
			Material = Enum.Material.Metal,
		}, 1)
		TweenService:Create(pin, TweenInfo.new(0.8), { Transparency = 1 }):Play()
		TweenService:Create(shadow, TweenInfo.new(0.8), { Transparency = 1 }):Play()
	end
	handlers.basicPoisonImpact = function(d: any)
		local pos = d.pos - Vector3.new(0, 2.6, 0)
		for i = 1, 16 do
			local a = i * math.pi / 8
			local dir = Vector3.new(math.cos(a), 0, math.sin(a))
			local wave = make({
				Name = "PoisonShockwave",
				Size = Vector3.new(0.18, 0.15, 3),
				CFrame = CFrame.lookAt(pos + dir * 2, pos + dir * 3),
				Color = Color3.fromRGB(139, 187, 91),
				Transparency = 0.25,
			}, 0.85)
			TweenService:Create(
				wave,
				TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CFrame = CFrame.lookAt(pos + dir * 14, pos + dir * 15), Transparency = 1 }
			):Play()
		end
	end
	local links: { [Model]: (() -> ())? } = setmetatable({}, { __mode = "k" }) :: any
	local previousClear = handlers.companyClear
	handlers.companyClear = function()
		for _, stop in table.clone(links) do
			if stop then
				stop()
			end
		end
		if previousClear then
			previousClear()
		end
	end
	handlers.basicShadowLink = function(d: any)
		local prior = links[d.model]
		if prior then
			prior()
		end
		local line = make(
			{ Name = "ShadowBinding", Size = Vector3.new(0.25, 0.12, 1), Color = Color3.fromRGB(60, 30, 95), Material = Enum.Material.Neon, Transparency = 0.2 },
			180
		)
		local connection: RBXScriptConnection?
		local function stop()
			if connection then
				connection:Disconnect()
				connection = nil
			end
			line:Destroy()
			links[d.model] = nil
		end
		links[d.model] = stop
		connection = RunService.RenderStepped:Connect(function()
			local ok, a, b = pcall(function()
				return d.model:FindFirstChild("HumanoidRootPart"), d.target:FindFirstChild("HumanoidRootPart")
			end)
			if not ok or not a or not b or not a.Parent or not b.Parent or not d.model:GetAttribute("ShadowActive") then
				stop()
				return
			end
			local from, to = a.Position - Vector3.new(0, 2.8, 0), b.Position - Vector3.new(0, 2.8, 0)
			local delta = to - from
			if delta.Magnitude > 45 then
				stop()
				return
			end
			if delta.Magnitude > 0.01 then
				line.Size = Vector3.new(0.25, 0.12, delta.Magnitude)
				line.CFrame = CFrame.lookAt((from + to) / 2, to)
			end
		end)
	end
	local revealed: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local function guild(): any
		return player:GetAttribute("GuildId")
	end
	local function onScreen(pos: Vector3): boolean
		local camera = workspace.CurrentCamera
		if not camera then
			return false
		end
		local p, inside = camera:WorldToViewportPoint(pos)
		return inside and p.Z > 0
	end
	-- 罠ごとの見た目（2026-10-20 会社：全部同じで区別がつかない）。形を罠ごとに変え、まわりを光で囲む（味方は青・敵は赤）
	local function piece(parent: BasePart, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?)
		local made = Instance.new("Part")
		made.Name, made.Size, made.CFrame, made.Color, made.Material = name, size, cf, color, material
		made.Anchored, made.CanCollide, made.CanQuery, made.CanTouch, made.CastShadow = true, false, false, false, false
		if shape then
			made.Shape = shape
		end
		made.Parent = parent
		return made
	end
	local function decorate(p: BasePart)
		if p:GetAttribute("TrapLook") then
			return
		end
		local id = p:GetAttribute("WeaponId")
		if typeof(id) ~= "string" then
			return
		end
		p:SetAttribute("TrapLook", id)
		local top = p.CFrame * CFrame.new(0, p.Size.Y / 2, 0)
		local steel, dark = Color3.fromRGB(190, 195, 205), Color3.fromRGB(40, 40, 46)
		if id == "tool_trap" then
			-- トラばさみ：向かい合う2つの歯の列
			for side = -1, 1, 2 do
				piece(p, "TrapJaw", Vector3.new(2.6, 0.25, 0.25), top * CFrame.new(0, 0.15, side * 0.9), steel, Enum.Material.Metal)
				for i = -2, 2 do
					piece(
						p,
						"TrapTooth",
						Vector3.new(0.22, 0.6, 0.22),
						top * CFrame.new(i * 0.55, 0.45, side * 0.8) * CFrame.Angles(side * 0.5, 0, 0),
						steel,
						Enum.Material.Metal
					)
				end
			end
			piece(p, "TrapSpring", Vector3.new(0.5, 0.5, 0.5), top * CFrame.new(0, 0.2, 0), dark, Enum.Material.Metal, Enum.PartType.Ball)
		elseif id == "trap_ice" then
			-- 氷の罠：とがった氷の結晶
			for i = 1, 5 do
				local a = i * math.pi * 2 / 5
				piece(
					p,
					"TrapIce",
					Vector3.new(0.5, 1.4 - (i % 2) * 0.4, 0.5),
					top * CFrame.new(math.cos(a) * 0.7, 0.55, math.sin(a) * 0.7) * CFrame.Angles(math.cos(a) * 0.4, 0, math.sin(a) * 0.4),
					Color3.fromRGB(170, 225, 255),
					Enum.Material.Ice
				)
			end
			piece(p, "TrapIceCore", Vector3.new(0.7, 1.8, 0.7), top * CFrame.new(0, 0.8, 0), Color3.fromRGB(200, 240, 255), Enum.Material.Glass)
		elseif id == "trap_blast" then
			-- ブラストトラップ：導火線の付いた爆弾
			piece(p, "TrapBomb", Vector3.one * 1.5, top * CFrame.new(0, 0.7, 0), dark, Enum.Material.Metal, Enum.PartType.Ball)
			piece(
				p,
				"TrapFuse",
				Vector3.new(0.15, 0.7, 0.15),
				top * CFrame.new(0.35, 1.55, 0) * CFrame.Angles(0, 0, -0.5),
				Color3.fromRGB(150, 110, 70),
				Enum.Material.Fabric
			)
			piece(p, "TrapSpark", Vector3.one * 0.3, top * CFrame.new(0.55, 1.85, 0), Color3.fromRGB(255, 180, 60), Enum.Material.Neon, Enum.PartType.Ball)
		end
		-- まわりを囲む光の輪
		for i = 0, 15 do
			local a = i * math.pi * 2 / 16
			piece(
				p,
				"TrapGlow",
				Vector3.new(0.18, 0.12, 2.1 * math.pi * 2 / 16 + 0.1),
				top * CFrame.new(math.cos(a) * 2.1, 0.08, math.sin(a) * 2.1) * CFrame.Angles(0, -a, 0),
				Color3.new(1, 1, 1),
				Enum.Material.Neon
			)
		end
		local light = Instance.new("PointLight")
		light.Name, light.Range, light.Brightness, light.Shadows = "TrapLight", 7, 0.8, false
		light.Parent = p
	end
	local function show(p: BasePart)
		local friendly = p:GetAttribute("GuildId") == guild()
		local seen = friendly or revealed[p] == true
		decorate(p)
		local side = if friendly then Color3.fromRGB(85, 165, 255) else Color3.fromRGB(235, 70, 65)
		p.Transparency = if seen then 0.2 else 1
		p.Color = if p:GetAttribute("TrapLook") then Color3.fromRGB(60, 58, 56) else side
		for _, d in p:GetDescendants() do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = if seen then 0 else 1
				if d.Name == "TrapGlow" then
					d.Color = side
				end
			elseif d:IsA("PointLight") then
				d.Color, d.Enabled = side, seen
			end
		end
	end
	handlers.basicTrapReveal = function(d: any)
		local p = d.part
		if p and p.Parent and not d.master and onScreen(d.pos) then
			revealed[p] = true
			show(p)
		end
		-- 作動の音は、その罠が見えている人にだけ（味方の罠か、いま見えた罠）
		if p and p.Parent and (p:GetAttribute("GuildId") == guild() or revealed[p]) then
			SkillLooks.trapTriggered(d.pos)
		end
	end
	handlers.basicLine = function(d: any)
		local delta = d.to - d.from
		if delta.Magnitude < 0.01 then
			return
		end
		local line = make({
			Name = "GroundSlash",
			Size = Vector3.new(d.width or 0.3, 0.35, delta.Magnitude),
			CFrame = CFrame.lookAt((d.from + d.to) / 2, d.to),
			Color = if d.kind == "earth_split" then Color3.fromRGB(235, 173, 83) else Color3.fromRGB(195, 255, 230),
			Material = Enum.Material.Neon,
		}, 0.4)
		TweenService:Create(line, TweenInfo.new(0.4), { Transparency = 1, Size = line.Size + Vector3.new(2, 0.1, 0) }):Play()
	end
	handlers.basicEvade = function(d: any)
		local body = d.model and d.model:FindFirstChild("HumanoidRootPart")
		if not body then
			return
		end
		for i = 1, 3 do
			make({
				Name = "EvasionAfterimage",
				CFrame = body.CFrame * CFrame.new(i * 0.5, 0, 0),
				Size = Vector3.new(2, 4, 1),
				Color = Color3.fromRGB(170, 218, 245),
				Transparency = 0.65,
			}, 0.25)
		end
	end
	handlers.basicIntimidate = function(d: any)
		local wave = make({
			Name = "Intimidation",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(1, 1, 1),
			CFrame = CFrame.new(d.pos),
			Color = Color3.fromRGB(220, 35, 55),
			Transparency = 0.4,
			Material = Enum.Material.Neon,
		}, 0.6)
		TweenService:Create(wave, TweenInfo.new(0.6), { Size = Vector3.new(d.radius * 2, 2, d.radius * 2), Transparency = 1 }):Play()
	end
	handlers.basicDarkField = function(d: any)
		-- 敵には領域そのものを表示しない。視界制限は複製された状態で制御。
		if d.guild ~= guild() then
			return
		end
		local disk = make({
			Name = "AlliedShadowField",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.1, d.radius * 2, d.radius * 2),
			CFrame = CFrame.new(d.pos - Vector3.new(0, 2.8, 0)) * CFrame.Angles(0, 0, math.pi / 2),
			Color = Color3.fromRGB(55, 35, 95),
			Material = Enum.Material.Neon,
			Transparency = 0.5,
		}, d.duration)
		TweenService:Create(disk, TweenInfo.new(d.duration), { Transparency = 1 }):Play()
		local connection: RBXScriptConnection? = nil
		connection = RunService.Heartbeat:Connect(function()
			if not disk.Parent or (d.model and (not d.model.Parent or d.model:GetAttribute("DarkFieldUntil") == 0)) then
				disk:Destroy()
				if connection then
					connection:Disconnect()
				end
			end
		end)
	end
	local nextAt = 0
	local poses: { [Instance]: any } = setmetatable({}, { __mode = "k" }) :: any
	RunService.PreSimulation:Connect(function()
		for joint, pose in poses do
			local ok, parent = pcall(function()
				return joint.Parent
			end)
			if not ok or not parent then
				poses[joint] = nil
				continue
			end
			local motor = joint :: any
			local current = motor.Transform
			local owns = pose.output and current:FuzzyEq(pose.output, 0.00001)
			local base = if owns and pose.base then pose.base else current
			if
				not pose.model.Parent
				or pose.model:GetAttribute("RunningShot")
				or (pose.model:GetAttribute("BowDrawUntil") or 0) <= workspace:GetServerTimeNow()
			then
				if owns then
					motor.Transform = base
				end
				poses[joint] = nil
			else
				motor.Transform = base * CFrame.Angles(math.rad(-75), 0, pose.side)
				pose.base, pose.output = base, motor.Transform
			end
		end
	end)

	RunService.RenderStepped:Connect(function()
		if os.clock() < nextAt then
			return
		end
		nextAt = os.clock() + 0.1
		for _, model in workspace:GetChildren() do
			if
				model:IsA("Model")
				and model:GetAttribute("Combatant")
				and not model:GetAttribute("RunningShot")
				and (model:GetAttribute("BowDrawUntil") or 0) > workspace:GetServerTimeNow()
			then
				for _, joint in model:GetDescendants() do
					if (joint:IsA("Motor6D") or joint:IsA("AnimationConstraint")) and string.find(joint.Name, "Shoulder") then
						if not poses[joint] then
							poses[joint] = { model = model, side = if string.find(joint.Name, "Right") then math.rad(-25) else math.rad(25) }
						end
					end
				end
			end
		end
		for _, p in CollectionService:GetTagged("Placeable") do
			if p:IsA("BasePart") and p:GetAttribute("Kind") == "trap" then
				show(p)
			end
		end
	end)
end
return E
