--!strict
-- Selected 2026-11-26: Gachi 03 and hands/boots 02. Cache the checked rig,
-- never a live combatant; failed catalog loads keep the handmade appearance.
local Players = game:GetService("Players")
local Armor = {}
local template: Model? = nil
local loading = false
local retryAt = 0
local STEEL = Color3.fromRGB(161, 166, 174)
local TRIM = Color3.fromRGB(96, 105, 116)

local function plate(model: Model, body: BasePart, name: string, size: Vector3, offset: CFrame, color: Color3, fitted: boolean)
	local part: BasePart
	if fitted and body:IsA("MeshPart") then
		part = body:Clone()
		part:ClearAllChildren()
		local mesh = part :: MeshPart
		mesh.TextureID = ""
	else
		part = Instance.new("Part")
	end
	part.Name, part.Size, part.CFrame = name, size, body.CFrame * offset
	part.Color, part.Material, part.Reflectance = color, Enum.Material.Metal, 0.15
	part.CanCollide, part.CanQuery, part.CanTouch, part.Massless = false, false, false, true
	part.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1, weld.Parent = body, part, part
end

local function finish(model: Model)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.AutomaticScalingEnabled = false
	for _, accessory in humanoid:GetAccessories() do
		for _, part in accessory:GetDescendants() do
			if part:IsA("BasePart") then
				part.CanCollide, part.CanTouch, part.CanQuery, part.Massless = false, false, false, true
			end
		end
	end
	for _, side in { "Left", "Right" } do
		local shin = model:FindFirstChild(side .. "LowerLeg") :: BasePart
		local foot = model:FindFirstChild(side .. "Foot") :: BasePart
		local hand = model:FindFirstChild(side .. "Hand") :: BasePart
		local sz = shin.Size
		plate(model, shin, "SoldierGreave", sz * Vector3.new(1.08, 1.02, 1.08), CFrame.new(), STEEL, true)
		plate(model, foot, "SoldierSabatons", foot.Size * Vector3.new(1.10, 1.06, 1.10), CFrame.new(0, 0, -0.02), STEEL, true)
		plate(model, hand, "SoldierGauntlet", hand.Size * Vector3.new(1.10, 1.08, 1.12), CFrame.new(), STEEL, true)
		for k = 1, 3 do
			plate(
				model,
				shin,
				"SoldierGreaveBand",
				Vector3.new(sz.X * 1.16, sz.Y * 0.12, 0.10),
				CFrame.new(0, sz.Y * (0.45 - k * 0.25), -sz.Z * 0.58),
				TRIM,
				false
			)
			plate(
				model,
				foot,
				"SoldierToePlate",
				Vector3.new(foot.Size.X * 1.18, 0.07, foot.Size.Z * 0.20),
				CFrame.new(0, foot.Size.Y * 0.65, foot.Size.Z * (0.35 - k * 0.23)),
				STEEL,
				false
			)
		end
	end
	model:SetAttribute("CatalogArmor", true)
	model:SetAttribute("SoldierArmorSelection", "Gachi03_HandsBoots02")
end

function Armor.attach(model: Model)
	if not model:GetAttribute("CatalogArmor") then
		return
	end
	task.spawn(function()
		for _ = 1, 10 do
			if not model.Parent then
				return
			end
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			if not humanoid then
				return
			end
			local bound = 0
			for _, accessory in humanoid:GetAccessories() do
				local name = accessory.Name:lower()
				if name:find("gauntlet") then
					local side = if name:find("left") then "Left" else "Right"
					local body = model:FindFirstChild(side .. "LowerArm") :: BasePart
					local handle = accessory:FindFirstChild("Handle") :: BasePart?
					local rigid = handle and handle:FindFirstChildWhichIsA("RigidConstraint")
					if rigid and rigid.Attachment0 and handle then
						local attachment = body:FindFirstChild("SoldierGauntletAttachment") :: Attachment? or Instance.new("Attachment")
						attachment.Name = "SoldierGauntletAttachment"
						attachment.CFrame = body.CFrame:ToObjectSpace(handle.CFrame * rigid.Attachment0.CFrame)
						attachment.Parent = body
						rigid.Attachment1 = attachment
						bound += 1
					elseif handle then
						local weld = handle:FindFirstChildWhichIsA("Weld")
						if weld then
							weld.Part1, weld.C1 = body, body.CFrame:ToObjectSpace(handle.CFrame * weld.C0)
							bound += 1
						end
					end
				end
			end
			if bound == 2 then
				return
			end
			task.wait(0.1)
		end
	end)
end

local function catalog(): Model
	local description = Instance.new("HumanoidDescription")
	description.Face, description.Torso = 86487700, 86500008
	description.RightArm, description.LeftArm = 86500036, 86500054
	description.LeftLeg, description.RightLeg = 86500064, 86500078
	description.WidthScale, description.DepthScale, description.HeightScale, description.HeadScale = 0.78, 0.78, 1, 0.88
	description.HatAccessory = "98439774961166"
	description.FrontAccessory = "99118021605827"
	description.ShouldersAccessory = "120725946888755,136398766593180,134965256466351,119142947961927"
	description.WaistAccessory = "135996364596261"
	local model = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	description:Destroy()
	local ok, err = pcall(function()
		local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
		assert(humanoid and #humanoid:GetAccessories() == 7, "incomplete soldier catalog rig")
		for _, accessory in humanoid:GetAccessories() do
			local handle = accessory:FindFirstChild("Handle")
			assert(handle and handle:IsA("BasePart"), "missing armor handle")
			local mesh = handle:FindFirstChildWhichIsA("SpecialMesh")
			assert((handle:IsA("MeshPart") and handle.MeshId ~= "") or (mesh and mesh.MeshId ~= ""), "missing armor mesh")
		end
		for _, part in model:GetDescendants() do
			if part:IsA("LuaSourceContainer") then
				part:Destroy()
			end
		end
		finish(model)
	end)
	if not ok then
		model:Destroy()
		error(tostring(err))
	end
	return model
end

function Armor.create(): Model
	if template then
		return template:Clone()
	end
	if not loading and os.clock() >= retryAt then
		loading = true
		task.spawn(function()
			local ok, result = pcall(catalog)
			if ok then
				template = result :: Model
			else
				retryAt = os.clock() + 60
				warn("[SoldierArmor] catalog unavailable; using handmade armor:", result)
			end
			loading = false
		end)
		-- Only the first request waits. Other spawns can use the fallback while
		-- the catalog finishes in the background; one slow asset cannot stop a match.
		local deadline = os.clock() + 8
		while loading and os.clock() < deadline do
			task.wait(0.05)
		end
		if template then
			return template:Clone()
		end
	end
	local description = Instance.new("HumanoidDescription")
	description.WidthScale, description.DepthScale, description.HeadScale = 0.75, 0.8, 0.9
	local model = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	description:Destroy()
	return model
end

return Armor
