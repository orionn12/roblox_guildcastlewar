--!nonstrict
local Works = {}
local v, at, angle = Vector3.new, CFrame.new, CFrame.Angles
local pi = math.pi
local night, oak, wood, leather, brass, gold, paper, cream = 0x170f29, 0x3e1c2c, 0x613039, 0x984338, 0x9a573d, 0xe6b670, 0xe5b584, 0xffe2a6
local bindings = { 0x273650, 0x8d2032, 0x255753, 0xa45332, 0x414e68, 0x6f2739 }
function Works.stack(m)
	local rng = Random.new(29)
	m:block(at(0, 6, 0), 8, 12, 1.43, night, oak, 0.12)
	for i = 0, 4 do
		local y = i * 2.21 + 0.49
		m:block(at(0, y, 0.63), 8.23, 0.24, 1.72, brass, wood, 0.06)
		local x = -3.69
		while x < 3.19 do
			local w, h = rng:NextNumber(0.36, 0.84), rng:NextNumber(1.08, 1.98)
			local col = bindings[rng:NextInteger(1, #bindings)]
			local k = at(x + w * 0.5, y + 0.12 + h / 2, 1 + rng:NextNumber(-0.06, 0.06))
			m:block(k, w - 0.04, h, 0.91, night, col)
			m:block(k * at(0, h * 0.32, 0.465), w - 0.07, 0.078, 0.033, brass, gold)
			x += w
		end
	end
	for _, s in { -1, 1 } do
		m:block(at(3.93 * s, 5.74, 0.77), 0.46, 11.48, 1.64, oak, wood, 0.12)
		for _, y in { 0.75, 10.8 } do
			m:block(at(3.93 * s, y, 0.77), 0.63, 0.26, 1.78, brass, gold, 0.09)
		end
	end
	m:block(at(0, 11.74, 0.41), 8.66, 0.47, 2.56, wood, brass, 0.11)
	m:block(at(0, 12, 0.41), 8.86, 0.25, 2.71, oak, brass, 0.17)
	m:block(at(0, 12.19, 0.41), 8.46, 0.19, 2.3, brass, wood, 0.19)
	for _, s in { -1, 1 } do
		m:block(at(0, 12.32, 0.4 + s * 0.86), 7.92, 0.05, 0.06, leather, gold)
		m:turn(at(3.81 * s, 12.32, 0.42), 6, { { 0.44, 0, wood, brass }, { 0.22, 0.51, brass, gold }, { 0, 0.84, gold } })
	end
	for i = 0, 3 do
		local p = at(-2.39 + i * 0.31, 12.48 + 0.25 * i, 0.26) * angle(0, 0.12 - 0.14 * i, 0)
		m:block(p, 2.28, 0.25, 1.42, bindings[i + 1], bindings[i + 1], 0.068)
		m:block(p * at(0, 0.01, 0.7), 2, 0.15, 0.05, brass, paper)
	end
	m:turn(
		at(2.24, 12.33, 0.78),
		8,
		{ { 0.64, 0, night, 0x246477 }, { 0.81, 0.64, 0x335266, 0x4fa796 }, { 0.49, 1.24, brass, gold }, { 0.64, 1.33, night }, { 0, 1.33, night } }
	)
	for j = 1, 17 do
		local f = at(2.24, 13.53, 0.78) * angle(0, j * 2.4, 0)
		m:leaf(f, 0.36, 1.87 - j % 4 * 0.28, 0.91, j % 4 * 0.42, 0x143142, 0x26615c, 0x68b68a)
	end
end
function Works.mantel(m)
	m:block(at(0, 4.34, 0), 11.7, 8.68, 3.2, 0x2d1924, 0x7b4446, 0.46)
	m:block(at(0, 2.81, 1.63), 6.95, 5.08, 0.34, 0x300e20, night, 0.32)
	for _, s in { -1, 1 } do
		local cf = at(s * 4.61, 0, 1.43)
		m:turn(cf, 8, {
			{ 1.32, 0.01, night, leather },
			{ 1.29, 0.92, brass, gold },
			{ 0.86, 1.33, oak, 0xae6743 },
			{ 0.88, 4.9, brass, gold },
			{ 1.24, 5.34, brass, wood },
			{
				1.26,
				6.1,
				wood,
			},
		})
	end
	m:block(at(0, 6.31, 0.48), 13, 0.73, 4.27, leather, paper, 0.39)
	m:block(at(0, 6.91, 0.14), 12, 0.52, 3.77, oak, brass, 0.48)
	m:block(at(0, 0.29, 2.18), 12.7, 0.48, 3.36, oak, 0x925957, 0.36)
	for _, s in { -1, 1 } do
		for i = 0, 2 do
			local z = 2.27 + i * 0.42
			m:rod(v(-2.71, 0.83, z), v(2.71, 1.37, z + 0.17 * s), 0.32, 0.41, night, leather, 7)
		end
	end
	local crest = at(0, 10.2, 0.65) * angle(pi / 2, 0, 0)
	m:turn(crest, 24, { { 3.63, 0, wood, brass }, { 3.34, 0.63, gold, brass }, { 3.16, 0.76, 0x43172e, 0x821e34 }, { 0, 0.84, night } })
	for i = 1, 10 do
		m:leaf(crest * angle(0, i * pi / 5, 0) * at(0, 0.86, 0), 0.55, if i % 2 == 0 then 2.87 else 1.97, 0.21, 0.05, brass, gold, cream)
	end
end
function Works.runnerRug(m)
	m:turn(
		at(),
		32,
		{ { 6.69, 0, night, brass }, { 6.54, 0.045, brass }, { 6.45, 0.049, night }, { 5.6, 0.049, brass }, { 5.43, 0.049, night }, { 0, 0.049, 0x431736 } }
	)
	for i = 1, 20 do
		local f = angle(0, i * pi / 10, 0) * at(0, 0.07, 5.68)
		m:leaf(f, 0.59, 0.72, 0.035, 0.01, brass, leather, gold)
	end
end
function Works.banquet(m)
	m:turn(at(), 20, {
		{ 2.27, 0.15, night, wood },
		{ 2.04, 0.47, brass, gold },
		{ 1.34, 0.75, oak, wood },
		{ 0.73, 1.13, night, oak },
		{ 0.65, 2.83, brass, gold },
		{ 1.56, 3.38, wood, brass },
		{ 3.67, 3.57, wood, leather },
		{ 3.7, 3.94, gold, brass },
		{ 3.56, 4.08, wood, leather },
		{ 0, 4.08, wood },
	})
	m:band(at(0, 4.1, 0), 3.12, 3.23, gold, nil, nil, 24)
	for i = 1, 4 do
		local f = angle(0, i * pi / 2, 0)
		local glass = f * at(1, 4.1, 1.8)
		m:turn(glass, 8, {
			{ 0.33, 0, brass, gold },
			{ 0.12, 0.13, brass },
			{ 0.08, 0.46, gold, brass },
			{ 0.36, 0.66, brass, gold },
			{ 0.36, 1.09, 0x6b0a2c },
			{
				0,
				1.09,
				0x991538,
			},
		})
		m:turn(f * at(0, 4.12, 2.41), 12, { { 0.76, 0, gold, cream }, { 0.61, 0.13, 0xf2daca, paper }, { 0.48, 0.046, paper }, { 0, 0.045, paper } })
	end
end
function Works.eaves(m)
	-- A low course of blue roof tiles, copper flashing and stone beams.
	m:block(at(0, -2.2, -1.9), 89, 0.52, 4.64, night, 0x453b5d)
	m:block(at(0, -0.06, 0.12), 89, 0.32, 0.58, night, brass)
	for i = 0, 4 do
		local loc = at(0, -0.39 - i * 0.42, -0.55 - i * 0.94) * angle(-0.33, 0, 0)
		local col = if i % 2 == 1 then 0x575476 else 0x656287
		m:block(loc, 89, 0.32, 1.22, 0x121734, col)
	end
	for i = -3, 3 do
		local frame = at(14 * i, 0, 0)
		m:block(frame * at(0, -1, -2.4) * angle(-0.41, 0, 0), 0.67, 0.58, 5.61, night, 0x8a7390, 0.1)
		m:block(frame * at(0, 0.27, 0.15), 0.9, 0.58, 1.03, brass, gold, 0.15)
	end
end
function Works.journal(m)
	-- An open book with a raised spine, ruled pages, ribbon and a quill.
	local cf = angle(0, -0.4, 0)
	m:block(cf, 3.33, 0.1, 2.46, night, 0x2d505a, 0.11)
	for _, side in { -1, 1 } do
		local leaf = cf * at(0.78 * side, 0.172, 0) * angle(0, 0, -0.068 * side)
		m:block(leaf, 1.49, 0.18, 2.14, brass, paper, 0.05)
		m:block(leaf * at(0, 0.097, 0), 1.45, 0.026, 2.12, 0xe0ac77, 0xffefce, 0.03)
		for i = 1, 5 do
			local z = -0.98 + i * 0.33
			m:strip(leaf * v(-0.54, 0.119, z), leaf * v(if i == 5 then 0.13 else 0.54, 0.119, z), 0.055, leather, oak)
		end
	end
	m:strip(cf * v(-0.15, 0.366, -0.32), cf * v(-0.15, 0.36, 1.48), 0.17, 0xc63631, 0x941526)
	local pot = at(-1.12, 0.04, -1.86)
	m:turn(pot, 8, { { 0.3, 0, night }, { 0.37, 0.28, 0x13344f }, { 0.23, 0.56, brass }, { 0.26, 0.6, gold }, { 0.14, 0.62, night } })
	m:rod(pot * v(0, 0.51, 0), pot * v(-0.63, 2.13, 0.06), 0.036, 0.017, gold, cream)
	m:leaf(pot * at(-0.24, 1, 0.02) * angle(0, -1.53, 0), 0.28, 0.58, 0.78, 1.36, 0x1fa3bb, 0x4dcddb, cream)
end
function Works.chart(m)
	local cf = at(0, 4.18, 0) * angle(0, 0.42, 0)
	m:block(cf, 4.34, 0.056, 3.39, paper, cream)
	for _, s in { -1, 1 } do
		m:rod(cf * v(2.17 * s, 0.13, -1.91), cf * v(2.17 * s, 0.13, 1.91), 0.17, 0.17, paper, cream, 8)
	end
	for i = 1, 7 do
		local f = cf * at(math.sin(i * 4), 0.053, math.cos(i * 4))
		m:turn(f, 6, { { 0.63, 0, 0x598f6f }, { 0.38, 0.31, 0x64986c, cream }, { 0, 0.68, cream } })
	end
end
function Works.candles(m)
	for i = 1, 5 do
		local cf = angle(0, i * 2.4, 0) * at(0, 0, if i == 1 then 0 else 0.53)
		local h = if i == 1 then 2.33 else 0.87 + (i % 3) * 0.37
		m:turn(cf, 8, { { 0.37, 0, brass, gold }, { 0.19, 0.26, 0xf39668, cream }, { 0.19, h, cream }, { 0, h + 0.04, cream } })
	end
end
function Works.wicks(m)
	for i = 1, 5 do
		local cf = angle(0, i * 2.4, 0) * at(0, 0, if i == 1 then 0 else 0.53)
		local h = if i == 1 then 2.33 else 0.87 + (i % 3) * 0.37
		m:turn(cf * at(0, h, 0), 5, { { 0, 0, 0xff9022, 0xffffae }, { 0.12, 0.15, 0xffbf26, 0xff7805 }, { 0, 0.59, cream } })
	end
end
return Works
