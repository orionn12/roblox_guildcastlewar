--!nonstrict
-- Copies share the same mesh. Build off-screen so a device with a small
-- editable mesh budget retains the server scenery without missing props.
local AssetService
local Carver = require(script.Parent.Carver)
local Atelier = {}
Atelier.__index = Atelier
local catalog = {}
local cache = {}
for _, lib in script.Parent:GetChildren() do
	if lib.Name == "Armour" or lib.Name == "Masonry" or lib.Name == "Cloister" or lib.Name == "Interior" or lib.Name == "River" or lib.Name == "Sanctum" then
		for name, make in require(lib) do
			catalog[name] = make
		end
	end
end
local function fetch(name)
	if cache[name] then
		return cache[name]
	end
	local shape = assert(catalog[name], name)
	AssetService = AssetService or game:GetService("AssetService")
	local mesh = assert(AssetService:CreateEditableMesh(), "Mesh budget: " .. name)
	local build = Carver.new(mesh)
	shape(build)
	local center = mesh:GetCenter()
	for pos, id in build.vertices do
		mesh:SetPosition(id, pos - center)
	end
	local baked = AssetService:CreateEditableMeshAsync(Content.fromObject(mesh), { FixedSize = true })
	if baked then
		mesh:Destroy()
		mesh = baked
	end
	local p = AssetService:CreateMeshPartAsync(Content.fromObject(mesh), { CollisionFidelity = Enum.CollisionFidelity.Box })
	p.Name = "Abbey_" .. name
	p.CanCollide, p.CanTouch, p.CanQuery, p.Anchored = false, false, false, true
	pcall(function()
		p.DoubleSided = true
	end)
	p.Color = Color3.new(1, 1, 1)
	local materials = {
		paving = Enum.Material.Concrete,
		standard = Enum.Material.Fabric,
		stack = Enum.Material.Wood,
		arch = Enum.Material.Marble,
		pier = Enum.Material.Marble,
		basin = Enum.Material.Marble,
		portal = Enum.Material.Wood,
		rose = Enum.Material.Marble,
		bridge = Enum.Material.Wood,
		lantern = Enum.Material.Metal,
	}
	p.Material = materials[name] or Enum.Material.SmoothPlastic
	p:SetAttribute("Faces", build.faces)
	local data = { part = p, mesh = mesh, center = center }
	cache[name] = data
	return data
end
function Atelier.new()
	local f = Instance.new("Folder")
	f.Name = "Cloister"
	return setmetatable({ group = f, changes = {} }, Atelier)
end
function Atelier:place(name, cf, size, tint, mat)
	local t = fetch(name)
	local p = t.part:Clone()
	local scale = size or 1
	p.Size = t.part.Size * scale
	p.CFrame = cf * CFrame.new(t.center * scale)
	if tint then
		p.Color = Carver.rgb(tint)
	end
	if mat then
		p.Material = mat
	end
	p.Parent = self.group
	return p
end
function Atelier:paint(p, color, material)
	table.insert(self.changes, function()
		if not p.Parent then
			return
		end
		if not color then
			p.Transparency = 1
		else
			p.Color = Carver.rgb(color)
			if material then
				p.MaterialVariant = ""
				p.Material = material
			end
		end
	end)
end
function Atelier:light(part, color, power, reach)
	local l = Instance.new("PointLight")
	l.Color, l.Brightness, l.Range = Carver.rgb(color), power, reach
	l.Parent = part
end
function Atelier:shade(cf, size)
	local p = self:place("shade", cf * CFrame.new(0, 0.109, 0), size)
	p.Transparency = 0.015
	p.CastShadow = false
end
-- Directional contact shading also works when the renderer skips sun shadows.
function Atelier:penumbra(cf, width, depth, alpha)
	local p = self:place("shade", cf, Vector3.new(width, 1, depth))
	p.Transparency = alpha
	p.CastShadow = false
end
function Atelier:lamp(cf, size, tint)
	self:shade(cf, size * 1.39)
	self:place("lantern", cf, size)
	local fire = self:place("flame", cf, size, tint, Enum.Material.Neon)
	self:light(fire, tint or 0xffab54, 1.98, math.clamp(size * 16, 10, 21))
	fire.CastShadow = false
end
function Atelier:finish(root)
	if not root.Parent or root:FindFirstChild(self.group.Name) then
		self.group:Destroy()
		return
	end
	for _, apply in self.changes do
		apply()
	end
	self.group.Parent = root
	if game:GetService("RunService"):IsRunning() then
		require(script.Parent.Motion).start(self.group, cache)
	end
	local old = root:FindFirstChild("LightGarden")
	if old then
		for _, p in old:GetDescendants() do
			if p:IsA("BasePart") then
				p.Transparency = 1
			elseif p:IsA("Light") or p:IsA("ParticleEmitter") then
				p.Enabled = false
			end
		end
	end
end
return Atelier
