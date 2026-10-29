--!strict
-- Visible moving water even on devices that reduce particle emission.
local Collection = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local Flow = {}
local started = false
local records: { [Instance]: any } = {}

function Flow.position(phase: number, angle: number, fall: number?): Vector3
	local t = math.clamp(phase, 0, 1)
	return Vector3.new(math.sin(angle) * 2.6 * t, 4 * t - (4 + (fall or 3)) * t * t, math.cos(angle) * 2.6 * t)
end

local function mount(spout: Instance)
	if not spout:IsA("BasePart") or not spout.Parent then
		return
	end
	local model = spout.Parent
	local attribute = spout:GetAttribute("FallDistance")
	local fall = if typeof(attribute) == "number" then attribute else 3
	if records[model] then
		return
	end
	local root = Instance.new("Folder")
	root.Name, root.Parent = "AnimatedFountainWater", model
	local drops = {}
	local phone = Input.TouchEnabled and not Input.KeyboardEnabled and not Input.GamepadEnabled
	local streams, samples = if phone then 4 else 6, if phone then 6 else 12
	for stream = 0, streams - 1 do
		for sample = 0, samples - 1 do
			local p = Instance.new("Part")
			p.Name, p.Shape = "FlowingWaterDrop", Enum.PartType.Ball
			p.Size = Vector3.new(0.15, 0.4, 0.15)
			p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, false
			p.Color, p.Material, p.Transparency = Color3.fromRGB(157, 220, 235), Enum.Material.Glass, 0.22
			p.Reflectance = 0.18
			local angle = stream / streams * math.pi * 2
			p.CFrame = CFrame.new(spout.Position + Vector3.new(0, 0.2, 0) + Flow.position(sample / samples, angle, fall))
			p.Parent = root
			table.insert(drops, { part = p, phase = sample / samples, angle = stream / streams * math.pi * 2 })
		end
	end
	records[model] = { spout = spout, root = root, drops = drops, fall = fall }
end

function Flow.update(t: number)
	for model, record in records do
		if not model.Parent or not record.spout.Parent then
			records[model] = nil
			if record.root.Parent then
				record.root:Destroy()
			end
		else
			local origin = record.spout.Position + Vector3.new(0, 0.2, 0)
			for _, drop in record.drops do
				local phase = (t * 0.9 + drop.phase) % 1
				local pos = origin + Flow.position(phase, drop.angle, record.fall)
				local velocity = Vector3.new(math.sin(drop.angle) * 2.6, 4 - 2 * (4 + record.fall) * phase, math.cos(drop.angle) * 2.6)
				drop.part.CFrame = CFrame.lookAt(pos, pos + velocity) * CFrame.Angles(math.pi / 2, 0, 0)
			end
		end
	end
end

function Flow.start()
	if started then
		return
	end
	started = true
	for _, spout in Collection:GetTagged("FountainFlowSpout") do
		mount(spout)
	end
	Collection:GetInstanceAddedSignal("FountainFlowSpout"):Connect(mount)
	RunService.RenderStepped:Connect(function()
		Flow.update(os.clock())
	end)
end
return Flow
