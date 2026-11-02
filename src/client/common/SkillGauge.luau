--!strict
-- #354：輪の寸法は固定。芯・色の光・柔らかいにじみを重ね、満タンだけ光粒を動かす。
local Gauge = {}
local Tuning = require(game:GetService("ReplicatedStorage").Shared.Config).Presentation.Gauge
local STEPS = 80
local BLUE, RED = Color3.fromRGB(0, 135, 255), Color3.fromRGB(255, 38, 12)
function Gauge.create(parent: GuiObject): any
	local folder = Instance.new("Frame")
	folder.Name, folder.BackgroundTransparency = "CircularGauge", 1
	folder.Size, folder.ZIndex, folder.Parent = UDim2.fromScale(1, 1), 4, parent
	local segments = {}
	for i = 1, STEPS do
		local a = (i - 0.5) / STEPS * math.pi * 2
		local piece = Instance.new("Frame")
		piece.Name, piece.AnchorPoint = "Arc" .. i, Vector2.new(0.5, 0.5)
		piece.Position = UDim2.fromScale(0.5 + math.sin(a) * 0.48, 0.5 - math.cos(a) * 0.48)
		piece.Size, piece.Rotation = UDim2.fromScale(0.042, 0.009), math.deg(a)
		piece.BorderSizePixel, piece.ZIndex, piece.Parent = 0, 5, folder
		local glow = Instance.new("UIStroke")
		glow.Name, glow.Thickness, glow.Parent = "ColoredLight", 1.3, piece
		local bloom = Instance.new("Frame")
		bloom.Name, bloom.Size, bloom.BackgroundTransparency = "Bloom", UDim2.fromScale(1, 1), 1
		bloom.ZIndex, bloom.Parent = 3, piece
		local halo = Instance.new("UIStroke")
		halo.Name, halo.Thickness, halo.Transparency, halo.Parent = "OuterBloom", 5, 1, bloom
		local soft = Instance.new("ImageLabel")
		soft.Name, soft.BackgroundTransparency, soft.AnchorPoint = "SoftLight" .. i, 1, Vector2.new(0.5, 0.5)
		soft.Image, soft.Position = "rbxasset://textures/particles/sparkles_main.dds", piece.Position
		soft.Size, soft.ZIndex, soft.ImageTransparency, soft.Parent = UDim2.fromOffset(Tuning.SoftLightSize, Tuning.SoftLightSize), 2, 1, folder
		segments[i] = { piece = piece, glow = glow, halo = halo, soft = soft }
	end
	local sparks = {}
	for i = 1, 8 do
		local spark = Instance.new("Frame")
		spark.Name, spark.AnchorPoint = "OrbitLight" .. i, Vector2.new(0.5, 0.5)
		spark.Size = if i % 2 == 0 then UDim2.fromScale(0.055, 0.008) else UDim2.fromScale(0.014, 0.014)
		spark.BorderSizePixel, spark.ZIndex, spark.Visible, spark.Parent = 0, 7, false, folder
		local light = Instance.new("UIStroke")
		light.Thickness, light.Transparency, light.Parent = 2, 0.35, spark
		sparks[i] = { part = spark, light = light }
	end
	return { root = folder, segments = segments, sparks = sparks, stamp = -math.huge }
end
function Gauge.update(gauge: any, ratio: number, red: boolean, full: boolean, now: number)
	local count = math.floor(math.clamp(ratio, 0, 1) * STEPS)
	local changed = gauge.count ~= count or gauge.red ~= red or gauge.full ~= full
	if not changed and (not full or now - gauge.stamp < 0.05) then
		return
	end
	gauge.count, gauge.red, gauge.full, gauge.stamp = count, red, full, now
	local base = if red then RED else BLUE
	local core = base:Lerp(Color3.new(1, 1, 1), if full then 0.65 else 0.38)
	local pulse = (1 + math.sin(now * 3.2)) / 2
	for i, segment in gauge.segments do
		local lit = i <= count
		if changed then
			segment.piece.Size = UDim2.fromScale(0.042, if full then 0.013 else 0.009)
			segment.piece.BackgroundColor3 = if lit then core else Color3.fromRGB(52, 51, 58)
			segment.piece.BackgroundTransparency = if lit then 0 else 0.75
			segment.glow.Color, segment.halo.Color, segment.soft.ImageColor3 = base, base, base
			segment.glow.Transparency = if lit then 0.08 else 1
			segment.halo.Thickness = if full then 6 else 4
			local lightSize = if full then Tuning.FullSoftLightSize else Tuning.SoftLightSize
			segment.soft.Size = UDim2.fromOffset(lightSize, lightSize)
		end
		segment.halo.Transparency = if not lit then 1 elseif full then 0.93 + pulse * 0.02 else 0.97
		segment.soft.ImageTransparency = if not lit then 1 elseif full then Tuning.FullSoftTransparency + pulse * 0.07 else Tuning.SoftTransparency
	end
	for i, spark in gauge.sparks do
		spark.part.Visible = full
		if full then
			local angle = now * (if i % 2 == 0 then -1.1 else 1.4) + i * 2.4
			spark.part.Position = UDim2.fromScale(0.5 + math.sin(angle) * 0.48, 0.5 - math.cos(angle) * 0.48)
			spark.part.Rotation = math.deg(angle) + (if i % 2 == 0 then math.sin(now * 8 + i) * 16 else 0)
			spark.part.BackgroundColor3, spark.light.Color = core, base
		end
	end
end
return Gauge
