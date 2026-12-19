--!nonstrict
local Works = {}
local v, at, angle = Vector3.new, CFrame.new, CFrame.Angles
local pi, sin, cos = math.pi, math.sin, math.cos
local navy, indigo, stone, pale, bronze, gold = 0x142442, 0x23385c, 0x465781, 0xb6b3b7, 0x914936, 0xf0bb66
local deep, blue, green, mint, foam = 0x081f50, 0x095586, 0x0eb8b2, 0x59f7e0, 0xcafffa
-- Keep both horizontal boundaries periodic, so every tile can share one wave.
function Works.pool(m)
	local last
	for i = 0, 32 do
		local x = i - 16
		local row = {}
		for j = 0, 10 do
			local z = (j - 5) * 0.55
			local h = 0.04 * sin(2 * pi * i / 8 + z) + 0.028 * cos(2 * pi * i / 16 - z * 2.6)
			local k = math.abs(j - 5)
			local color = if k == 5
				then deep
				elseif k == 4 then 0x0d547b
				elseif k == 3 then 0x168b93
				elseif h > 0.032 then 0x167ea3
				elseif h < -0.01 then 0x093369
				else blue
			row[j] = { v(x, h, z), color }
			if i > 0 and j > 0 then
				local a, b, c, d = last[j - 1], last[j], row[j], row[j - 1]
				m:quad(a[1], b[1], c[1], d[1], a[2], b[2], c[2], d[2])
			end
		end
		last = row
	end
end
function Works.surf(m)
	local rng = Random.new(1068)
	for _, s in { -1, 1 } do
		for i = 1, 41 do
			local x, z = rng:NextNumber(-15.18, 15.18), s * rng:NextNumber(0.18, 2.65)
			local l, w = rng:NextNumber(0.26, 1.47), rng:NextNumber(0.036, 0.17)
			local f = at(x, 0.03 + sin(x) * 0.025, z) * angle(0, rng:NextNumber(-0.48, 0.52), 0)
			m:quad(f * v(-l, 0, w), f * v(0, 0.02, w), f * v(l, 0, -w), f * v(-w, 0.028, -w), blue, if i % 4 == 0 then foam else mint, green, blue)
		end
		for i = -16, 15 do
			local a, b = v(i, 0, 2.66 * s), v(i + 1, 0, 2.66 * s)
			m:triangle(a, b, a + v(0.59, 0.06, -s * rng:NextNumber(0.09, 0.53)), mint, green, blue)
		end
	end
end
function Works.bridge(m)
	for i = -5, 5 do
		local f = at(0, 0.02 - i * i * 0.003, i * 0.765)
		m:block(f, 8.46, 0.19, 0.74, 0x421f32, if i % 2 == 0 then 0xad6043 else 0x8e5146, 0.075)
	end
	for _, s in { -1, 1 } do
		for _, k in { 3.36, 3.51 } do
			m:block(at(s * k, 0.12, 0), 0.068, 0.046, 8.52, bronze, gold)
		end
		for z = -4, 4, 2 do
			local cf = at(s * 4.15, 0, z)
			m:turn(cf, 6, {
				{ 0.47, 0, navy, stone },
				{ 0.49, 0.51, bronze, gold },
				{ 0.21, 0.81, navy, indigo },
				{ 0.42, 1.52, bronze, gold },
				{ 0.38, 1.73, indigo },
				{
					0,
					2.26,
					pale,
				},
			})
		end
		m:block(at(s * 4.15, 1.47, 0), 0.26, 0.23, 8.6, bronze, gold)
		m:block(at(s * 4.15, 0.65, 0), 0.33, 0.19, 8.6, indigo, pale)
	end
	m:turn(at(0, 0.134, 0), 32, { { 2.46, 0, bronze, gold }, { 2.36, 0.02, navy }, { 0, 0.02, indigo } })
	for i = 1, 8 do
		m:leaf(at(0, 0.165, 0) * angle(0, i * pi / 4, 0), 0.32, if i % 2 == 1 then 1.37 else 2.13, 0.023, 0.01, bronze, gold, if i % 2 == 0 then mint else pale)
	end
