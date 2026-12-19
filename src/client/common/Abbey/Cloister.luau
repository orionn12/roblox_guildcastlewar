--!nonstrict
-- Petals, tracery, fluted lamp posts and leaves share the same five-lobed motif.
local Works = {}
local v, at, angle = Vector3.new, CFrame.new, CFrame.Angles
local pi = math.pi
local function yaw(a)
	return angle(0, a, 0)
end
local night, oil, copper, brass, gold, cream = 0x15162d, 0x322238, 0x874848, 0xbb7947, 0xf4c577, 0xffedc5
local lapis, sea, dew = 0x222e57, 0x246579, 0x77f4db
local moss, pine, fern, sage = 0x0e2734, 0x166057, 0x50a575, 0xb0d681
local flowers = { 0xff8a82, 0xffd69c, 0xfde6eb, 0xd99bf0 }
local function blossom(m, cf, r, color)
	local p = cf.Position
	for i = 1, 5 do
		local k = cf * yaw(i * pi * 0.4)
		local a = k * v(-r * 0.54, r * 0.49, r * 0.73)
		local b = k * v(0, r * 0.7, r)
		local c = k * v(r * 0.54, r * 0.49, r * 0.73)
		m:quad(p, a, b, c, 0xe43f53, color, cream, color)
	end
	m:turn(cf, 5, { { r * 0.26, r * 0.18, 0xffb336 }, { 0, r * 0.8, cream } })
end
function Works.iris(m)
	local center = at()
	m:turn(center, 10, {
		{ 1.17, 0, night, oil },
		{ 1.37, 0.33, brass, gold },
		{ 1.36, 0.42, night, 0x583554 },
		{ 1.82, 0.78, brass, gold },
		{ 1.81, 0.89, moss },
		{
			0,
			0.91,
			moss,
		},
	})
	for i = 1, 28 do
		local cf = yaw(i * 2.4) * at(0, 0.82, 0.1)
		local t = i % 4
		local h = 0.68 + (i % 3) * 0.31
		m:leaf(cf, 0.31 + t * 0.065, 2.46 - t * 0.43, h + 0.1, t * 0.48 - 0.52, moss, if t == 0 then pine else fern, if t > 1 then sage else fern)
		if i % 3 == 1 then
			local b = cf * at(0.22, h + 0.34, 1.45 - t * 0.18)
			m:rod(cf.Position, b.Position, 0.044, 0.025, pine, fern, 3)
			blossom(m, b * angle(0.22, 0.3 * i, 0.25), 0.5 - t * 0.044, flowers[t + 1])
		end
	end
end
function Works.lantern(m)
	m:turn(at(), 8, {
		{ 1.45, 0, night, copper },
		{ 1.48, 0.22, gold, brass },
		{ 1.34, 0.35, oil, night },
		{ 0.87, 0.59, brass, gold },
		{ 0.85, 0.73, night, lapis },
		{ 0.49, 1.03, brass, gold },
		{ 0.41, 1.23, oil, lapis },
		{ 0.26, 4.34, brass, gold },
		{ 0.56, 4.47, copper },
		{ 0.42, 4.62, night, brass },
		{ 1.29, 5.3, brass, gold },
		{ 1.28, 5.43, oil },
		{ 0, 5.46, night },
	})
	m:turn(at(), 8, {
		{ 0, 7.48, oil, brass },
		{ 1.53, 7.63, gold, cream },
		{ 1.53, 7.72, lapis, night },
		{ 0.78, 8.1, lapis, 0x496183, nil, 0.68 },
		{ 0.24, 9.03, brass, gold },
		{ 0.31, 9.15, brass, cream },
		{ 0, 9.92, cream },
	})
	for i = 1, 8 do
		local f = yaw(i * pi / 4)
		m:rod(f * v(0, 5.36, 1.12), f * v(0, 7.65, 1.34), 0.071, 0.082, oil, brass, 4)
		m:rod(f * v(0, 7.69, 1.53), v(0, 9.06, 0), 0.064, 0.024, gold, brass, 4)
		m:leaf(f * at(0, 4.32, 0.38), 0.22, 0.96, 0.63, 1.4, brass, gold, cream)
		m:leaf(f * at(0, 1.3, 0.41), 0.14, 0.12, 1, 1.73, copper, gold, brass)
	end
end
function Works.flame(m)
	m:turn(at(), 8, { { 0, 5.45, 0xff5a15, 0xffa133 }, { 0.77, 5.69, 0xff9c19, 0xfff6ae }, { 0.9, 7.24, 0xffffbd, 0xff9423 }, { 0, 7.56, 0xffae3d } })
