--!strict
-- 城内の実際の衝突を使って移動する。経路は再利用し、進めない場合だけ再探索する。
local Config = require(game.ReplicatedStorage.Shared.Config)
local Navigation = {}
export type State = {
	goal: Vector3?,
	points: { Vector3 }?,
	index: number?,
	nextPlan: number?,
	sampleAt: number?,
	sample: Vector3?,
	stuck: number?,
}
local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end
export type Checkpoint = { target: string?, goal: Vector3? }

-- A physical detour can cross a neighbouring maze cell before reaching its
-- checkpoint. Keep that checkpoint instead of letting BFS send the actor back.
function Navigation.checkpoint(state: Checkpoint, target: string, from: Vector3, compute: () -> Vector3?): Vector3?
	if state.target == target and state.goal and flat(state.goal - from).Magnitude > Config.Match.BotPatrolReach then
		return state.goal
	end
	local goal = compute()
	state.target = target
	state.goal = if goal then Navigation.safeGoal(from, goal) else nil
	return state.goal
end
-- 部屋の端で遠距離職がさらに壁へ下がろうとしたら、内側へ斜めに回り込む。
-- 角にいる場合も両方の壁から離す。実際に歩く経路は通常通り safeGoal と next で探す。
function Navigation.retreat(pos: Vector3, goal: Vector3, center: Vector3, cellSize: number, number: number): Vector3
	local half = cellSize * 0.5 - 4
	local offset = flat(goal - center)
	if math.abs(offset.X) <= half and math.abs(offset.Z) <= half then
		return goal
	end
	local inward = flat(center - pos)
	if inward.Magnitude < 1 then
		return goal
	end
	local tangent = Vector3.new(-inward.Z, 0, inward.X).Unit * (if number % 2 == 0 then 6 else -6)
	local step = flat(pos - center) + inward.Unit * 6 + tangent
	return Vector3.new(center.X + math.clamp(step.X, -half, half), pos.Y, center.Z + math.clamp(step.Z, -half, half))
end

-- 象徴を挟んで反対側へ直進せず、室内の四辺に沿って隣の巡回地点へ移る。
function Navigation.roomStep(pos: Vector3, center: Vector3, cellSize: number): Vector3
	local delta = flat(pos - center)
	local side = cellSize * 0.25
	local x, z = math.clamp(delta.X, -side, side), math.clamp(delta.Z, -side, side)
	if math.abs(delta.X) >= math.abs(delta.Z) then
		z = if z > 0 then -side else side
	else
		x = if x > 0 then -side else side
	end
	return Vector3.new(center.X + x, pos.Y, center.Z + z)
end

local cachedCastle: Instance? = nil
local colliders: { { part: BasePart, x: number, z: number, radius: number } } = {}
local function params(from: Vector3, goal: Vector3): RaycastParams
	local p = RaycastParams.new()
	p.FilterType = Enum.RaycastFilterType.Include
	p.RespectCanCollide = true
	local castle = workspace:FindFirstChild("Castle")
	if castle ~= cachedCastle then
		cachedCastle, colliders = castle, {}
	end
	if castle and #colliders == 0 then
		for _, name in { "Walls", "Props", "Railings", "WaterBarriers", "HighGrounds" } do
			local folder = castle:FindFirstChild(name)
			if folder then
				for _, part in folder:GetDescendants() do
					if part:IsA("BasePart") and part.CanCollide then
						-- 城の地形は試合ごとに生成し、その間は固定。兵士ごとの全件プロパティ読み出しを省く。
						local position = part.Position
						table.insert(colliders, { part = part, x = position.X, z = position.Z, radius = part.Size.Magnitude / 2 + 24 })
					end
				end
			end
		end
	end
	local near: { Instance } = {}
	local x1, x2 = math.min(from.X, goal.X), math.max(from.X, goal.X)
	local z1, z2 = math.min(from.Z, goal.Z), math.max(from.Z, goal.Z)
	for _, bounds in colliders do
		local radius = bounds.radius
		if bounds.x >= x1 - radius and bounds.x <= x2 + radius and bounds.z >= z1 - radius and bounds.z <= z2 + radius then
			table.insert(near, bounds.part)
		end
	end
	p.FilterDescendantsInstances = near
	return p
end
function Navigation.groundGoal(from: Vector3, goal: Vector3): Vector3
	local castle = workspace:FindFirstChild("Castle")
	if not castle then
		return goal
	end
	local surfaces = {}
	for _, name in { "Floors", "HighGrounds" } do
		local folder = castle:FindFirstChild(name)
		if folder then
			table.insert(surfaces, folder)
		end
	end
	if #surfaces == 0 then
		return goal
	end
	local p = RaycastParams.new()
	p.FilterType, p.RespectCanCollide, p.FilterDescendantsInstances = Enum.RaycastFilterType.Include, true, surfaces
	local origin = Vector3.new(goal.X, math.max(from.Y, goal.Y) + 32, goal.Z)
	local hit = workspace:Raycast(origin, Vector3.new(0, -128, 0), p)
	if hit and hit.Normal.Y > 0.5 then
		return Vector3.new(goal.X, hit.Position.Y + Config.Match.BotGroundOffset, goal.Z)
	end
	return goal
end

local function clear(a: Vector3, b: Vector3, p: RaycastParams): boolean
	local delta = flat(b - a)
	if delta.Magnitude < 0.01 then
		return true
	end
	local side = Vector3.new(-delta.Z, 0, delta.X).Unit * Config.Match.BotAgentRadius
	for _, offset in { Vector3.zero, side, -side } do
		if workspace:Raycast(a + offset, delta, p) or workspace:Raycast(a + offset - Vector3.new(0, 1.5, 0), delta, p) then
			return false
		end
	end
	return true
