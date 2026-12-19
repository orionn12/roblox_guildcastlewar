--!nonstrict
-- One shared animated surface for the entire river. Off-camera water is idle.
-- No server updates or per-vertex animation outside the four small water meshes.
local Motion = {}
local RunService = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local names = { pool = true, surf = true, cascade = true, mirror = true }
local sin = math.sin
local function wave(shape)
	local mesh = shape.mesh
	local a = {}
	for _, id in mesh:GetVertices() do
		local p = mesh:GetPosition(id)
		local q = p + shape.center
		table.insert(a, { id = id, home = p, phase = q.X * math.pi / 4 + q.Z * 2.74, cross = q.X * math.pi / 8 - q.Z * 3.45, h = q.Y })
	end
	return function(t, spray, surf)
		for _, point in a do
			local p = point.home
			if spray then
				local f = math.max(0, point.h - 9)
				local scroll = sin(point.phase * 0.64 + point.h * 4 + t * 6)
				mesh:SetPosition(point.id, p + Vector3.new(0.02 * scroll, 0.04 * scroll + f * 0.079 * sin(t * 4 + point.cross * 0.3), -0.035 * scroll))
			elseif surf then
				mesh:SetPosition(point.id, p + Vector3.new(0.13 * sin(t + point.cross), 0.043 * sin(point.phase + t * 2.3), 0.063 * sin(t * 1.5 + point.phase)))
			else
				mesh:SetPosition(point.id, p + Vector3.new(0, 0.035 * sin(point.phase + t * 2.3) + 0.023 * sin(point.cross - t * 1.7), 0))
			end
		end
	end
end
function Motion.start(folder, cache)
	local cfg = require(script.Parent.Parent.ClientSettings)
	local interval = if Input.TouchEnabled then 1 / 10 else 1 / 18
	local active = {}
	for _, p in folder:GetChildren() do
		local name = string.sub(p.Name, 7)
		if names[name] then
			if not active[name] then
				active[name] = { parts = {}, update = wave(cache[name]) }
			end
			table.insert(active[name].parts, p)
		end
	end
	if not next(active) then
		return
	end
	local conn
	local elapsed, tickAt = 0, 0
	conn = RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if not folder.Parent or not folder:IsDescendantOf(workspace) then
			conn:Disconnect()
			return
		end
		if elapsed < tickAt then
			return
		end
		tickAt = elapsed + interval
		local cam = workspace.CurrentCamera
		if not cam or not cfg.get().postEffects then
			return
		end
		for name, set in active do
			for _, p in set.parts do
				if (p.Position - cam.CFrame.Position).Magnitude < 101 then
					set.update(elapsed, name == "cascade", name == "surf")
					break
				end
			end
		end
	end)
end
return Motion
