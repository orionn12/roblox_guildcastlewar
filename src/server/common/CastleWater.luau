--!strict
-- Built-in water normal animation; no imported buoyancy scripts or combat collision.
local Collection = game:GetService("CollectionService")
local Water = {}
function Water.decorate(surface: BasePart)
	surface.Material = Enum.Material.Glass
	surface.Color = Color3.fromRGB(17, 171, 185)
	surface.Transparency, surface.Reflectance = 0.24, 0.24
	surface.CanCollide, surface.CanQuery, surface.CanTouch, surface.CastShadow = false, false, false, false
	for layer = 1, 2 do
		local texture = Instance.new("Texture")
		texture.Name, texture.Face = "WaterRipples" .. layer, Enum.NormalId.Top
		texture.Texture = "rbxasset://textures/water/normal_01.dds"
		texture.StudsPerTileU, texture.StudsPerTileV = 9 + layer * 4, 7 + layer * 3
		texture.Color3 = Color3.fromRGB(197, 255, 249)
		texture.Transparency = if layer == 1 then 0.52 else 0.76
		texture.Parent = surface
		Collection:AddTag(texture, "CastleWaterRipple")
	end
end
return Water