end
function Works.standard(m)
	m:rod(v(-3.7, 0, 0), v(3.7, 0, 0), 0.1, 0.1, brass, gold, 6)
	for _, s in { -1, 1 } do
		m:rod(v(3.3 * s, 0, 0), v(4.35 * s, 0, 0), 0.32, 0, gold, brass, 6)
	end
	local function silk(x, t)
		return v(x + 0.78 * t * t, -t * (12.4 - 1.27 * math.abs(x)), math.sin(x * 3.4 - 0.6 * t) * (0.16 + t * 0.22) + math.sin(t * 5) * 0.38 + t)
	end
	local xs = { -3.2, -3, -2.8, -2.68, -2.21, -1.71, -1.08, -0.56, 0, 0.56, 1.08, 1.71, 2.21, 2.68, 2.8, 3, 3.2 }
	local ys = { 0, 0.1, 0.39, 0.53, 0.77, 0.84, 0.87, 0.94, 0.97, 1 }
	for i = 2, #xs do
		for j = 2, #ys do
			local a, b, t, u = xs[i - 1], xs[i], ys[j - 1], ys[j]
			local hem = i == 2 or i == #xs or i == 4 or i == #xs - 2 or j == 7 or j == 9
			local c = if hem then gold elseif i % 3 == 0 then 0xc12649 else 0x851634
			local d = if hem then brass else 0x521034
			m:quad(silk(a, t), silk(a, u), silk(b, u), silk(b, t), d, c, c, d)
		end
	end
	local function paint(x, y)
		return v(x, y, 1.25)
	end
	for _, s in { -1, 1 } do
		for i = 0, 2 do
			local y = -3.65 - i * 0.96
			local reach = 2.26 - i * 0.33
			m:quad(
				paint(0.05 * s, y - 0.85),
				paint(reach * s, y + 0.63),
				paint((reach - 0.42) * s, y - 0.36),
				paint(0.05 * s, y - 1.26),
				brass,
				cream,
				gold,
				gold
			)
		end
	end
	m:quad(paint(0, -2.2), paint(-0.49, -3.5), paint(0, -8.7), paint(0.49, -3.5), cream, gold, brass, gold)
end
function Works.rose(m)
	-- Radius ten. Fine bands enclose a sunburst, a crown of interlocking petals
	-- and alternating cabochons. Relief is kept under the walkable threshold.
	m:turn(at(), 64, { { 10, 0, oil, gold }, { 9.86, 0.056, brass }, { 9.58, 0.07, night }, { 9.33, 0.06, sea }, { 8.34, 0.04, night }, { 0, 0.04, lapis } })
	for i, r in { 1.63, 1.82, 2.17, 6.56, 6.68, 7.78, 8.27, 9.38 } do
		m:band(at(0, 0.082, 0), r - 0.078, r, if i % 2 == 1 then gold else copper, nil, nil, 48)
	end
	for i = 1, 16 do
		local f = yaw(i * pi / 8) * at(0, 0.1, 0)
		local even = i % 2 == 0
		local k = if even then 1 else 0.74
		m:leaf(f * at(0, 0, 1.8), 1.06 * k, 6.2 * k, 0.052, 0.02, brass, gold, cream)
		m:leaf(f * at(0, 0.094, 2.06), 0.87 * k, 5.48 * k, 0.062, 0.011, night, lapis, sea)
		m:leaf(f * at(0, 0.174, 2.31), 0.43 * k, 4.4 * k, 0.032, 0.006, sea, if even then 0x30a7b1 else brass, if even then dew else gold)
		m:leaf(f * yaw(pi / 16) * at(0, 0, 3.62), 0.39, 2.53, 0.042, 0.01, copper, brass, gold)
		local d = f * at(0, 0.02, 8.78)
		m:quad(d * v(-1.05, 0, 0), d * v(0, 0, 0.46), d * v(1.05, 0, 0), d * v(0, 0, -0.46), brass, gold, brass, cream)
		for _, s in { -1, 1 } do
			local g = f * yaw(s * 0.16)
			m:strip(d * v(0, 0, -0.88), g * v(0, 0, 6.62), 0.095, brass, gold)
		end
		m:leaf(f * at(0, 0.02, 0), 0.225, if even then 1.56 else 1.24, 0.052, 0.02, cream, gold, brass)
	end
	m:turn(at(0, 0.13, 0), 8, { { 0.82, 0, gold }, { 0.68, 0.06, 0x10618d, dew }, { 0, 0.19, dew } })
end
function Works.maple(m)
	local r = Random.new(917)
	local bark = 0x251829
	local function branch(p, q, w, s)
		m:rod(p, q, w, s, bark, 0x613344, 7)
	end
	local elbow = v(0.4, 4.9, -0.3)
	branch(v(0, 0, 0), elbow, 0.83, 0.55)
	for i = 1, 9 do
		local cf = yaw(i * 2.4)
		branch(v(0, 1, 0), cf * v(0, 0.02, 2.24), 0.46, 0.02)
		local pivot = cf * v(1, 5.95 + i * 0.53, 1.21)
		local endPt = cf * v(0.38, 6.39 + i * 0.62, r:NextNumber(2.45, 4.57))
		branch(elbow, pivot, 0.31, 0.19)
		branch(pivot, endPt, 0.21, 0.075)
		local tint = if i < 4 then 0xa6274f elseif i < 7 then 0xe55143 else 0xfe8c4c
		for j = 1, 5 do
			local k = at(endPt) * yaw(j * 2.4) * at(0, r:NextNumber(-0.35, 0.86), 1.37)
			local scale = r:NextNumber(0.77, 1.53)
			m:turn(k, 8, {
				{ 0, -scale * 0.83, 0x641e42, 0xb62648 },
				{ scale * 1.5, -0.13, tint, 0xff9b52, j, 0.72 },
				{ scale * 0.8, 0.49, 0xf97948, 0xffbd69, j + 0.4, 0.58 },
				{
					0,
					0.74,
					gold,
				},
			})
			for t = 1, 5 do
				local b = k * yaw(t * 2.4) * at(0, 0.34, scale * 0.43)
				m:leaf(b, 0.4, scale * 1.26, 0.13, r:NextNumber(-0.88, 0.69), 0xc12841, tint, 0xffbb60)
			end
		end
	end
end
return Works
