--!strict
-- Human-shaped guards: an open face, cloth underlayer and visible steel armour.
local Appearance = {}
local SKIN = Color3.fromRGB(226, 181, 143)
local CLOTH = Color3.fromRGB(62, 83, 112)
local STEEL = Color3.fromRGB(187, 199, 211)
local DARK = Color3.fromRGB(52, 61, 76)

local function attach(model: Model, body: BasePart, name: string, size: Vector3, offset: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame = name, size, body.CFrame * offset
	p.Color, p.Material = color, Enum.Material.Metal
	p.Reflectance = 0.24
	p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, true
	p.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1, weld.Parent = body, p, p
	return p
end

function Appearance.apply(model: Model, teamColor: Color3?, icon: string?, image: number?)
	model:SetAttribute("Soldier", true)
	local torso = model:FindFirstChild("UpperTorso")
	local colors = (model:FindFirstChildOfClass("BodyColors") :: BodyColors?) or Instance.new("BodyColors")
	colors.HeadColor3, colors.LeftArmColor3, colors.RightArmColor3 = SKIN, SKIN, SKIN
	colors.TorsoColor3, colors.LeftLegColor3, colors.RightLegColor3 = CLOTH, CLOTH, CLOTH
	colors.Parent = model
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" and not p.Name:match("^Soldier") then
			p.Transparency = 0
			p.Material = Enum.Material.SmoothPlastic
			p.Color = if p.Name == "Head" or p.Name:find("Hand") ~= nil or p.Name:find("Arm") ~= nil then SKIN else CLOTH
		end
	end
	if not model:GetAttribute("CatalogArmor") then
		if torso and torso:IsA("BasePart") then
			local breastplate = attach(
				model,
				torso,
				"GuardBreastplate",
				Vector3.new(torso.Size.X + 0.12, torso.Size.Y * 0.9, 0.3),
				CFrame.new(0, 0, -torso.Size.Z / 2 - 0.08),
				STEEL
			)
			breastplate.Shape = Enum.PartType.Ball
			attach(model, torso, "GuardBackplate", Vector3.new(torso.Size.X + 0.12, torso.Size.Y * 0.9, 0.16), CFrame.new(0, 0, torso.Size.Z / 2 + 0.06), DARK)
		end
		for _, side in { "Left", "Right" } do
			local arm = model:FindFirstChild(side .. "UpperArm")
			if arm and arm:IsA("BasePart") then
				local shoulder = attach(
					model,
					arm,
					"GuardShoulder" .. side,
					Vector3.new(arm.Size.X + 0.22, arm.Size.Y * 0.45, arm.Size.Z + 0.2),
					CFrame.new(0, arm.Size.Y * 0.3, 0),
					STEEL
				)
				shoulder.Shape = Enum.PartType.Ball
			end
			local forearm = model:FindFirstChild(side .. "LowerArm")
			if forearm and forearm:IsA("BasePart") then
				local gauntlet =
					attach(model, forearm, "GuardGauntlet" .. side, forearm.Size * Vector3.new(1.05, 0.7, 1.05), CFrame.new(0, -forearm.Size.Y * 0.1, 0), STEEL)
				gauntlet.Shape = Enum.PartType.Ball
			end
			local leg = model:FindFirstChild(side .. "LowerLeg")
			if leg and leg:IsA("BasePart") then
				attach(
					model,
					leg,
					"GuardGreave" .. side,
					Vector3.new(leg.Size.X + 0.08, leg.Size.Y * 0.85, 0.16),
					CFrame.new(0, 0, -leg.Size.Z / 2 - 0.04),
					STEEL
				)
			end
		end
		local head = model:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			-- Helmet crown and cheeks leave the eyes and mouth open.
			local crown = attach(
				model,
				head,
				"GuardHelmet",
				Vector3.new(head.Size.X + 0.12, head.Size.Y * 0.75, head.Size.Z + 0.14),
				CFrame.new(0, head.Size.Y * 0.36, 0),
				STEEL
			)
			crown.Shape = Enum.PartType.Ball
			for _, side in { -1, 1 } do
				attach(
					model,
					head,
					"GuardHelmetCheek",
					Vector3.new(0.16, head.Size.Y * 0.6, head.Size.Z * 0.7),
					CFrame.new(side * (head.Size.X / 2 + 0.04), -0.02, 0.08),
					DARK
				)
				local eye = attach(
					model,
					head,
					"GuardEye",
					Vector3.new(0.09, 0.12, 0.035),
					CFrame.new(side * 0.17, 0.02, -head.Size.Z / 2 - 0.025),
					Color3.fromRGB(33, 29, 27)
				)
				eye.Material = Enum.Material.SmoothPlastic
			end
			local mouth =
				attach(model, head, "GuardMouth", Vector3.new(0.2, 0.035, 0.035), CFrame.new(0, -0.2, -head.Size.Z / 2 - 0.025), Color3.fromRGB(107, 65, 52))
			mouth.Material = Enum.Material.SmoothPlastic
		end
	end
	local tint = teamColor or Color3.fromRGB(60, 110, 210)
	local edge = Color3.fromRGB(224, 231, 238)
	local function crest(part: BasePart, face: Enum.NormalId)
		local gui = Instance.new("SurfaceGui")
		gui.Name, gui.Face, gui.CanvasSize, gui.Parent = "SoldierCrest", face, Vector2.new(256, 256 * part.Size.Y / part.Size.X), part
		gui.AlwaysOnTop, gui.LightInfluence = false, 0.4
		gui.MaxDistance = 140
		if image then
			local picture = Instance.new("ImageLabel")
			picture.BackgroundTransparency, picture.Size = 1, UDim2.fromScale(1, 1)
			picture.Image, picture.ScaleType, picture.Parent = "rbxassetid://" .. image, Enum.ScaleType.Fit, gui
			return
		end
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency, label.Size, label.Text = 1, UDim2.fromScale(1, 1), icon or "🛡️"
		label.TextScaled, label.TextColor3, label.Parent = true, edge, gui
	end
	if torso and torso:IsA("BasePart") then
		if not model:GetAttribute("CatalogArmor") then
			local badge = attach(model, torso, "SoldierChestBadge", Vector3.new(0.55, 0.65, 0.04), CFrame.new(0, 0, -torso.Size.Z / 2 - 0.2), tint)
			crest(badge, Enum.NormalId.Front)
		end
		local previous: BasePart = torso
		for index = 1, 4 do
			local cape = Instance.new("Part")
			cape.Name, cape.Size = "SoldierCape" .. index, Vector3.new(torso.Size.X * (1 + index * 0.12), 0.76, 0.08)
			cape.Color, cape.Material = tint, Enum.Material.Fabric
			cape.CanCollide, cape.CanQuery, cape.CanTouch, cape.Massless = false, false, false, true
			cape.CFrame = torso.CFrame * CFrame.new(0, torso.Size.Y * 0.3 - (index - 1) * 0.7, torso.Size.Z / 2 + 0.22 + index * 0.1)
			cape.Parent = model
			local joint = Instance.new("Motor6D")
			joint.Name, joint.Part0, joint.Part1 = "SoldierCapeJoint" .. index, previous, cape
			joint.C0, joint.Parent = previous.CFrame:ToObjectSpace(cape.CFrame), previous
			for _, sign in { -1, 1 } do
				local trim = attach(model, cape, "SoldierCapeTrim", Vector3.new(0.07, 0.76, 0.025), CFrame.new(sign * (cape.Size.X / 2 - 0.04), 0, 0.055), edge)
				trim.Material, trim.Reflectance = Enum.Material.Fabric, 0
			end
			if index == 2 then
				crest(cape, Enum.NormalId.Back)
			end
			if index == 4 then
				local hem = attach(model, cape, "SoldierCapeHem", Vector3.new(cape.Size.X, 0.09, 0.03), CFrame.new(0, -0.33, 0.055), edge)
				hem.Material, hem.Reflectance = Enum.Material.Fabric, 0
			end
			previous = cape
		end
	end
end

return Appearance