end
function Works.quay(m)
	m:block(at(0, 0.72, 0), 8, 1.45, 1.1, navy, indigo)
	for i = -3, 3, 2 do
		m:block(at(i, 1.52, 0), 1.99, 0.32, 1.36, stone, if i < 1 then 0xb5a491 else 0xb5aaae, 0.11)
		m:block(at(i, 0.91, 0), 1.89, 0.75, 1.22, indigo, stone, 0.09)
	end
	m:block(at(0, 1.29, 0), 8, 0.087, 1.33, bronze, gold)
end
function Works.lilies(m)
	for j = 1, 5 do
		local f = angle(0, j * 2.4, 0) * at(0, 0.012 * j, 0.84)
		local r = 0.84 - j * 0.048
		m:turn(f, 8, { { r, 0.07, 0x63ae62, 0x125654 }, { 0, 0, 0x125654 } }, pi * 1.84)
		if j % 2 == 0 then
			for k = 1, 9 do
				local petal = f * angle(0, k * 2.4, 0)
				m:leaf(petal, 0.175, if k > 5 then 0.34 else 0.62, 0.41, if k > 5 then 0.92 else 0.47, 0xe64770, 0xf898ad, 0xfff4d8)
			end
			m:turn(f, 6, { { 0.18, 0.16, gold }, { 0, 0.67, 0xffffbe } })
		end
	end
end
function Works.basin(m)
	m:turn(at(), 40, {
		{ 7.46, 0, navy, stone },
		{ 7.46, 0.38, pale },
		{ 7.18, 0.66, bronze, gold },
		{ 7.11, 0.93, navy, indigo },
		{ 7.27, 1.77, bronze, gold },
		{ 7.47, 1.97, stone, pale },
		{ 7.48, 2.31, pale },
		{ 6.64, 2.32, gold, bronze },
		{ 6.52, 2, deep, blue },
		{ 6.53, 1.34, blue },
		{ 0, 1.36, blue },
	})
	for i = 1, 20 do
		local f = angle(0, i * pi / 10, 0) * at(0, 0.56, 7.14)
		m:leaf(f, 0.71, 0.56, 0.73, 1.58, bronze, gold, pale)
	end
	m:turn(at(), 16, {
		{ 2.48, 1.36, deep, blue },
		{ 2.37, 2.2, bronze, gold },
		{ 2.19, 2.46, stone, navy },
		{ 1.42, 3.59, indigo, pale },
		{ 1.32, 3.95, bronze, gold },
		{ 1.46, 4.18, navy, pale },
		{ 4.27, 5.74, bronze, gold, nil, 0.86 },
		{ 4.46, 6.08, stone, pale, nil, 0.87 },
		{ 4.34, 6.3, green, mint, nil, 0.87 },
		{ 0, 6.32, green },
	})
	m:turn(at(), 12, {
		{ 1.42, 6.31, stone, pale },
		{ 0.76, 7.51, bronze, gold },
		{ 0.93, 7.77, navy, pale },
		{ 2.26, 8.57, bronze, gold },
		{ 2.22, 8.94, green, mint },
		{ 0, 8.97, green },
	})
	for i = 1, 10 do
		local f = angle(0, i * pi / 5, 0) * at(0, 7.63, 0.5)
		m:leaf(f, 0.52, 1.2, 1.42, 2.6, indigo, bronze, gold)
	end
end
function Works.cascade(m)
	local rng = Random.new(189)
	for j, spec in { { 8, 6.32, 4.16, 2.12 }, { 6, 9, 2.04, 6.33 }, { 8, 9.04, 0, 9.03 } } do
		local n, h, r, b = table.unpack(spec)
		for i = 1, n do
			local f = angle(0, pi * 2 * i / n, 0)
			local w = if j == 1 then 0.61 elseif j == 2 then 0.39 else 0.13
			local lift = if j == 3 then rng:NextNumber(2.21, 3.81) else 0.26
			local x, z
			for k = 0, 8 do
				local t = k / 8
				local center = v(0, h + (b - h) * t * t + lift * (1 - (2 * t - 1) ^ 2), r + t * 1.35)
				local a, c = f * (center - v(w * (1 - 0.45 * t), 0, 0)), f * (center + v(w * (1 - 0.45 * t), 0, 0))
				if x then
					m:quad(
						x,
						z,
						c,
						a,
						if k == 1 then foam else 0x398ae3,
						if k > 6 then mint else blue,
						if k > 5 then foam else 0x8eecff,
						if k == 8 then foam else mint
					)
				end
				x, z = a, c
			end
			for _ = 1, 7 do
				local cf = f * at(rng:NextNumber(-0.39, 0.39), b + 0.09, r + 1.35)
				local e = cf * v(rng:NextNumber(-0.85, 0.85), rng:NextNumber(0.29, 1.1), rng:NextNumber(-0.41, 0.32))
				m:rod(cf.Position, e, 0.094, 0, mint, foam, 3)
			end
		end
	end
