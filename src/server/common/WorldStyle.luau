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
	if alias == "Table" or alias == "Cabinet" or alias == "Chest" then
		local boxCF, boxSize = model:GetBoundingBox()
		local collision = Instance.new("Part")
		collision.Name, collision.Anchored, collision.Transparency = "FurnitureCollider", true, 1
		collision.Size, collision.CFrame = boxSize, boxCF
		collision.CanCollide, collision.CanQuery, collision.CanTouch = true, true, false
		collision.CastShadow, collision.Parent = false, model
	end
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
	local interior = root:GetAttribute("CastleInterior") or root:GetAttribute("RoomKind") ~= nil
	local railings = root:FindFirstChild("Railings")
	Style.install()
	for _, p in root:GetDescendants() do
		if not p:IsA("BasePart") or p:IsA("MeshPart") or p.Transparency > 0.5 then
			continue
		end
		local material = p.Material
		if p.Name == "HearthOpening" then
			continue
		end
		local masonry = p.Name == "RoomCeiling"
			or p.Name == "RoomCoverJoin"
			or p.Name == "RoomDivider"
			or p.Name == "HallMasonry"
			or p.Name == "MasonryCoping"
			or p.Name == "RoomPrivacyWall"
			or p.Name == "RoomWall"
			or p.Name == "StoneSurround"
			or p.Name == "Ground"
		local paving = masonry
			or p.Name:sub(1, 6) == "Floor_"
			or p.Name == "CastleFloor"
			or p.Name == "RoomFloor"
			or p.Name == "StartFloor"
			or p.Name == "WornPaving"
		if material == Enum.Material.Slate and (p.Name:find("Roof") or p.Name == "CastleSpire") then
			continue
		end
		if railings and p:IsDescendantOf(railings) then
			p.Material, p.MaterialVariant, p.Color = Enum.Material.Marble, "", Color3.fromRGB(243, 240, 229)
		elseif
			interior
			and (material == Enum.Material.Cobblestone or material == Enum.Material.Slate or material == Enum.Material.Sandstone or material == Enum.Material.Marble)
			and p.Name ~= "HearthOpening"
		then
			p.Material, p.MaterialVariant, p.Color = Enum.Material.Slate, "CastleFlagstone", Color3.fromRGB(218, 210, 194)
		elseif not paving and (material == Enum.Material.Cobblestone or material == Enum.Material.Brick or material == Enum.Material.Rock) then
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
function Style.fountain(parent: Instance, pos: Vector3)
	local model = Instance.new("Model")
	model.Name, model.Parent = "CastleFountain", parent
	local function stone(name: string, size: Vector3, offset: Vector3): Part
		local p = Instance.new("Part")
		p.Name, p.Size, p.CFrame = name, size, CFrame.new(pos + offset)
		p.Color, p.Material = Color3.fromRGB(206, 202, 183), Enum.Material.Cobblestone
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
		p.Parent = model
		return p
	end
	for i = 0, 11 do
		local a = i * math.pi / 6
		local rim = stone("FountainRim", Vector3.new(1.7, 1.6, 0.7), Vector3.new(math.sin(a) * 3, 0.8, math.cos(a) * 3))
		rim.CFrame *= CFrame.Angles(0, a, 0)
	end
	local water = stone("FountainWater", Vector3.new(0.15, 5.6, 5.6), Vector3.new(0, 0.65, 0))
	water.Shape = Enum.PartType.Cylinder
	water.CFrame *= CFrame.Angles(0, 0, math.pi / 2)
	require(script.Parent.CastleWater).decorate(water)
	local pillar = stone("FountainCore", Vector3.new(1.1, 3.6, 1.1), Vector3.new(0, 1.8, 0))
	pillar.CanCollide = true
	local bowl = stone("FountainBowl", Vector3.new(0.5, 3.4, 3.4), Vector3.new(0, 3.5, 0))
	bowl.Shape = Enum.PartType.Cylinder
	bowl.CFrame *= CFrame.Angles(0, 0, math.pi / 2)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name, emitter.Texture = "FountainSpray", "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromRGB(186, 224, 227))
	emitter.LightEmission, emitter.Rate = 0.5, 100
	emitter.Lifetime, emitter.Speed = NumberRange.new(1, 1.4), NumberRange.new(7, 10)
	emitter.Acceleration, emitter.SpreadAngle = Vector3.new(0, -18, 0), Vector2.new(15, 15)
	emitter.Size = NumberSequence.new(0.24, 0.06)
	emitter.Transparency = NumberSequence.new(0.3, 1)
	local nozzle = Instance.new("Attachment")
	nozzle.Name = "UprightWaterNozzle"
	local spout = stone("FountainSpout", Vector3.new(0.5, 0.3, 0.5), Vector3.new(0, 3.9, 0))
	nozzle.Parent = spout
	emitter.Parent = nozzle
	local top = Instance.new("Attachment")
	top.Name = "JetTop"
	top.CFrame = CFrame.new(0, 2.7, 0)
	top.Parent = spout
	local jet = Instance.new("Beam")
	jet.Name, jet.Attachment0, jet.Attachment1 = "FlowingWaterJet", nozzle, top
	jet.Width0, jet.Width1, jet.FaceCamera = 0.48, 0.2, true
	jet.Color = ColorSequence.new(Color3.fromRGB(180, 232, 245))
	jet.Transparency = NumberSequence.new(0.12, 0.55)
	jet.Texture, jet.TextureSpeed, jet.TextureLength = "rbxasset://textures/particles/smoke_main.dds", 2.5, 1
	jet.LightEmission, jet.Parent = 0.3, spout
	local collision = stone("FountainCollider", Vector3.new(6.5, 7, 6.5), Vector3.new(0, 3.5, 0))
	collision.Transparency, collision.CanCollide, collision.CanQuery, collision.CastShadow = 1, true, true, false
	require(script.Parent.EnvironmentalAudio).water(water, 6)
end
function Style.battle(root: Instance)
	local floors = root:FindFirstChild("Floors")
	if not floors then
		return
	end
	local count = 0
	local props = root:FindFirstChild("Props") or root
	for _, floor in floors:GetChildren() do
		if floor:IsA("BasePart") and floor.Name:sub(1, 6) == "Floor_" then
			count += 1
			if count % 8 == 0 and count <= 96 then
				local pos = floor.Position + Vector3.new(floor.Size.X / 2 - 6, floor.Size.Y / 2, -floor.Size.Z / 2 + 6)
				if
					count % 32 == 0
					and floor:GetAttribute("Feature") ~= "symbol"
					and floor:GetAttribute("Feature") ~= "highground"
					and floor:GetAttribute("Feature") ~= "railed"
				then
					Style.fountain(props, floor.Position + Vector3.new(0, floor.Size.Y / 2, 0))
				else
					Style.prop(props, "RoundChest", CFrame.new(pos), 0.8)
				end
			end
		end
	end
end
return Style
