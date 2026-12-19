--!nonstrict
-- Geometry stays in object space. Only the final render step needs Roblox's mesh API.
local Carver = {}
Carver.__index = Carver
local v = Vector3.new
local sin, cos, tau = math.sin, math.cos, math.pi * 2
local palette = {}
local function rgb(hex)
	if typeof(hex) == "Color3" then
		return hex
	end
	local c = palette[hex]
	if not c then
		c = Color3.fromRGB(math.floor(hex / 65536), math.floor(hex / 256) % 256, hex % 256)
		palette[hex] = c
	end
	return c
end
Carver.rgb = rgb
function Carver.new(mesh)
	return setmetatable({ mesh = mesh, vertices = {}, colors = {}, normals = {}, faces = 0 }, Carver)
end
function Carver:vertex(p)
	local id = self.vertices[p]
	if not id then
		id = self.mesh:AddVertex(p)
		self.vertices[p] = id
	end
	return id
end
function Carver:color(c)
	local id = self.colors[c]
	if not id then
		id = self.mesh:AddColor(rgb(c), 1)
		self.colors[c] = id
	end
	return id
end
function Carver:triangle(a, b, c, ca, cb, cc)
	local n = (b - a):Cross(c - a)
	if n.Magnitude < 0.000001 then
		return
	end
	local id = self.mesh:AddTriangle(self:vertex(a), self:vertex(b), self:vertex(c))
	self.faces += 1
	self.mesh:SetFaceColors(id, { self:color(ca), self:color(cb or ca), self:color(cc or ca) })
	local normal = self.normals[n.Unit]
	if not normal then
		normal = self.mesh:AddNormal(n.Unit)
		self.normals[n.Unit] = normal
	end
	self.mesh:SetFaceNormals(id, { normal, normal, normal })
end
function Carver:quad(a, b, c, d, ca, cb, cc, cd)
	self:triangle(a, b, c, ca, cb, cc)
	self:triangle(a, c, d, ca, cc, cd)
end
-- A turned profile can be open, fluted, tapered or recessed. The last two
-- fields give the next bevel's colour and the optional diagonal twist.
function Carver:turn(cf, n, profile, span, start)
	local last
	for i, row in profile do
		local ring = {}
		for j = 0, n do
			local angle = (start or 0) + (row[5] or 0) + (span or tau) * j / n
			local r = row[1]
			if row[6] and j % 2 == 1 then
				r *= row[6]
			end
			ring[j] = cf * v(r * cos(angle), row[2], r * sin(angle))
			if last and j > 0 then
				local lo = profile[i - 1]
				local c0, c1 = lo[3], lo[4] or lo[3]
				self:quad(last[j - 1], ring[j - 1], ring[j], last[j], c0, c1, c1, c0)
			end
		end
		last = ring
	end
end
function Carver:band(cf, inner, outer, c, span, start, n)
	self:turn(cf, n or 32, { { outer, 0, c }, { inner, 0, c } }, span, start)
end
function Carver:block(cf, x, y, z, base, top, trim)
	local a, b, h = x / 2, z / 2, y / 2
	local t = math.min(trim or 0, a * 0.95, b * 0.95)
	local points = if t <= 0
		then { { a, -b }, { a, b }, { -a, b }, { -a, -b } }
		else { { a, -b + t }, { a, b - t }, { a - t, b }, { -a + t, b }, { -a, b - t }, { -a, -b + t }, { -a + t, -b }, { a - t, -b } }
	local low, high = {}, {}
	for i, p in points do
		low[i] = cf * v(p[1], -h, p[2])
		high[i] = cf * v(p[1], h, p[2])
	end
	for i = 1, #points do
		local j = i % #points + 1
		self:quad(low[i], high[i], high[j], low[j], base, top, top, base)
		if i > 1 and j > 1 then
			self:triangle(high[1], high[j], high[i], top or base)
			self:triangle(low[1], low[i], low[j], base)
		end
	end
end
function Carver:rod(a, b, r, s, c, d, n)
	if (a - b).Magnitude < 0.001 then
		return
	end
	local axis = (b - a).Unit
	local side = if math.abs(axis.Y) < 0.9 then Vector3.yAxis else Vector3.zAxis
	local x = axis:Cross(side).Unit
	self:turn(CFrame.fromMatrix(a, x, axis), n or 5, { { r, 0, c, d }, { s, (a - b).Magnitude, d or c } })
end
function Carver:strip(a, b, w, c, d)
	local side = (b - a):Cross(Vector3.yAxis)
	if side.Magnitude < 0.0001 then
		return
	end
	local h = side.Unit * w * 0.5
	self:quad(a - h, a + h, b + h, b - h, c, c, d, d)
end
function Carver:leaf(cf, w, l, rise, tip, root, edge, light)
	local a = cf.Position
	local b = cf * v(w, rise * 0.7, l * 0.45)
	local c = cf * v(0, tip, l)
	local d = cf * v(-w, rise * 0.7, l * 0.45)
	local e = cf * v(0, rise, l * 0.52)
	self:triangle(a, d, e, root, edge, light)
	self:triangle(d, c, e, edge, light, light)
	self:triangle(e, c, b, light, edge, edge)
	self:triangle(a, e, b, root, light, edge)
end
return Carver