end
function Works.mirror(m)
	m:turn(at(), 48, {
		{ 6.58, 0, deep, green },
		{ 6.23, 0.04, green, blue },
		{ 5.34, 0.07, mint, green },
		{ 4.96, 0, green, deep },
		{ 2, 0.04, blue, mint },
		{ 0, 0.1, blue },
	})
	for i = 1, 30 do
		local r = 2.47 + (i * 0.83 % 3.85)
		m:band(at(0, 0.094, 0), r - 0.06, r, if i % 2 == 0 then mint else green, 0.3, i * 2.4, 4)
	end
	for i = 1, 8 do
		local f = angle(0, i * pi / 4, 0) * at(0, 0.12, 5.56)
		m:band(f, 0.63, 0.76, foam, nil, nil, 12)
		m:band(f, 1.15, 1.2, mint, nil, nil, 12)
	end
end
-- Reed and iris banks use curved blades and open negative space, so the
-- waterline remains legible from a high camera.
function Works.reeds(m)
	local r = Random.new(35)
	for i = 1, 7 do
		local x = (i - 4) * 0.82 + r:NextNumber(-0.19, 0.19)
		local cf = at(x, 0, r:NextNumber(-0.12, 0.41))
		for j = 1, 7 do
			local f = cf * angle(0, j * 2.4, 0)
			local h = r:NextNumber(0.54, 1.88)
			local d = r:NextNumber(0.24, 1.51)
			local mid = f * v(0, h * 0.8, d * 0.47)
			local w = f:VectorToWorldSpace(v(0.16, 0, 0))
			local tip = f * v(0, h * (if j % 3 == 0 then 0.58 else 1.18), d)
			m:quad(f.Position, mid - w, tip, mid + w, 0x071e33, 0x125c62, if j % 3 == 0 then 0xd2d475 else 0x6acf86, 0x379a70)
		end
		if i % 3 == 0 then
			local b = cf * at(0.04, 1.86, 0.19)
			m:rod(cf.Position, b.Position, 0.041, 0.021, 0x17554b, 0xb7d06c, 4)
			for j = 1, 7 do
				m:leaf(b * angle(0, j * 2.39, 0), 0.17, 0.48, 0.26, if j % 2 == 0 then 0.14 else 0.78, 0x602068, 0xbc6ad5, 0xffdebf)
			end
		end
	end
end
function Works.lagoon(m)
	for i = 1, 12 do
		local cf = angle(0, i * pi / 6, 0)
		m:band(cf * at(0, 0.07, 0), 8.17, 8.42, bronze, 0.405, 0, 6)
		m:band(cf * at(0, 0.07, 0), 8.49, 8.61, gold, 0.4, 0, 6)
		m:band(cf * at(0, 0.058, 0), 10, 10.16, bronze, 0.4, 0, 6)
		local q = cf * at(0, 0.07, 9.29)
		m:quad(q * v(-1.29, 0, 0), q * v(0, 0, 0.74), q * v(1.29, 0, 0), q * v(0, 0, -0.74), navy, bronze, navy, stone)
		for j = -1, 1 do
			local g = cf * angle(0, j * 0.114 + 0.23, 0) * at(0, 0.07, 8.46)
			m:leaf(g, 0.28, 1.61, 0.046, 0.01, navy, stone, if j == 0 then pale else indigo)
		end
	end
end
return Works
