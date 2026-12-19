--!strict
-- Coordinates are pixels relative to a BillboardGui's projected head anchor.
local Layout = {}
export type Box = { l: number, t: number, r: number, b: number }
export type Slot = { box: Box, rise: number, edge: number, full: boolean, shift: number }
local function vacant(box: Box, taken: { Box }): boolean
	for _, r in taken do
		if box.r + 2 > r.l and box.l - 2 < r.r and box.b + 2 > r.t and box.t - 2 < r.b then
			return false
		end
	end
	return true
end
function Layout.reserve(taken: { Box }, x: number, y: number, width: number, edge: number, hp: number, viewport: Vector2, own: boolean): Slot?
	local top = if own then hp else 3
	for step = 1, 9 do
		local full = step <= 2
		local size = if full then edge else math.floor(edge * 0.72)
		local span = if full then width else size
		local extra = if full and not own then hp else 0
		local rise = top
		if step == 2 then
			rise += edge + hp + 4
		elseif step > 3 and step <= 5 then
			rise += (step - 3) * (size + 4)
		end
		local shift = 0
		if step > 5 then
			shift = if step % 2 == 0 then -edge * 1.22 else edge * 1.22
			if step > 7 then
				rise = -size
			end
		end
		local box = { l = x + shift - span / 2, t = y - rise - size - extra, r = x + shift + span / 2, b = y - rise + (if own then hp else 0) }
		if own or (box.l >= 0 and box.r <= viewport.X and box.t >= 0 and box.b <= viewport.Y and vacant(box, taken)) then
			table.insert(taken, box)
			return { box = box, rise = rise, edge = size, full = full, shift = shift }
		end
	end
	return nil
end
return Layout
