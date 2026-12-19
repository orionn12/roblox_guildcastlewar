--!nonstrict
local Battle = {}
local at, angle, v = CFrame.new, CFrame.Angles, Vector3.new
local M = Enum.Material
local function sanctum(a, p)
	local base = at(p.Position - v(0, 5, 0))
	a:place("shrine", base)
	a:place("nimbus", base * at(0, 5.2, -1.56))
	a:place("rose", base * at(0, 0.13, 7.6), 1.15, 0x97a4b8)
	a:light(a:place("aureole", base * at(0, 5.2, -1.31), 1, nil, M.Neon), 0x43ccff, 1.36, 14)
	a:place("wing", base * at(0, 0.126, 7.6))
	local glass = a:place("window", base * at(0, 7, -9.43), 1, 0x6085af)
	a:light(glass, 0x42bdff, 1.65, 19)
	for _, s in { -1, 1 } do
		a:place("pier", base * at(s * 8.28, 0, -8.58), 0.88)
		a:place("standard", base * at(s * 13, 12.7, -8.48), 0.89)
		a:place("iris", base * at(s * 8, 0, -5.6), 1.29)
		a:place("maple", base * at(s * 18.16, 0, -9.63) * angle(0, s, 0), 0.88)
		a:shade(base * at(s * 16, 0, -7.13), 1.69)
		a:penumbra(base * at(s * 8.12, 0.142, -6.21) * angle(0, -0.66, 0), 1.44, 0.89, 0.18)
		a:penumbra(base * at(s * 17.64, 0.14, 6.48), 0.98, 4.84, 0.24)
		for _, z in { -5, 17 } do
			local f = base * at(s * 14, 0, z)
			a:place("iris", f, 1.17)
			a:lamp(f, 0.91)
		end
	end
end
local function canal(a, water)
	local f = at(water.Position.X, 0.238, water.Position.Z)
	local n = math.ceil(water.Size.X / 32)
	for i = 1, n do
		local cf = f * at((i - (n + 1) / 2) * water.Size.X / n, 0, 0)
		local scale = v(water.Size.X / n / 32, 1, 1)
		local depth = a:place("pool", cf * at(0, -0.092, 0), scale)
		depth.CastShadow = false
		local s = a:place("surf", cf * at(0, 0.063, 0), scale, nil, M.Neon)
		s.Transparency, s.CastShadow = 0.51, false
	end
	for _, t in water:GetChildren() do
		if t:IsA("Texture") then
			table.insert(a.changes, function()
				t.Transparency = 0.86
			end)
		end
	end
	table.insert(a.changes, function()
		water.Transparency = 0.73
		water.Reflectance = 0.31
	end)
end
local function crossing(a, p)
	local f = at(p.Position + v(0, 0.25, 0))
	a:place("bridge", f)
	for _, s in { -1, 1 } do
		for _, d in { -1, 1 } do
			local cf = f * at(s * 5.06, -0.5, d * 4.21)
			a:place("iris", cf, if s * d == 1 then 0.75 else 0.88, if s * d == 1 then 0xcccae2 else 0xf8c3a2)
			a:lamp(cf, 0.73)
		end
		a:place("lilies", f * at(s * 8.21, -0.2, 0.33 * s), 0.87)
		a:place("lilies", f * at(s * (if s < 0 then 14.1 else 10.8), -0.2, 1.23 * s) * angle(0, s, 0), if s < 0 then 0.47 else 0.65)
	end
end
local function fountain(a, p)
	local f = at(p.Position.X, 0, p.Position.Z)
	for _, part in p.Parent:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 then
			a:paint(part)
		end
		if part:IsA("ParticleEmitter") or part:IsA("Texture") then
			table.insert(a.changes, function()
				if part:IsA("Texture") then
					part.Transparency = 1
				else
					part.Enabled = false
				end
			end)
		end
	end
	a:shade(f, 3.23)
	a:place("lagoon", f * at(0, 0.105, 0))
	a:place("basin", f)
	local falls = a:place("cascade", f, nil, nil, M.Neon)
	falls.Transparency, falls.CastShadow = 0.34, false
	local pool = a:place("mirror", f * at(0, 2.09, 0), 1, 0x739fc8)
	pool.CastShadow = false
	a:light(falls, 0x74bfff, 0.46, 13)
	for i = 1, 4 do
		local k = f * angle(0, (i + 0.5) * math.pi / 2, 0)
		a:place("lilies", k * at(0, 2.26, 4.49), 0.83)
		a:place("iris", k * at(0, 0, 7.36), 1.01)
		a:place("moss", k * at(0.3, 0.117, 7.12), 0.96)
		a:place("reeds", k * at(-0.94, 0.1, 6.97), 0.68)
	end
