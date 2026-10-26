--!strict
-- Placement direction is selected by input; distance and wall clipping are shared.
local SpellAim = {}
function SpellAim.target(origin: Vector3, direction: Vector3, range: number, obstacles: RaycastParams?): Vector3
	local flat = Vector3.new(direction.X, 0, direction.Z)
	local unit = if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, -1)
	local target = origin + unit * range
	if obstacles then
		local hit = workspace:Raycast(origin, target - origin, obstacles)
		if hit then
			target = hit.Position - unit * 0.5
		end
	end
	return target
end
return SpellAim