end
function Navigation.safeGoal(from: Vector3, goal: Vector3): Vector3
	local p = params(from, goal)
	local function open(point: Vector3): boolean
		return clear(point - Vector3.new(2, 0, 0), point + Vector3.new(2, 0, 0), p) and clear(point - Vector3.new(0, 0, 2), point + Vector3.new(0, 0, 2), p)
	end
	if open(goal) then
		return goal
	end
	for _, radius in { 8, 12, 16 } do
		local best: Vector3? = nil
		local distance = math.huge
		for i = 0, 7 do
			local angle = i * math.pi / 4
			local point = goal + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
			if open(point) and (point - from).Magnitude < distance then
				best, distance = point, (point - from).Magnitude
			end
		end
		if best then
			return best
		end
	end
	return from
end
-- エンジン経路がまだ生成中/利用不可のときも障害物へ直進しないための局所探索。
local function localPath(from: Vector3, goal: Vector3, p: RaycastParams): { Vector3 }
	local step = Config.Match.BotNavigationStep
	local delta = goal - from
	local minX, maxX = math.floor(math.min(0, delta.X) / step) - 5, math.ceil(math.max(0, delta.X) / step) + 5
	local minZ, maxZ = math.floor(math.min(0, delta.Z) / step) - 5, math.ceil(math.max(0, delta.Z) / step) + 5
	local nodes = { { x = 0, z = 0, cost = 0, score = flat(goal - from).Magnitude, parent = 0 } }
	local open = { 1 }
	local seen: { [string]: number } = { ["0:0"] = 0 }
	local found = 0
	while #open > 0 and #nodes <= Config.Match.BotNavigationNodes do
		local best = 1
		for i = 2, #open do
			if nodes[open[i]].score < nodes[open[best]].score then
				best = i
			end
		end
		local index = assert(table.remove(open, best))
		local n = nodes[index]
		local point = from + Vector3.new(n.x * step, 0, n.z * step)
		if flat(goal - point).Magnitude <= step * 1.5 and clear(point, goal, p) then
			found = index
			break
		end
		for _, d in { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } } do
			local x, z = n.x + d[1], n.z + d[2]
			local cost = n.cost + math.sqrt(d[1] ^ 2 + d[2] ^ 2) * step
			local key = `{x}:{z}`
			if x >= minX and x <= maxX and z >= minZ and z <= maxZ and (seen[key] == nil or cost < seen[key]) then
				local nextPoint = from + Vector3.new(x * step, 0, z * step)
				if clear(point, nextPoint, p) then
					seen[key] = cost
					table.insert(nodes, { x = x, z = z, cost = cost, score = cost + flat(goal - nextPoint).Magnitude, parent = index })
					table.insert(open, #nodes)
				end
			end
		end
	end
	if found == 0 then
		return {}
	end
	local route = { goal }
	while found > 1 do
		local n = nodes[found]
		table.insert(route, 1, from + Vector3.new(n.x * step, 0, n.z * step))
		found = n.parent
	end
	return route
end
function Navigation.next(state: State, from: Vector3, goal: Vector3, now: number): Vector3?
	local p = params(from, goal)
	local distance = flat(goal - from).Magnitude
	if distance < 2 then
		state.stuck = 0
		return nil
	end
	if now >= (state.sampleAt or 0) then
		if state.sample and flat(from - state.sample).Magnitude < 1 then
			state.stuck = (state.stuck or 0) + 1
			state.points, state.nextPlan = nil, 0
		else
			state.stuck = 0
		end
		state.sample, state.sampleAt = from, now + Config.Match.BotStuckSeconds
	end
	if clear(from, goal, p) then
		state.goal, state.points = goal, nil
		return goal
	end
	local current = state.points and state.points[state.index or 1]
	local blocked = current ~= nil and not clear(from, current, p)
	-- A progressing route stays valid on static castle geometry. Replanning every two seconds
	-- can yield in ComputeAsync after the humanoid has already reached its short waypoint.
	if not state.goal or flat(goal - state.goal).Magnitude > 6 or (now >= (state.nextPlan or 0) and (not current or blocked or (state.stuck or 0) > 0)) then
		state.goal, state.nextPlan = goal, now + Config.Match.BotRepathSeconds
		local route: { Vector3 } = {}
		local ok = pcall(function()
			local service = game:GetService("PathfindingService")
			local path = service:CreatePath({ AgentRadius = Config.Match.BotAgentRadius, AgentHeight = 5, AgentCanJump = false, WaypointSpacing = 5 })
			-- The next cell can be six studs below this plateau. Keeping the
			-- actor's current Y leaves the destination floating above its navmesh.
			path:ComputeAsync(from, Navigation.groundGoal(from, goal))
			if path.Status == Enum.PathStatus.Success then
				for _, waypoint in path:GetWaypoints() do
					table.insert(route, waypoint.Position)
				end
			end
		end)
		if not ok or #route == 0 then
			route = localPath(from, goal, p)
		end
		state.points, state.index = route, 1
	end
	local route = state.points or {}
	local index = state.index or 1
	while route[index] and flat(route[index] - from).Magnitude < 3 do
		index += 1
	end
	-- Keep the movement target ahead of the next AI tick, while retaining the same body/foot
	-- collision checks. Never shortcut a corner merely because the engine path is valid.
	for ahead = index + 1, #route do
		local point = route[ahead]
		if flat(point - from).Magnitude > Config.Match.BotMoveLookahead or not clear(from, point, p) then
			break
		end
		index = ahead
	end
	state.index = index
	return route[index]
end
return Navigation
