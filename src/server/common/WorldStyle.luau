--!strict
-- Shared photogrammetric stone palette. Decorative materials never change collision or combat.
local Style = {}
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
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
		if not p:IsA("BasePart") or p:IsA("MeshPart") or p.Transparency > 0.5 or p:GetAttribute("PreserveAssetAppearance") == true then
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
		if not interior and material == Enum.Material.Slate and (p.Name:find("Roof") or p.Name == "CastleSpire") then
			continue
		end
		if
			(railings and p:IsDescendantOf(railings))
			or (
				interior
				and (material == Enum.Material.Cobblestone or material == Enum.Material.Slate or material == Enum.Material.Sandstone or material == Enum.Material.Marble)
				and p.Name ~= "HearthOpening"
			)
		then
			p.Material, p.MaterialVariant, p.Color = Enum.Material.Slate, "CastleFlagstone", Color3.fromRGB(225, 225, 222)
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
	require(script.Parent.GardenArt).finish(root)
end
function Style.fountain(parent: Instance, pos: Vector3)
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("ArtAssets")
	local template = assets and assets:FindFirstChild("MedievalFountain")
	if not template or not template:IsA("Model") then
		return
	end
	local model = template:Clone()
	model.Name = "CastleFountain"
	model:PivotTo(CFrame.new(pos))
	-- 素材のピボットは底面ではなく中央。水盤が床下へ埋まらないよう底面を合わせる。
	local bounds, size = model:GetBoundingBox()
	local elevation = pos.Y - (bounds.Position.Y - size.Y / 2)
	model.Parent = parent
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.CFrame += Vector3.new(0, elevation, 0)
			p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
			p:SetAttribute("PreserveAssetAppearance", true)
			if p.Transparency > 0.3 and p.Size.X > 10 then
				if p:IsA("UnionOperation") then
					p.UsePartColor = true
				end
				require(script.Parent.CastleWater).decorate(p)
				p.Transparency, p.Reflectance = Config.Presentation.Fountain.Transparency, Config.Presentation.Fountain.Reflectance
				for _, texture in p:GetChildren() do
					if texture:IsA("Texture") then
						local collection = game:GetService("CollectionService")
						collection:RemoveTag(texture, "CastleWaterRipple")
						collection:AddTag(texture, "FountainSurfaceFlow")
					end
				end
				require(script.Parent.EnvironmentalAudio).water(p, 6)
			end
		end
	end
	-- 同じ無料素材の花びらを再利用し、利用拒否された2か所を埋める。
	local petals = {}
	for _, item in template:GetDescendants() do
		if item:IsA("Part") and item.Name == "Flower" and item.Size.X < 1.1 then
			for _, sibling in item.Parent:GetChildren() do
				if sibling:IsA("Part") and sibling.Name == "Flower" then
					table.insert(petals, sibling)
				end
			end
			break
		end
	end
	for index, center in { Vector3.new(2.035, 2.81, -0.189), Vector3.new(-0.45, 2.574, 1.907) } do
		local flower = Instance.new("Model")
		flower.Name, flower.Parent = "RestoredFlower" .. index, model
		flower:SetAttribute("SourceAssetId", "1666042982")
		local firstPetal = petals[1]
		local firstCFrame = firstPetal.CFrame
		local basePos = firstCFrame.Position
		for _, petal in petals do
			local copy = petal:Clone()
			copy.Size = petal.Size * 0.75
			local petalCFrame = petal.CFrame
			local offset = petalCFrame.Position - basePos
			copy.CFrame = CFrame.new(pos + center + offset * 0.75) * petalCFrame.Rotation
			copy.Color = Color3.fromRGB(207, 157, 192)
			copy.Anchored, copy.CanCollide, copy.CanQuery, copy.CanTouch = true, false, false, false
			copy:SetAttribute("PreserveAssetAppearance", true)
			for _, mesh in copy:GetChildren() do
				if mesh:IsA("SpecialMesh") then
					mesh.Scale, mesh.Offset = mesh.Scale * 0.75, mesh.Offset * 0.75
				end
			end
			copy.Parent = flower
		end
	end
	-- A floor-to-wall collider prevents walking/jumping onto the basin.
	local collider = Instance.new("Part")
	collider.Name = "FountainCollider"
	local diameter = math.min(size.X, size.Z) * 0.84
	local wallHeight = math.max(24, size.Y + 10)
	collider.Shape = Enum.PartType.Cylinder
	collider.Size = Vector3.new(wallHeight, diameter, diameter)
	collider.CFrame = CFrame.new(bounds.Position.X, pos.Y + wallHeight / 2, bounds.Position.Z) * CFrame.Angles(0, 0, math.pi / 2)
	collider.Anchored, collider.CanCollide, collider.CanQuery, collider.CanTouch = true, true, false, false
	collider.Transparency, collider.CastShadow = 1, false
	collider.Parent = model
	game:GetService("CollectionService"):AddTag(model, "FlowingFountain")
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
