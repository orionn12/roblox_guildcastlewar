--!strict
-- Shared photogrammetric stone palette. Decorative materials never change collision or combat.
local Style = {}
function Style.roomLight(parent: Instance, width: number, depth: number, height: number)
	local p = Instance.new("Part")
	p.Name, p.Anchored, p.Transparency = "InteriorLightSource", true, 1
	p.Size, p.CFrame = Vector3.new(width, 0.1, depth), CFrame.new(0, height + 2, 0)
	p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = false, false, false, false
	p.Parent = parent
	local light = Instance.new("SurfaceLight")
	light.Face, light.Color, light.Brightness = Enum.NormalId.Bottom, Color3.fromRGB(255, 242, 218), 0.75
	light.Range, light.Angle, light.Shadows = height + 24, 140, false
	light.Parent = p
end
function Style.prop(parent: Instance, name: string, cf: CFrame, scale: number): Model?
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("ArtAssets")
	local furniture = assets and assets:FindFirstChild("CastleFurniture")
	local detailed = assets and assets:FindFirstChild("CastleFurnitureDetailed")
	local alias = if name == "RoundChest" then "Chest" elseif name == "WIdeSeat" then "Bench" else name
	local template = (detailed and detailed:FindFirstChild(alias)) or (furniture and furniture:FindFirstChild(name))
	if not template or not template:IsA("Model") then
		return nil
	end
	local model = template:Clone()
	model:ScaleTo(scale)
	model:PivotTo(cf)
	model.Parent = parent
	return model
end
function Style.tree(parent: Instance, pos: Vector3, scale: number): boolean
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("ArtAssets")
	local nature = assets and assets:FindFirstChild("CastleNature")
	local index = math.floor(math.abs(pos.X * 3 + pos.Z * 7)) % 3 + 1
	local template = nature and nature:FindFirstChild("Pine" .. index)
	if not template or not template:IsA("Model") then
		return false
	end
	local model = template:Clone()
	model.Name = "CastlePine"
	model:ScaleTo(math.max(0.2, scale * 0.65))
	model:PivotTo(CFrame.new(pos) * CFrame.Angles(0, index * 1.7, 0))
	model.Parent = parent
	return true
end
function Style.install()
	local art = game:GetService("ReplicatedStorage"):FindFirstChild("ArtAssets")
	local materials = art and art:FindFirstChild("CastleMaterials")
	if not materials then
		return
	end
	pcall(function()
		local service = game:GetService("MaterialService")
		for _, material in materials:GetChildren() do
			if material:IsA("MaterialVariant") and not service:FindFirstChild(material.Name) then
				material:Clone().Parent = service
			end
		end
	end)
end
function Style.apply(root: Instance)
	Style.install()
	for _, p in root:GetDescendants() do
		if not p:IsA("BasePart") or p:IsA("MeshPart") or p.Transparency > 0.5 then
			continue
		end
		local material = p.Material
		if p.Name == "HearthOpening" then
			continue
		end
		local paving = p.Name:sub(1, 6) == "Floor_" or p.Name == "CastleFloor" or p.Name == "RoomFloor" or p.Name == "StartFloor" or p.Name == "WornPaving"
		if material == Enum.Material.Slate and (p.Name:find("Roof") or p.Name == "CastleSpire") then
			continue
		end
		if not paving and (material == Enum.Material.Cobblestone or material == Enum.Material.Brick or material == Enum.Material.Rock) then
			p.Material = Enum.Material.Cobblestone
			p.MaterialVariant = "CastleLimestone"
			p.Color = Color3.fromRGB(226, 220, 208)
		elseif paving or material == Enum.Material.Slate or material == Enum.Material.Marble or material == Enum.Material.Sandstone then
			local dark = (p.Color.R + p.Color.G + p.Color.B) / 3 < 0.25
			p.Material = Enum.Material.Slate
			p.MaterialVariant = "CastleFlagstone"
			p.Color = if dark then Color3.fromRGB(145, 152, 163) else Color3.fromRGB(218, 210, 194)
		elseif material == Enum.Material.Wood or material == Enum.Material.WoodPlanks then
			p.Material = Enum.Material.Wood
			p.MaterialVariant = "CastleWalnut"
			p.Color = Color3.fromRGB(216, 204, 181)
		end
	end
end
function Style.battle(root: Instance)
	local floors = root:FindFirstChild("Floors")
	if not floors then
		return
	end
	local count = 0
	for _, floor in floors:GetChildren() do
		if floor:IsA("BasePart") and floor.Name:sub(1, 6) == "Floor_" then
			count += 1
			if count % 8 == 0 and count <= 96 then
				Style.prop(root, "RoundChest", floor.CFrame * CFrame.new(floor.Size.X / 2 - 3, floor.Size.Y / 2, -floor.Size.Z / 2 + 3), 0.8)
			end
		end
	end
end
return Style
