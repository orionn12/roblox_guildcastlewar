--!strict
-- Human-shaped guards: an open face, cloth underlayer and visible steel armour.
local Appearance = {}
local SKIN = Color3.fromRGB(226, 181, 143)
local CLOTH = Color3.fromRGB(62, 83, 112)
local STEEL = Color3.fromRGB(159, 170, 183)
local DARK = Color3.fromRGB(52, 61, 76)

local function attach(model: Model, body: BasePart, name: string, size: Vector3, offset: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame = name, size, body.CFrame * offset
	p.Color, p.Material = color, Enum.Material.Metal
	p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, true
	p.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1, weld.Parent = body, p, p
	return p
end

function Appearance.apply(model: Model)
	local colors = (model:FindFirstChildOfClass("BodyColors") :: BodyColors?) or Instance.new("BodyColors")
	colors.HeadColor3, colors.LeftArmColor3, colors.RightArmColor3 = SKIN, SKIN, SKIN
	colors.TorsoColor3, colors.LeftLegColor3, colors.RightLegColor3 = CLOTH, CLOTH, CLOTH
	colors.Parent = model
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" then
			p.Transparency = 0
			p.Material = Enum.Material.SmoothPlastic
			p.Color = if p.Name == "Head" or p.Name:find("Hand") ~= nil or p.Name:find("Arm") ~= nil then SKIN else CLOTH
		end
	end
	local torso = model:FindFirstChild("UpperTorso")
	if torso and torso:IsA("BasePart") then
		attach(model, torso, "GuardBreastplate", Vector3.new(torso.Size.X + 0.12, torso.Size.Y * 0.9, 0.2), CFrame.new(0, 0, -torso.Size.Z / 2 - 0.08), STEEL)
		attach(model, torso, "GuardBackplate", Vector3.new(torso.Size.X + 0.12, torso.Size.Y * 0.9, 0.16), CFrame.new(0, 0, torso.Size.Z / 2 + 0.06), DARK)
	end
	for _, side in { "Left", "Right" } do
		local arm = model:FindFirstChild(side .. "UpperArm")
		if arm and arm:IsA("BasePart") then
			attach(
				model,
				arm,
				"GuardShoulder" .. side,
				Vector3.new(arm.Size.X + 0.22, arm.Size.Y * 0.45, arm.Size.Z + 0.2),
				CFrame.new(0, arm.Size.Y * 0.3, 0),
				STEEL
			)
		end
		local leg = model:FindFirstChild(side .. "LowerLeg")
		if leg and leg:IsA("BasePart") then
			attach(model, leg, "GuardGreave" .. side, Vector3.new(leg.Size.X + 0.08, leg.Size.Y * 0.85, 0.16), CFrame.new(0, 0, -leg.Size.Z / 2 - 0.04), STEEL)
		end
	end
	local head = model:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		-- Helmet crown and cheeks leave the eyes and mouth open.
		attach(model, head, "GuardHelmet", Vector3.new(head.Size.X + 0.22, head.Size.Y * 0.45, head.Size.Z + 0.2), CFrame.new(0, head.Size.Y * 0.42, 0), STEEL)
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

return Appearance
