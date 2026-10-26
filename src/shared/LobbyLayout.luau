--!strict
-- ロビーの建築・復活・かかしの座標を共通化する。
local Layout = {}
local AdminLayout = require("./AdminLayout")
Layout.PracticeCenter = Vector3.new(0, 0, 330)
Layout.SortiePosition = Vector3.new(0, 0, -225)
Layout.RoomDepth, Layout.RoomGap = 46, 12
Layout.RoomOffsetZ = 60
Layout.HonorMinZ, Layout.HonorMaxZ = -221, -174
Layout.RoomPitch = Layout.RoomDepth + Layout.RoomGap
function Layout.roomCenter(index: number): Vector3
	return Vector3.new(if index <= 8 then -126 else 126, 0, (-3.5 + ((index - 1) % 8)) * Layout.RoomPitch + Layout.RoomOffsetZ)
end
function Layout.roomEntrance(index: number): Vector3
	local c = Layout.roomCenter(index)
	-- 大広間の壁の開口（部屋の中心と同じ高さ）。大広間から短い入口の通路を抜けて、まっすぐ部屋へ入る（#173）
	return Vector3.new(if c.X < 0 then -63 else 63, 0, c.Z)
end
-- 会話の範囲（#174）：ロビーの中で、いまいる部屋。部屋の中の通常チャット・近くのボイスは、同じ部屋の人にしか届かない。
-- 部屋の外（大広間・練習室など）はまとめて "hall"
function Layout.zoneOf(pos: Vector3): string
	if AdminLayout.contains(pos) then
		return "admin"
	end
	for i = 1, 16 do
		local c = Layout.roomCenter(i)
		local inner = math.abs(pos.X) >= 95 and math.abs(pos.X) <= 161 and (pos.X < 0) == (c.X < 0)
		if inner and math.abs(pos.Z - c.Z) < Layout.RoomDepth / 2 then
			return "room" .. i
		end
	end
	return "hall"
end

return Layout
