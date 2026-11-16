--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local castle = R.Instance.new("Folder")
castle.Name, castle.Parent = "Castle", rt.workspace
local props = R.Instance.new("Folder")
props.Name, props.Parent = "Props", castle
local fountain = R.Instance.new("Part")
fountain.Name = "FountainCollider"
fountain.Size = R.Vector3.new(16, 24, 16)
fountain.CFrame = R.CFrame.new(0, 12, 0)
fountain.Anchored, fountain.CanCollide, fountain.CanQuery = true, true, false
fountain.Parent = props
local railings = R.Instance.new("Folder")
railings.Name, railings.Parent = "Railings", castle
local rail = R.Instance.new("Part")
rail.Name, rail.Size, rail.CFrame = "LowCanalRail", R.Vector3.new(0.5, 2.5, 16), R.CFrame.new(0, 1.25, 80)
rail.Anchored, rail.CanCollide, rail.Parent = true, true, railings
local navigation = rt.requireInstance(rt.game.ServerScriptService.Battle.BotNavigation)
for _, dir in { 1, -1 } do
	local from = R.Vector3.new(-24 * dir, 3, 0)
	local goal = R.Vector3.new(24 * dir, 3, 0)
	local state = {}
	local detoured = false
	for tick = 1, 100 do
		local nextPoint = navigation.next(state, from, goal, tick * 0.3)
		if not nextPoint then
			break
		end
		local delta = R.Vector3.new(nextPoint.X - from.X, 0, nextPoint.Z - from.Z)
		assert(delta.Magnitude > 0, "停止位置ではなく次の経路点が返る")
		local step = delta.Unit * math.min(delta.Magnitude, 3)
		local p = { FilterDescendantsInstances = { fountain }, RespectCanCollide = true }
		assert(not rt.workspace:Raycast(from, step, p), "噴水の透明な壁を通り抜けない")
		from += step
		detoured = detoured or math.abs(from.Z) >= 10
		if (goal - from).Magnitude < 3 then
			break
		end
	end
	assert((goal - from).Magnitude < 3 and detoured, "どちらの向きからも噴水を迂回して到着する")
end
local safe = navigation.safeGoal(R.Vector3.new(-24, 3, 0), R.Vector3.new(0, 3, 0))
assert(math.abs(safe.X) >= 10 or math.abs(safe.Z) >= 10, "通れないマス中央を移動先にしない")
local pos, goal, state = R.Vector3.new(-24, 3, 80), R.Vector3.new(24, 3, 80), {}
for tick = 1, 100 do
	local nextPoint = navigation.next(state, pos, goal, tick * 0.3)
	if not nextPoint then
		break
	end
	local delta = R.Vector3.new(nextPoint.X - pos.X, 0, nextPoint.Z - pos.Z)
	local step = delta.Unit * math.min(delta.Magnitude, 3)
	assert(
		not rt.workspace:Raycast(pos - R.Vector3.new(0, 1.5, 0), step, { FilterDescendantsInstances = { rail }, RespectCanCollide = true }),
		"足元の水路柵を通り抜けない"
	)
	pos += step
	if (goal - pos).Magnitude < 3 then
		break
	end
end
assert((goal - pos).Magnitude < 3, "頭の高さより低い水路柵も迂回して到着する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 守備兵の噴水迂回・衝突半径・左右からの到着・通れない中央の回避")
