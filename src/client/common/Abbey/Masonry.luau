--!nonstrict
local Works = {}
local v, at, angle = Vector3.new, CFrame.new, CFrame.Angles
local pi = math.pi
local night, oil, slate, dusk, brass, gold, cream = 0x10132e, 0x261d3e, 0x354563, 0x525575, 0xb36c3f, 0xf2c77f, 0xffefd6
function Works.pier(m)
	local cf = at() * angle(0, pi / 8, 0)
	m:turn(cf, 8, {
		{ 3, 0, night, slate },
		{ 3, 1, dusk, cream },
		{ 2.55, 1.35, oil, slate },
		{ 2.34, 2.8, brass, gold },
		{ 2.53, 3.15, slate, dusk },
		{ 2, 3.72, night, slate },
		{ 1.71, 12.7, brass, gold },
		{ 2.45, 13.3, oil, slate },
		{ 2.58, 14.7, brass, gold },
		{ 3.02, 15.1, oil, dusk },
		{ 3.02, 15.63, dusk, cream },
		{ 2.68, 16, slate, oil },
		{ 0, 16, oil },
	})
	for i = 1, 8 do
		local k = angle(0, i * pi / 4, 0)
		m:turn(
			k * at(0, 3.5, 1.69),
			6,
			{ { 0.42, 0, brass, gold }, { 0.5, 0.33, slate, 0xa19794 }, { 0.42, 8.42, brass, gold }, { 0.58, 8.72, slate }, { 0.56, 9.1, slate } }
		)
		m:leaf(k * at(0, 12.35, 1.8), 0.65, 1.06, 0.86, 2.8, brass, gold, cream)
		m:leaf(k * at(0, 3.78, 1.94), 0.38, 0.37, 1.23, 3.43, brass, gold, cream)
	end
