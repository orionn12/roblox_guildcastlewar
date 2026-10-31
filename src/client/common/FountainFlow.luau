--!strict
-- #357：水面だけを流す。水しぶき・飛ぶ水粒・追加の物理部品は作らない。
local Collection = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Tuning = require(game:GetService("ReplicatedStorage").Shared.Config).Presentation.Fountain
local Flow = {}
local started = false
local textures: { [Texture]: boolean } = {}
function Flow.update(t: number)
	for texture in textures do
		if not texture.Parent then
			textures[texture] = nil
			continue
		end
		local direction = if texture.Name == "WaterRipples1" then 1 else -0.65
		texture.Texture = string.format("rbxasset://textures/water/normal_%02d.dds", math.floor(t * 10) % 25 + 1)
		texture.OffsetStudsU = t * Tuning.FlowSpeed * direction % texture.StudsPerTileU
		texture.OffsetStudsV = t * Tuning.FlowSpeed * 0.4 * direction % texture.StudsPerTileV
	end
end
function Flow.start()
	if started then
		return
	end
	started = true
	local function add(item: Instance)
		if item:IsA("Texture") then
			textures[item] = true
		end
	end
	for _, item in Collection:GetTagged("FountainSurfaceFlow") do
		add(item)
	end
	Collection:GetInstanceAddedSignal("FountainSurfaceFlow"):Connect(add)
	Collection:GetInstanceRemovedSignal("FountainSurfaceFlow"):Connect(function(item)
		textures[item :: Texture] = nil
	end)
	local elapsed, updated = 0, 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed - updated >= Tuning.UpdateInterval then
			updated = elapsed
			Flow.update(elapsed)
		end
	end)
end
return Flow
