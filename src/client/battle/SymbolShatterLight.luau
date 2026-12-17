--!strict
-- Local, bounded geometry only. The reference image is never loaded as an asset.
local Light = {}
local WHITE = Color3.new(1, 1, 1)
local RAYS = 28
local RING_SEGMENTS = 20

local function beam(parent: BasePart, name: string, color: Color3, width: number): (Beam, Attachment, Attachment)
	local a, b = Instance.new("Attachment"), Instance.new("Attachment")
	a.Parent, b.Parent = parent, parent
	local line = Instance.new("Beam")
	line.Name, line.Attachment0, line.Attachment1 = name, a, b
	line.FaceCamera, line.LightEmission, line.LightInfluence = true, 1, 0
	line.Color = ColorSequence.new(WHITE, color)
	line.Width0, line.Width1 = width, width * 0.1
	line.Transparency, line.Enabled, line.Parent = NumberSequence.new(1), false, parent
	return line, a, b
end

function Light.create(folder: Instance, home: CFrame, ownerColor: Color3)
	local anchor = Instance.new("Part")
	anchor.Name, anchor.Size, anchor.CFrame = "ShatterLight", Vector3.one, home
	anchor.Anchored, anchor.CanCollide, anchor.CanTouch, anchor.CanQuery, anchor.CastShadow = true, false, false, false, false
	anchor.Transparency, anchor.Parent = 1, folder
	local rays, rings = {}, {}
	for i = 1, RAYS do
		local angle = i * math.pi * 2 / RAYS
		local direction = Vector3.new(math.cos(angle), math.sin(i * 2.4) * 0.6, math.sin(angle)).Unit
		local color = Color3.fromHSV((i - 1) / RAYS, 0.8, 1)
		local glow, a, b = beam(anchor, "SpectrumRay", color, 0.95)
		local core, ca, cb = beam(anchor, "RayCore", WHITE, 0.18)
		table.insert(rays, { glow = glow, core = core, a = a, b = b, ca = ca, cb = cb, direction = direction, color = color, reach = 18 + (i % 5) * 2 })
	end
	-- Rings exist only during the outward flash, never during reconstruction.
	for ring = 1, 2 do
		for i = 1, RING_SEGMENTS do
			local line, a, b = beam(anchor, "BurstRing", Color3.fromHSV(i / RING_SEGMENTS, 0.55, 1), 0.15)
			line.Width1 = line.Width0
			table.insert(rings, { line = line, a = a, b = b, angle = i * math.pi * 2 / RING_SEGMENTS, ring = ring })
		end
	end
	local flash = Instance.new("Part")
	flash.Name, flash.Shape, flash.Size, flash.CFrame = "WhiteFlash", Enum.PartType.Ball, Vector3.one, home
	flash.Anchored, flash.CanCollide, flash.CanTouch, flash.CanQuery, flash.CastShadow = true, false, false, false, false
	flash.Material, flash.Color, flash.Transparency, flash.Parent = Enum.Material.Neon, WHITE, 1, folder
	local function update(phase: string, k: number)
		local burst = phase == "burst"
		local gather = phase == "gather"
		local outward = math.min(k / 0.22, 1)
		local fade = if burst then math.clamp(1 - k / 0.8, 0, 1) else math.sin(k * math.pi)
		flash.Transparency = if burst then 0.02 + 0.98 * math.min(k / 0.18, 1) else 1
		flash.Size = Vector3.one * (if burst then 4 + 9 * math.min(k / 0.18, 1) else 1)
		for _, r in rays do
			local visible = (burst or gather) and fade > 0.001
			r.glow.Enabled, r.core.Enabled = visible, visible
			if visible then
				local distance = if burst then 0.8 + r.reach * outward else r.reach * (1 - k) ^ 2
				local length = if burst then 4 + 7 * (1 - k) else 0.6 + 2.8 * (1 - k)
				local near = math.max(0.2, distance - length)
				r.a.Position = r.direction * near
				r.b.Position = r.direction * distance
				r.ca.Position = r.a.Position
				r.cb.Position = r.b.Position
				local color = if gather then r.color:Lerp(ownerColor, k) else r.color
				r.glow.Color =
					ColorSequence.new({ ColorSequenceKeypoint.new(0, WHITE), ColorSequenceKeypoint.new(0.18, color), ColorSequenceKeypoint.new(1, color) })
				r.glow.Transparency = NumberSequence.new(1 - fade * 0.75)
				r.core.Transparency = NumberSequence.new(1 - fade * 0.9)
			end
		end
		for _, r in rings do
			r.line.Enabled = burst and k < 0.45
			if r.line.Enabled then
				local radius = (3 + 15 * outward) * (0.65 + r.ring * 0.25)
				local angle2 = r.angle + math.pi * 2 / RING_SEGMENTS
				-- Vertical and tilted rings surround the crystal rather than covering the screen.
				local function pos(a: number): Vector3
					return Vector3.new(math.cos(a) * radius, math.sin(a) * radius * 0.7, math.sin(a) * radius * (r.ring - 1) * 0.6)
				end
				r.a.Position = pos(r.angle)
				r.b.Position = pos(angle2)
				r.line.Transparency = NumberSequence.new(0.35 + 0.65 * math.min(k / 0.45, 1))
			end
		end
	end
	return update
end

return Light
