--!strict
-- 寸法固定の円周ゲージ。CTは濃青、チャージは濃赤。満杯は白い同色光。
local Gauge = {}
local STEPS = 80
function Gauge.create(parent: GuiObject): any
	local folder = Instance.new("Frame")
	folder.Name = "CircularGauge"
	folder.BackgroundTransparency = 1
	folder.Size = UDim2.fromScale(1, 1)
	folder.ZIndex = 4
	folder.Parent = parent
	local segments = {}
	for i = 1, STEPS do
		local a = (i - 0.5) / STEPS * math.pi * 2
		local piece = Instance.new("Frame")
		piece.Name = "Arc" .. i
		piece.AnchorPoint = Vector2.new(0.5, 0.5)
		piece.Position = UDim2.fromScale(0.5 + math.sin(a) * 0.48, 0.5 - math.cos(a) * 0.48)
		piece.Size = UDim2.fromScale(0.042, 0.006)
		piece.Rotation = math.deg(a)
		piece.BorderSizePixel = 0
		piece.ZIndex = 4
		piece.Parent = folder
		local glow = Instance.new("UIStroke")
		glow.Thickness = 2
		glow.Transparency = 0.65
		glow.Parent = piece
		local bloom = Instance.new("Frame")
		bloom.Name = "Bloom"
		bloom.Size = UDim2.fromScale(1, 1)
		bloom.BackgroundTransparency = 1
		bloom.ZIndex = 3
		bloom.Parent = piece
		local halo = Instance.new("UIStroke")
		halo.Name, halo.Thickness, halo.Transparency = "OuterBloom", 9, 1
		halo.Parent = bloom
		segments[i] = { piece = piece, glow = glow, halo = halo }
	end
	return { root = folder, segments = segments, stamp = -math.huge }
end
function Gauge.update(gauge: any, ratio: number, red: boolean, full: boolean, now: number)
	local count = math.floor(math.clamp(ratio, 0, 1) * STEPS)
	if gauge.count == count and gauge.red == red and gauge.full == full and not full then
		return
	end
	gauge.count, gauge.red, gauge.full = count, red, full
	for i, segment in gauge.segments do
		local lit = i <= count
		local base = if red then Color3.fromRGB(235, 12, 45) else Color3.fromRGB(15, 85, 255)
		local color = base:Lerp(Color3.new(1, 1, 1), if full then 0.995 else 0.7)
		segment.piece.BackgroundColor3 = if lit then color else Color3.fromRGB(52, 51, 58)
		segment.piece.BackgroundTransparency = if lit then 0 else 0.65
		segment.glow.Color = if full then Color3.new(1, 1, 1) else color
		segment.glow.Transparency = if lit then 0 else 1
		segment.glow.Thickness = 0.4
		segment.halo.Color = if full then Color3.new(1, 1, 1) else color
		segment.halo.Transparency = if lit and full then 0.03 + 0.05 * (1 + math.sin(now * math.pi * 1.3)) elseif lit then 0.12 else 1
		segment.halo.Thickness = 2.5
	end
end
return Gauge
