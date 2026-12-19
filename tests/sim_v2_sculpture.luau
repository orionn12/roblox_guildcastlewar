--!strict
-- Run the authors' recipes in the same project context used by gameplay tests.
-- The mock records geometry only. GPU limits are checked in Studio separately.
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local Layout = require("../src/client/battle/TagLayout")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local kit = rt.game.ReplicatedStorage.ClientCommon.Abbey
local Carver = rt.requireInstance(kit.Carver)
local templates = {}
local total = 0
for _, lib in { "Cloister", "Masonry", "Interior", "Sanctum", "River", "Armour" } do
	for name, recipe in rt.requireInstance(kit[lib]) do
		assert(not templates[name], name)
		local mesh = { points = {}, colors = {}, normals = {}, triangles = {} }
		local function append(list, value)
			table.insert(list, value)
			return #list
		end
		function mesh:AddVertex(point)
			assert(point.Magnitude < 128, "finite local bounds")
			return append(self.points, point)
		end
		function mesh:AddNormal(normal)
			assert(math.abs(normal.Magnitude - 1) < 0.001, "unit surface normal")
			return append(self.normals, normal)
		end
		function mesh:AddColor(color, alpha)
			assert(alpha >= 0 and alpha <= 1, "valid alpha")
			return append(self.colors, color)
		end
		function mesh:AddTriangle(a, b, c)
			assert(self.points[a] and self.points[b] and self.points[c] and a ~= b and b ~= c and a ~= c, name)
			return append(self.triangles, {})
		end
		function mesh:SetFaceColors(face, colors)
			assert(#colors == 3 and self.colors[colors[1]] and self.colors[colors[2]] and self.colors[colors[3]], name)
			self.triangles[face].colored = true
		end
		function mesh:SetFaceNormals(face, normals)
			assert(#normals == 3 and self.normals[normals[1]] and self.normals[normals[2]] and self.normals[normals[3]], name)
			self.triangles[face].normal = true
		end
		local carver = Carver.new(mesh)
		recipe(carver)
		local count = #mesh.triangles
		assert(count == carver.faces and count > 0 and count < 4000, name)
		for _, face in mesh.triangles do
			assert(face.colored and (face.normal or name == "shade" or name == "umbra"), name)
		end
		templates[name] = count
		total += count
	end
end
assert(templates.flame and templates.arch and templates.rose and templates.iris and templates.standard and templates.maple, "exterior")
assert(templates.bridge and templates.quay and templates.pool and templates.surf and templates.mirror and templates.cascade, "water")
assert(templates.candles and templates.journal and templates.eaves and templates.chart and templates.stack and templates.banquet and templates.mantel, "rooms")
assert(templates.sallet and templates.greave and templates.gauntlet and templates.sabaton, "armour")
assert(total < 30000, tostring(total))
print("Unique source triangles", total)
for _, screen in { R.Vector2.new(705, 338), R.Vector2.new(1280, 720), R.Vector2.new(1920, 1080) } do
	local occupied = {}
	local full, compact, hidden = 0, 0, 0
	assert(Layout.reserve(occupied, screen.X / 2, screen.Y / 2, 24, 24, 29, screen, true), "self first")
	for i = 1, 60 do
		local x = screen.X / 2 + ((i % 7) - 3) * 34
		local y = screen.Y / 2 + ((i % 3) - 1) * 37
		local slot = Layout.reserve(occupied, x, y, 75, 21, 13, screen, false)
		if not slot then
			hidden += 1
		elseif slot.full then
			full += 1
		else
			compact += 1
		end
	end
	assert(full > 0 and compact > 0 and hidden > 0, "density tiers")
	for i, a in occupied do
		assert(a.t >= 0 and a.l >= 0 and a.r <= screen.X and a.b <= screen.Y, "inside screen")
		for j = 1, i - 1 do
			local b = occupied[j]
			assert(a.r <= b.l or a.l >= b.r or a.b <= b.t or a.t >= b.b, "no overlapping tag reservations")
		end
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS V2 geometry and clustered tags")