end
function Works.paving(m)
	local rng = Random.new(194)
	local stones = { 0x666a82, 0x666981, 0x606782, 0x747388, 0x66687d, 0x615e74, 0x69657e }
	for j = -4, 3 do
		local x = -24

		while x < 23.9 do
			local w = if x > 14 then 24 - x else rng:NextInteger(4, 8)
			local z = j * 4 + 2
			local tile = stones[rng:NextInteger(1, #stones)]
			local top = rng:NextNumber(0.037, 0.078)
			local cf = at(x + w / 2, 0, z)
			local t = rng:NextNumber(0.13, 0.33)
			local a, b = w * 0.5 - 0.038, 1.96
			local p = { v(-a, top, b), v(a - t, top, b), v(a, top, b - t), v(a, top, -b), v(-a + t, top, -b), v(-a, top, -b + t) }
			for i = 1, 6 do
				local h, g = p[i], p[i % 6 + 1]
				local c, d = cf * h, cf * g
				local e, f = cf * (h * 1.019 - v(0, 0.098, 0)), cf * (g * 1.019 - v(0, 0.098, 0))
				m:quad(c, e, f, d, if i < 3 then dusk else 0x9c93a1, oil, oil, slate)
				m:triangle(cf * v(0, top + 0.017, 0), c, d, tile, tile, if i > 3 then tile else 0x5d5f77)
			end
			x += w
		end
	end
end
function Works.runner(m)
	for _, s in { -1, 1 } do
		for i = 0, 15 do
			local f = at(s * 6.85, 0.015, (i - 7.5) * 3)
			m:quad(f * v(-0.58, 0, 0), f * v(0, 0, 1.28), f * v(0.58, 0, 0), f * v(0, 0, -1.28), 0x926449, 0x593142, brass, 0x593142)
			m:strip(f * v(0.58 * s, 0, 0), f * v(0, 0, 1.5), 0.075, gold, brass)
			m:strip(f * v(0.58 * s, 0, 0), f * v(0, 0, -1.5), 0.075, gold, brass)
		end
		for _, x in { 5.84, 6.07, 7.55 } do
			m:strip(v(x * s, 0.02, -24), v(x * s, 0.02, 24), if x == 6.07 then 0.13 else 0.064, brass, gold)
		end
	end
end
function Works.portal(m)
	-- Recessed bronze oak gate and carved radiating hinge leaves.
	for _, s in { -1, 1 } do
		for i = 0, 12 do
			local f = at(s * (0.57 + i * 0.91), 8.9, 0)
			m:block(f, 0.885, 17.8, 0.37, 0x170f23, if i % 3 == 0 then 0x66343c else 0x472239)
		end
		for _, x in { 0.24, 11.69 } do
			m:block(at(s * x, 9, 0.25), 0.37, 18, 0.54, brass, gold, 0.1)
		end
		for _, y in { 0.8, 4, 12.9, 17 } do
			m:block(at(6 * s, y, 0.24), 11.68, 0.42, 0.34, oil, brass)
			for i = 1, 9 do
				m:rod(v(i * 1.12 * s, y, 0.39), v(i * 1.12 * s, y, 0.62), 0.16, 0, gold, cream, 5)
			end
		end
		for i = 1, 6 do
			local y = 4.3 + i * 0.97
			local reach = 6 + i * 0.78
			local tip = y + (i - 3) * 0.81
			local function point(x, h)
				return v(x * s, h, 0.92)
			end
			m:quad(point(1.5, y), point(reach, tip + 1.48), point(reach - 1.08, tip + 0.06), point(1.5, y - 0.63), brass, gold, brass, oil)
			m:quad(point(1.5, y), point(reach, tip + 1.48), point(reach - 0.88, tip + 1.1), point(1.5, y - 0.135), gold, cream, gold, brass)
		end
	end
	for _, r in { 3.55, 4, 7.75 } do
		m:turn(at(0, 8.5, 1) * angle(pi / 2, 0, 0), 32, { { r + 0.24, 0, brass, gold }, { r, 0.19, gold, brass }, { r - 0.17, 0, brass } })
	end
	m:turn(at(0, 8.5, 1.11) * angle(pi / 2, 0, 0), 12, { { 3.24, 0, brass, gold }, { 2.88, 0.31, night, slate }, { 0, 0.4, slate } })
	m:quad(v(0, 5.65, 1.62), v(1.46, 8.5, 1.62), v(0, 11.35, 1.62), v(-1.46, 8.5, 1.62), 0x1968aa, 0x22eaca, cream, 0x3ccdbe)
end
function Works.shade(m)
	local far = m.mesh:AddColor(Color3.fromRGB(20, 11, 39), 0)
	local near = m.mesh:AddColor(Color3.fromRGB(20, 11, 39), 0.86)
	local last
	local center = m:vertex(v(0, 0.025, 0))
	for i = 0, 16 do
		local pt = m:vertex(v(4 * math.cos(i * pi / 8), 0, 4 * math.sin(i * pi / 8)))
		if last then
			local f = m.mesh:AddTriangle(center, pt, last)
			m.mesh:SetFaceColors(f, { near, far, far })
			m.faces += 1
		end
		last = pt
	end
end
function Works.drift(m)
	local r = Random.new(118)
	for i = 1, 72 do
		local t = r:NextNumber(0, math.pi * 2)
		local d = r:NextNumber(1.79, 10.82)
		local f = at(math.cos(t) * d, 0.04, math.sin(t) * d) * angle(0, i, 0)
		local w = r:NextNumber(0.11, 0.32)
		m:leaf(f, w, 2.15 * w, 0.046, 0.02, 0x773144, if i % 3 == 0 then 0xf16a41 else 0x9c4243, 0xffb361)
	end
end
function Works.moss(m)
	local r = Random.new(692)
	for i = 1, 11 do
		local k = at(r:NextNumber(-3.6, 3.6), 0.02, r:NextNumber(-0.6, 0.72))
		for j = 1, 5 do
			local f = k * angle(0, i * 3.17 + j * 1.26, 0)
			m:leaf(
				f,
				r:NextNumber(0.1, 0.27),
				r:NextNumber(0.3, 1.33),
				r:NextNumber(0.13, 0.51),
				r:NextNumber(0.07, 0.48),
				0x0b1e37,
				0x204457,
				if j % 2 == 1 then 0x42856d else 0x6d9d63
			)
		end
	end
end
-- A soft contact gradient is visible even at graphics levels without shadow maps.
function Works.umbra(m)
	local far = m.mesh:AddColor(Color3.fromRGB(16, 11, 42), 0)
	local near = m.mesh:AddColor(Color3.fromRGB(16, 11, 42), 0.85)
	local mid = m.mesh:AddColor(Color3.fromRGB(16, 11, 42), 0.39)
	local function fill(a, b, c, ca, cb, cc)
		local id = m.mesh:AddTriangle(m:vertex(a), m:vertex(b), m:vertex(c))
		m.mesh:SetFaceColors(id, { ca, cb, cc })
		m.faces += 1
	end
	for _, s in { -1, 1 } do
		local a, b, c = v(-0.5, 0.011, 0), v(0.5, 0.011, 0), v(0.5, 0.006, s * 0.84)
		local d, e, f = v(-0.5, 0.006, s * 0.84), v(0.5, 0, 2.94 * s), v(-0.5, 0, 2.94 * s)
		fill(a, c, b, near, mid, near)
		fill(a, d, c, near, mid, mid)
		fill(d, e, c, mid, far, mid)
		fill(d, f, e, mid, far, far)
	end
end
return Works
