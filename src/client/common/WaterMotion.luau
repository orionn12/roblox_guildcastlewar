--!strict
local Run = game:GetService("RunService")
local Collection = game:GetService("CollectionService")
local Settings = require(script.Parent.ClientSettings)
local Motion = {}
local started = false
function Motion.start()
	if started then
		return
	end
	started = true
	local textures: { [Texture]: boolean } = {}
	local function add(item: Instance)
		if item:IsA("Texture") then
			textures[item] = true
		end
	end
	for _, item in Collection:GetTagged("CastleWaterRipple") do
		add(item)
	end
	Collection:GetInstanceAddedSignal("CastleWaterRipple"):Connect(add)
	Collection:GetInstanceRemovedSignal("CastleWaterRipple"):Connect(function(item)
		textures[item :: Texture] = nil
	end)
	local elapsed, ticked = 0, 0
	Run.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed - ticked < 0.1 or not Settings.get().postEffects then
			return
		end
		ticked = elapsed
		local frame = math.floor(elapsed * 10) % 25 + 1
		for texture in textures do
			if not texture.Parent then
				textures[texture] = nil
				continue
			end
			texture.Texture = string.format("rbxasset://textures/water/normal_%02d.dds", frame)
			local direction = if texture.Name == "WaterRipples1" then 1 else -0.65
			texture.OffsetStudsU = elapsed * 0.6 * direction % texture.StudsPerTileU
			texture.OffsetStudsV = elapsed * 0.25 * direction % texture.StudsPerTileV
		end
	end)
end
return Motion
