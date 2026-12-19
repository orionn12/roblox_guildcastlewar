--!nonstrict
local Room = {}
local at, angle = CFrame.new, CFrame.Angles
local M = Enum.Material
local hide = { Hearth = true, HearthOpening = true, Mantel = true, RoundTable = true, RoundTableFoot = true }
local function candles(a, f, s)
	a:place("candles", f, s)
	local fire = a:place("wicks", f, s, nil, M.Neon)
	a:light(fire, 0xff9a3e, 1.23, 11)
	fire.CastShadow = false
end
function Room.draw(a, root)
	local guild = root:GetAttribute("RoomKind") == "guild"
	for _, p in root:GetDescendants() do
		if not p:IsA("BasePart") then
			continue
		end
		local n = p.Name
		if hide[n] then
			a:paint(p)
		elseif n == "Carpet" then
			a:paint(p, if guild then 0x183d57 else 0x721d37, M.Fabric)
		elseif n == "RoomWall" then
			a:paint(p, if guild then 0x383452 else 0x4b374d, M.Brick)
		elseif n == "StoneSurround" or n == "Ground" then
			a:paint(p, 0x58567b, M.Slate)
		elseif n == "MonitorFrame" then
			a:paint(p, 0x885437, M.Wood)
		elseif n == "RecordScreen" then
			a:paint(p, 0x102541)
		elseif n == "RoundChairBack" then
			a:paint(p, if guild then 0x125364 else 0x9a2533, M.Fabric)
		elseif n == "RoundChairSeat" then
			a:paint(p, 0x632736, M.Fabric)
		elseif n == "HearthFire" then
			table.insert(a.changes, function()
				for _, l in p:GetChildren() do
					if l:IsA("Light") then
						l.Brightness, l.Range = 1.87, 20
					end
				end
			end)
		end
	end
	for _, s in { -1, 1 } do
		-- Narrow roof and shaded coping visible beyond the room on wide screens.
		local border = at(s * 31.94, 18.72, 0) * angle(0, -s * math.pi / 2, 0)
		a:place("eaves", border, 1, if guild then 0xc0b7d0 else 0xa98d9c)
		for _, z in { -33, -15, 3, 21 } do
			local edge = at(s * 28.91, 0.12, z) * angle(0, -s * math.pi / 2, 0)
			a:place("stack", edge, 1, if guild then 0xafb9d1 else 0xc3adba)
			a:shade(edge * at(0, 0.045, 1), 1.32)
			a:place("pier", edge * at(8, 0, -0.2), 0.8)
			a:place("standard", edge * at(8, 11.7, 1.89), 0.63)
			a:place("iris", edge * at(6, 0, 2.42), 0.95)
			a:lamp(edge * at(6, 0, 2.53), 0.86)
		end
		if not guild then
			a:place("stack", at(s * 12.01, 0.14, -40.59), 1.07)
			a:place("window", at(s * 22.44, 7.65, -41.32), 0.83, 0x728fbb)
			a:place("iris", at(s * 22.41, 0.13, -38.8), 1.66)
		end
		if not guild or s < 0 then
			a:place("pier", at(s * 6.97, 0, -39.93), 0.62)
			a:place("iris", at(s * 7.21, 0.16, -37.15), 1.03)
			a:lamp(at(s * 7.34, 0.16, -37.37), 0.82)
		else
			a:place("iris", at(6.11, 0.16, -37.3), 0.83)
		end
		candles(a, at(s * 4.4, 6.75, -38.36), 1.11)
		local cf = at(s * 16, 0.15, -22)
		a:place("runnerRug", cf, 1, 0xceadbd)
		a:place("banquet", cf, 1, if s < 0 then 0xbeb7c4 else 0xa7abb7)
		a:shade(cf, 1.41)
		if guild and s == 1 then
			a:place("chart", cf * at(0, -0.41, 0), 1.1)
		elseif s == 1 then
			a:place("journal", cf * at(-0.23, 4.21, 0), 0.98)
		else
			candles(a, cf * at(-0.37, 4.11, 0.12), 1.02)
		end
		for i = -2, 1 do
			a:penumbra(at(s * 26.5, 0.23, 18 * i + 4), 1.75, 4.76, 0.16)
		end
		a:penumbra(at(s * 15.6, 0.243, -39), 4.65, 1.48, 0.17)
		for i = 0, 1 do
			a:place("runner", at(s * 19, 0.15, -19 + i * 38), Vector3.new(1, 1, 38 / 48), 0xb49483)
		end
	end
	a:place("mantel", at(0, 0.125, -40))
	a:place("rose", at(0, 0.164, -19), 0.73, if guild then 0xb4eafe else 0xffc89b)
	a:place("rose", at(0, 0.161, 17), 0.59)
end
return Room
