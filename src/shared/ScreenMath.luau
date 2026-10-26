--!strict
-- 画面の計算（数字だけ。テストしやすいように Roblox の型を使わない）

local ScreenMath = {}

-- HUDの距離表示はRoblox標準換算（1スタッド＝0.28m）で統一する。
function ScreenMath.meters(studs: number): number
	return math.floor(studs * 0.28)
end

-- 画面の外にある点（WorldToViewportPoint の x, y, z）へ向かう矢印を、画面の端（余白 margin）に置く位置と向き（度。上向きが 0）
function ScreenMath.edgeArrow(vx: number, vy: number, vz: number, width: number, height: number, margin: number): (number, number, number)
	local cx, cy = width / 2, height / 2
	local dx, dy = vx - cx, vy - cy
	if vz < 0 then
		-- カメラの後ろにあるときは向きが反対になる
		dx, dy = -dx, -dy
	end
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then
		dx, dy, len = 0, -1, 1
	end
	local ux, uy = dx / len, dy / len
	local halfW, halfH = cx - margin, cy - margin
	local scale = math.min(halfW / math.max(math.abs(ux), 1e-3), halfH / math.max(math.abs(uy), 1e-3))
	return cx + ux * scale, cy + uy * scale, math.deg(math.atan2(uy, ux)) + 90
end

return ScreenMath
