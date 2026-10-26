--!strict
local Layout = {}
Layout.Center = Vector3.new(1500, 0, 0)
Layout.FastWalkSpeed = 64
Layout.Size = Vector3.new(600, 36, 1000)
Layout.Spawn = Layout.Center + Vector3.new(0, 4, 16)
Layout.Portal = Layout.Center + Vector3.new(-24, 5, -24)
Layout.Account = Layout.Center + Vector3.new(-12, 1.5, -24)
Layout.Chat = Layout.Center + Vector3.new(12, 2, -24)
Layout.Practice = Layout.Center + Vector3.new(0, 0, 42)
Layout.HallDoor = Vector3.new(24, 5, 214)
function Layout.showcasePosition(index: number): Vector3
	return Layout.Center + Vector3.new(80, 1, -100 + (index - 1) * 80)
end
function Layout.doorFor(kind: any): Vector3
	return if kind ~= nil then Vector3.new(0, 5, 18) else Layout.HallDoor
end
function Layout.contains(pos: Vector3): boolean
	local d = pos - Layout.Center
	return math.abs(d.X) < Layout.Size.X / 2 + 10 and math.abs(d.Z) < Layout.Size.Z / 2 + 10 and math.abs(d.Y) < 150
end
return Layout
