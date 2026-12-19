--!nonstrict
-- Foot soldiers: split pauldrons, a recessed visor and lapped steel over mail.
-- Local y = 0 is the centre of the corresponding animated R15 limb.
local Works = {}
local v, at, angle = Vector3.new, CFrame.new, CFrame.Angles
local pi = math.pi
local recess, mail, slate, steel, silver, white = 0x060d21, 0x121934, 0x222d55, 0x394971, 0x788cba, 0xc7d6e1
local leather, brass, gold = 0x381932, 0x834326, 0xd39145
function Works.sallet(m)
	local f = angle(0, pi / 12, 0)
	m:turn(f, 12, {
		{ 0.46, -0.63, recess, mail },
		{ 0.57, -0.44, mail, recess },
		{ 0.57, 0.18, slate, steel },
		{ 0.57, 0.52, steel, silver },
		{ 0.37, 0.71, steel, white },
		{ 0, 0.81, white },
	})
	-- Flared brim and nasal ridge. The shadowed opening has no skin or eyes.
	m:turn(f, 12, {
		{ 0, 0.11, mail, recess },
		{ 0.87, 0.09, brass, gold },
		{ 0.86, 0.17, slate, silver },
		{ 0.61, 0.46, steel, white },
		{ 0.36, 0.72, silver, white },
		{
			0,
			0.79,
			white,
		},
	})
	m:turn(f, 12, { { 0.53, -0.52, slate, steel }, { 0.69, -0.19, steel, silver }, { 0.68, -0.14, brass, gold }, { 0.57, -0.14, recess } })
	for _, s in { -1, 1 } do
		m:quad(v(0, 0.77, 0.23), v(0.083 * s, 0.69, -0.23), v(0.095 * s, 0.16, -0.84), v(0, 0.19, -0.91), brass, brass, gold, white)
		m:quad(v(0, 0.19, -0.91), v(0.095 * s, 0.16, -0.84), v(0.059 * s, -0.25, -0.66), v(0, -0.36, -0.73), gold, brass, brass, gold)
		for i = 1, 3 do
			local x = i * 0.107 * s
			m:rod(v(x, -0.37, -0.604 + 0.022 * i), v(x, -0.21, -0.68 + 0.024 * i), 0.018, 0.033, mail, recess, 3)
		end
	end
	m:turn(at(0, 0.8, 0.05), 6, { { 0.21, -0.09, brass, gold }, { 0.13, 0.078, brass, white }, { 0, 0.21, gold } })
end
function Works.cuirass(m)
	m:turn(angle(0, pi / 10, 0), 10, {
		{ 0.68, -0.9, mail, leather },
		{ 0.75, -0.69, slate, steel },
		{ 0.81, -0.41, brass, gold },
		{ 0.86, -0.31, slate, silver },
		{ 0.92, 0.36, steel, white },
		{ 0.75, 0.71, slate, mail },
		{ 0.53, 0.83, brass, gold },
		{ 0.57, 0.96, slate },
		{ 0, 0.91, mail },
	})
	for _, s in { -1, 1 } do
		m:quad(v(0, -0.42, -0.85), v(0.78 * s, 0.24, -0.52), v(0.56 * s, 0.43, -0.72), v(0, -0.13, -1.07), slate, silver, gold, steel)
		m:quad(v(0, 0.04, -1.06), v(0.66 * s, 0.52, -0.71), v(0.48 * s, 0.62, -0.78), v(0, 0.2, -1.09), gold, brass, gold, white)
	end
	m:quad(v(0, 0.67, -0.89), v(0.18, 0.34, -1.04), v(0, -0.11, -1.12), v(-0.18, 0.34, -1.04), gold, brass, gold, white)
end
function Works.fauld(m)
	m:turn(at(), 10, {
		{ 0.96, -0.62, brass, gold },
		{ 0.95, -0.52, slate, steel },
		{ 0.84, -0.17, mail, silver },
		{ 0.77, 0.04, leather, brass },
		{ 0.8, 0.31, leather, mail },
		{
			0.72,
			0.44,
			mail,
		},
	})
	m:block(at(0, 0.16, -0.8), 0.41, 0.34, 0.17, brass, gold, 0.056)
end
function Works.pauldron(m)
	m:turn(at(), 8, { { 0.285, -0.65, leather, mail }, { 0.32, -0.12, slate, steel }, { 0.46, 0.39, mail }, { 0, 0.46, slate } })
	m:turn(at(), 8, {
		{ 0.42, -0.23, slate, steel },
		{ 0.55, -0.1, brass, gold },
		{ 0.52, 0.01, slate, silver },
		{ 0.65, 0.24, brass, gold },
		{ 0.63, 0.35, steel, silver },
		{ 0.45, 0.63, steel, white },
		{ 0.12, 0.72, white },
		{ 0, 0.72, silver },
	})
end
function Works.vambrace(m)
	m:turn(at(), 7, {
		{ 0.33, -0.58, brass, gold },
		{ 0.38, -0.48, slate, silver },
		{ 0.38, 0.13, brass, gold },
		{ 0.43, 0.22, steel, slate },
		{ 0.31, 0.49, mail },
		{
			0,
			0.47,
			mail,
		},
	})
end
function Works.gauntlet(m)
	m:turn(at(), 7, {
		{ 0, -0.46, leather, mail },
		{ 0.29, -0.38, mail, steel },
		{ 0.37, -0.12, slate, silver },
		{ 0.34, 0.19, brass, gold },
		{ 0.41, 0.32, mail },
		{
			0,
			0.32,
			mail,
		},
	})
end
function Works.cuisses(m)
	m:turn(at(), 6, { { 0.31, -0.84, recess, slate }, { 0.34, -0.14, mail, steel }, { 0.45, 0.29, leather, slate }, { 0.33, 0.93, mail } })
end
function Works.greave(m)
	m:turn(at(), 7, {
		{ 0.29, -0.62, brass, gold },
		{ 0.33, -0.52, slate, silver },
		{ 0.42, 0.23, brass, gold },
		{ 0.43, 0.32, slate, steel },
		{ 0.34, 0.63, mail },
		{
			0,
			0.61,
			mail,
		},
	})
	m:quad(v(0, 0.72, -0.27), v(0.33, 0.32, -0.42), v(0, -0.28, -0.48), v(-0.33, 0.32, -0.42), silver, steel, slate, white)
end
function Works.sabaton(m)
	m:block(at(0, -0.17, -0.13), 0.69, 0.37, 1.14, mail, steel, 0.17)
	m:block(at(0, 0.023, -0.06), 0.65, 0.32, 0.85, slate, silver, 0.13)
	m:block(at(0, -0.04, -0.51), 0.63, 0.22, 0.32, brass, gold, 0.08)
end
return Works
