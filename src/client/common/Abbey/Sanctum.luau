--!nonstrict
local Works = {}
local v, at, angle = Vector3.new, CFrame.new, CFrame.Angles
local pi = math.pi
local night, lapis, vinyl, stone, pale, brass, gold, ivory = 0x12142d, 0x222945, 0x334469, 0x586783, 0xbbb2ad, 0x8e4932, 0xe5a35e, 0xffe8b7
function Works.shrine(m)
	local f = at()
	m:turn(f, 16, {
		{ 5.4, 0, night, stone },
		{ 5.4, 0.4, stone, pale },
		{ 5.17, 0.59, brass, gold },
		{ 4.62, 0.63, lapis, vinyl },
		{ 4.58, 1.17, brass, gold },
		{ 4.21, 1.39, lapis },
		{ 3.57, 1.43, 0x31e0eb },
		{ 3.36, 1.45, vinyl, night },
		{ 0, 1.45, night },
	})
	for i = 1, 12 do
		local k = angle(0, i * pi / 6, 0) * at(0, 1.24, 3.18)
		m:leaf(k, 0.5, 1.06, 0.86, if i % 2 == 0 then 1.69 else 0.88, brass, gold, ivory)
		m:leaf(k * at(0, 0.29, -0.1), 0.32, -1, 0.18, 0.16, 0x199fa1, 0x35decd, 0xd4fff2)
	end
end
function Works.nimbus(m)
	local f = at() * angle(math.rad(64), 0, 0)
	for _, r in { 4.2, 4.62, 5.61 } do
		for i = 1, 4 do
			m:turn(f, 16, { { r + 0.18, 0, brass, gold }, { r, 0.16, ivory, gold }, { r - 0.11, 0.02, brass } }, pi * 0.46, i * pi / 2 + 0.063)
		end
	end
	for i = 1, 24 do
		local g = f * angle(0, i * pi / 12, 0) * at(0, 0, 4.91)
		m:leaf(g, 0.22, if i % 3 == 0 then 2.87 else 1.28, 0.28, 0.03, brass, gold, ivory)
		m:leaf(g * at(0, 0, 0.37), 0.17, -1.21, 0.19, 0.1, ivory, gold, brass)
	end
end
function Works.window(m)
	local f = at() * angle(pi / 2, 0, 0)
	m:turn(f, 48, { { 7.28, 0, night, pale }, { 6.89, 0.42, brass, gold }, { 6.65, 0.49, lapis }, { 0, 0.49, night } })
	for i = 1, 12 do
		local g = f * angle(0, i * pi / 6, 0)
		m:leaf(g * at(0, 0.51, 0.64), 1.49, 5.94, 0.18, 0.01, 0x413984, 0x286ac1, 0x3bdbf6)
		m:leaf(g * at(0, 0.77, 1.09), 0.87, 4.53, 0.15, 0.01, 0x125eb5, 0x359ccc, 0xf1e5e8)
		m:rod(g * v(0, 0.56, 0.5), g * v(0, 0.61, 6.63), 0.062, 0.083, brass, gold, 4)
	end
	m:turn(f * at(0, 0.67, 0), 12, { { 1.49, 0, brass, gold }, { 1.33, 0.51, 0x31d0ec, 0xc4fffc }, { 0, 0.76, 0xfffbde } })
end
function Works.wing(m)
	for i = 1, 5 do
		local g = at(0, 0, 0) * angle(0, i * 0.148, 0)
		m:turn(g, 22, { { 13.8, 0.01, brass, gold }, { 13.65, 0.04, gold, brass }, { 13.48, 0.02, gold } }, 0.79, i * 1.2566)
	end
	for i = 1, 48 do
		local f = angle(0, i * pi / 24, 0) * at(0, 0.03, 14)
		m:leaf(f, 0.23, if i % 4 == 0 then 1.58 else 0.57, 0.05, 0.01, brass, gold, ivory)
	end
end
function Works.sconce(m)
	m:block(at(0, 0.32, 0), 4.4, 0.64, 4.4, night, stone, 0.33)
	m:block(at(0, 0.77, 0), 4.1, 0.28, 4.1, brass, gold, 0.42)
	m:block(at(0, 2.12, 0), 3.8, 2.45, 3.8, lapis, stone, 0.43)
	m:block(at(0, 3.44, 0), 4, 0.25, 4, brass, gold, 0.44)
	m:block(at(0, 3.83, 0), 4.29, 0.57, 4.29, stone, pale, 0.48)
	m:turn(at(0, 4.16, 0), 8, { { 1.7, 0, brass, gold }, { 1.44, 0.13, lapis }, { 0, 0.14, stone } })
end
function Works.arch(m)
	-- An open crown at each doorway keeps the through-path visible from above.
	for _, s in { -1, 1 } do
		local k = at(4.84 * s, 0, 0)
		m:turn(k, 8, {
			{ 1.36, 0, night, stone },
			{ 1.32, 1.03, brass, gold },
			{ 0.92, 1.36, lapis, stone },
			{ 0.85, 8.92, brass, gold },
			{ 1.27, 9.23, lapis, pale },
			{ 1.53, 10.2, brass, gold },
			{ 1.51, 10.44, stone },
			{ 0, 10.45, lapis },
		})
		m:turn(k, 6, { { 1.16, 10.45, lapis, vinyl }, { 0.58, 12.11, brass, gold }, { 0.52, 12.4, brass, ivory }, { 0, 13.67, ivory } })
		for _, side in { -1, 1 } do
			local prev
			for i = 0, 6 do
				local d = i * pi / 12
				local pos = v(4.51 * math.cos(d) * s, 7.61 + math.sin(d) * 3.89, side * 1.02)
				if prev then
					m:rod(prev, pos, 0.48, 0.48, lapis, stone, 5)
					m:rod(prev + v(0, 0.43, 0), pos + v(0, 0.43, 0), 0.12, 0.12, brass, gold, 4)
				end
				prev = pos
			end
		end
	end
	m:turn(
		at(0, 11.24, 0),
		8,
		{ { 0.32, 0, brass, gold }, { 1.38, 0.85, lapis, stone }, { 1.21, 1.31, brass, gold }, { 0.74, 1.53, 0x078e9e, 0x8ffbfe }, { 0, 3.13, ivory } }
	)
end
function Works.cargo(m)
	for i = -2, 2 do
		m:block(at(i * 0.59, 1.5, 0), 0.58, 3, 3, 0x421c2a, if i % 2 == 0 then 0xa55840 else 0x78403a, 0.036)
	end
	for _, s in { -1, 1 } do
		m:block(at(1.06 * s, 1.5, 0), 0.32, 3.15, 3.16, night, lapis)
		m:block(at(1.06 * s, 3.1, 0), 0.24, 0.05, 3.14, brass, 0xb8794d)
		m:block(at(0, 1.5, s * 1.53), 3.04, 0.28, 0.17, 0x633140, brass)
	end
end
function Works.aureole(m)
	local f = at() * angle(math.rad(64), 0, 0)
	for i = 1, 8 do
		m:turn(f, 8, { { 3.83, 0, 0x0c86da, 0x55f6ff }, { 3.71, 0.07, 0x74f4ff, 0x0b9cea }, { 3.66, 0, 0x105db3 } }, 0.66, i * pi / 4 + 0.062)
		local cf = f * angle(0, i * pi / 4, 0) * at(0, 0, 4.03)
		m:leaf(cf, 0.15, 0.74, 0.09, 0.04, 0x13699a, 0x2be6f1, 0xffedbc)
	end
end
return Works