end
Battle.fountain = fountain
local stone = {
	Wall = 0x676884,
	WallPlinth = 0x373c5c,
	Merlon = 0x9494ac,
	StringCourse = 0xbc8254,
	StoneCoping = 0x565776,
	Buttress = 0x87889f,
	HighGround = 0x676b7e,
	StairStep = 0x9a8b8e,
	Tower = 0x575471,
	GateBeam = 0x553548,
	GatePost = 0x453653,
}
local hide = { Altar = true, AltarTrim = true, BrazierStand = true, BrazierBowl = true, BrazierFire = true }
function Battle.draw(a, root)
	local water = root:FindFirstChild("CanalWater", true)
	for _, p in root:GetDescendants() do
		if not p:IsA("BasePart") or p.Parent.Name == "LightGarden" then
			continue
		end
		local n = p.Name
		if n == "Keepheart" then
			sanctum(a, p)
		elseif n == "CanalWater" then
			canal(a, p)
		elseif n == "CanalBridge" then
			crossing(a, p)
		elseif n == "FountainCollider" then
			fountain(a, p)
		elseif n == "Wall" then
			a:paint(p, 0x5d6281, M.Brick)
			local width = math.max(p.Size.X, p.Size.Z)
			local f = at(p.Position.X, 0.13, p.Position.Z) * angle(0, if p.Size.Z > p.Size.X then math.pi / 2 else 0, 0)
			if width >= 6 then
				local shade = a:place("umbra", f, v(width, 1, 1.01))
				shade.Transparency, shade.CastShadow = 0.51, false
				if width >= 12 and math.round(p.Position.X + p.Position.Z) % 3 ~= 0 then
					a:place("moss", f * at(width * 0.22, 0, 1.86), 1.22)
				end
			end
		elseif n == "CanalBank" then
			local f = at(p.Position.X, 0.117, p.Position.Z)
			local shade = a:place("umbra", f, v(p.Size.X, 1, 0.78))
			shade.Transparency, shade.CastShadow = 0.51, false
			local side = if water and p.Position.Z < water.Position.Z then -1 else 1
			for i = 1, math.floor(p.Size.X / 12) do
				local start = (i - (math.floor(p.Size.X / 12) + 1) / 2) * 11.3
				local x = start + math.sin(p.Position.X * 0.12 + i * side) * 1.06
				local cf = f * at(x, 0, 1.22 * side)
				a:place("reeds", cf * angle(0, i * math.pi, 0), if i % 2 == 1 then 1.22 else 0.86)
				a:place("moss", cf * at(0.38, 0, 1.06 * side), 1.01)
				if i % 2 == 1 then
					a:place("lilies", cf * at(-0.44, 0.232, -2.67 * side), 0.56)
				end
			end
			a:paint(p)
			local count = math.ceil(p.Size.X / 8)
			for i = 1, count do
				a:place("quay", at(p.Position + v((i - (count + 1) / 2) * p.Size.X / count, -1.25, 0)), v(p.Size.X / count / 8, 1.42, 1))
			end
		elseif n == "Cover" then
			a:paint(p)
			local cf = at(p.Position - v(0, 2, 0))
			a:place("sconce", cf)
			local seed = math.floor(p.Position.X * 3.12 + p.Position.Z * 1.3)
			local pot = cf * at(0, 4.28, 0) * angle(0, seed, 0)
			a:place("iris", pot, 0.85 + (seed % 4) * 0.08, if seed % 3 == 1 then 0xf9afb0 else 0xddeed8)
			a:penumbra(cf * at(1.12, 0.145, -0.62) * angle(0, 0.41, 0), 1.83, 1.32, 0.18)
		elseif n == "Pillar" and p.Parent.Name == "Walls" then
			a:paint(p)
			a:place("pier", at(p.Position - v(0, p.Size.Y / 2, 0)), 0.69)
		elseif n == "GateBeam" then
			a:paint(p)
			a:place("arch", at(p.Position - v(0, 11, 0)) * angle(0, if p.Size.X > p.Size.Z then 0 else math.pi / 2, 0))
		elseif
			n == "GatePost"
			or n == "GateHood"
			or n == "GateIronBand"
			or n == "CoverCap"
			or n == "CoverBase"
			or n == "PillarCap"
			or n == "PillarBase"
			or n == "Urn"
		then
			a:paint(p)
		elseif n == "Crate" then
			a:paint(p)
			a:place("cargo", p.CFrame * at(0, -1.5, 0), p.Size / 3)
			a:shade(at(p.Position - v(0, 1.5, 0)), 1.01)
		elseif n:sub(1, 6) == "Floor_" or n == "StartFloor" then
			a:paint(p, 0x302d50, M.Slate)
			if n ~= "StartFloor" then
				a:place(
					"paving",
					at(p.Position + v(0, p.Size.Y / 2, 0)),
					v(p.Size.X / 48, 1, p.Size.Z / 32),
					if p:GetAttribute("Feature") == "symbol" then 0xe0d7f5 elseif p:GetAttribute("Feature") == "hall" then 0xc6c2c8 else 0xabb6dc
				).CastShadow =
					false
			end
		elseif stone[n] then
			a:paint(p, stone[n], if n == "Wall" then M.Brick else nil)
		elseif hide[n] then
			a:paint(p)
			if n == "BrazierFire" and p.Parent.Name ~= "SymbolShrine" then
				a:lamp(at(p.Position - v(0, 4.5, 0)), 0.9)
			end
		end
	end
end
return Battle
