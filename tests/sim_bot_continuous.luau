--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local castle = R.Instance.new("Folder")
castle.Name, castle.Parent = "Castle", rt.workspace
local props = R.Instance.new("Folder")
props.Name, props.Parent = "Props", castle
local obstacle = R.Instance.new("Part")
obstacle.Size, obstacle.CFrame = R.Vector3.new(16, 24, 16), R.CFrame.new(0, 12, 0)
obstacle.Anchored, obstacle.CanCollide, obstacle.Parent = true, true, props
local navigation = rt.requireInstance(rt.game.ServerScriptService.Battle.BotNavigation)
local from, goal = R.Vector3.new(-24, 3, 12), R.Vector3.new(24, 3, 0)
local points = {}
for x = -20, 20, 4 do
	table.insert(points, R.Vector3.new(x, 3, 12))
end
table.insert(points, goal)
local state = { goal = goal, points = points, index = 1, nextPlan = 100 }
local waypoint = assert(navigation.next(state, from, goal, 0.1))
assert((waypoint - from).Magnitude >= 10, "look ahead past short waypoints instead of stopping at each four-stud step")
assert(waypoint.Z >= 10, "lookahead must retain body clearance around the fountain")
local plans = 0
rt.services.PathfindingService = {
	CreatePath = function()
		plans += 1
		error("a usable static route should not be recomputed")
	end,
}
state.nextPlan = 0
navigation.next(state, from + R.Vector3.new(2, 0, 0), goal, 0.4)
assert(plans == 0, "reuse a progressing clear route when its periodic timer expires")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS continuous guard movement: distant clear waypoint, obstacle clearance and route reuse")
