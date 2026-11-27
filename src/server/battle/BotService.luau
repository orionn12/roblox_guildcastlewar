--!strict
-- 10/28: Castle defenders and explicit administrator test opponents.
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MapGen = require(Shared.MapGen)
local MapGeometry = require(Shared.MapGeometry)
local Loadout = require(Shared.Loadout)
local Weapons = require(Shared.Data.Weapons)
local Passives = require(Shared.Data.Passives)
local Jobs = require(Shared.Data.Jobs)

local CombatService = require(game:GetService("ServerScriptService"):WaitForChild("Common").CombatService)
local MatchService = require(script.Parent.MatchService)

local BotService = {}
local Corps = require(Shared.CorpsRules)
local GuardAppearance = require(script.Parent.GuardAppearance)
local SoldierAnimation = require(script.Parent.SoldierAnimation)
local SoldierArmor = require(script.Parent.SoldierArmor)
local Navigation = require(script.Parent.BotNavigation)
local manual = false
local previousOwner: string? = nil
type Side = { id: string, name: string, color: Color3, icon: string?, image: number? }

local SIDES = {
	{ id = "TEST_A", name = "Test Red", color = Color3.fromRGB(200, 60, 60) },
	{ id = "TEST_B", name = "Test Blue", color = Color3.fromRGB(60, 110, 210) },
}
local perSide = 3
local SIGHT = Config.Match.BotSight

type Bot = {
	model: Model,
	entity: CombatService.Entity,
	side: string,
	job: string,
	name: string,
	number: number,
	loadout: Loadout.JobLoadout,
	deaths: number?,
	respawnAt: number?,
	bornAt: number?,
	strafeSign: number?, -- 戦闘中に回り込む向き（1 か -1）
	strafeUntil: number?, -- 回り込む向きを変える時刻
	navigation: Navigation.State?,
	checkpoint: Navigation.Checkpoint?,
	patrol: number?,
	patrolAt: number?,
	approach: number?,
	approachDone: boolean?,
	thinking: boolean?,
	engagedUntil: number?,
	lastCell: { number }?,
	lastEntry: string?,
}

local bots: { Bot } = {}
local spawning = 0
local function trimBudget()
	local allowed = if manual then math.max(0, Config.Server.MaxPlayers - #Players:GetPlayers()) else math.huge
	while #bots > allowed do
		local removed = table.remove(bots)
		assert(removed, "bot budget cannot remove an empty list")
		CombatService.unregister(removed.model)
		removed.model:Destroy()
	end
end
local counter = 0
local allOwned: { [string]: boolean } = {}
for _, w in Weapons.list do
	allOwned[w.id] = true
end
for _, a in Passives.list do
	allOwned[a.id] = true
end

local wallParams = RaycastParams.new()
wallParams.FilterType = Enum.RaycastFilterType.Include

local function refreshParams()
	local castle = workspace:FindFirstChild("Castle")
	wallParams.FilterDescendantsInstances = if castle then { castle:FindFirstChild("Walls") :: Instance } else {}
end

local function countSide(side: string): number
	local n = 0
	for _, p in Players:GetPlayers() do
		if workspace:GetAttribute("PrivateDebugBots") == nil and p:GetAttribute("GuildId") == side then
			n += 1
		end
	end
	for _, b in bots do
		if b.side == side then
			n += 1
		end
	end
	return n
end

local function stillNeeded(side: string): boolean
	local phase = MatchService.getPhase()
	if phase ~= "running" and phase ~= "countdown" then
		return false
	end
	local humans: number? = nil
	for _, team in MatchService.soldierTeams() do
		if team.id == side then
			humans = team.humans
			break
		end
	end
	if humans == nil then
		return false
	end
	local existing = 0
	for _, bot in bots do
		if bot.side == side then
			existing += 1
		end
	end
	return existing < Corps.missing(humans)
end

local function spawnBot(side: Side, deaths: number?, previous: Bot?): boolean
	if not manual and not stillNeeded(side.id) then
		return false
	end
	if manual and #Players:GetPlayers() + #bots + spawning >= Config.Server.MaxPlayers then
		return false
	end
	MatchService.ensureGuild(side.id, side.name, side.color)
	counter += 1
	local jobs = table.clone(Jobs.starterChoices)
	local desired = Corps.missing(MatchService.humanTeams()[side.id] or 0)
	if desired > 1 then
		table.insert(jobs, "healer")
	end
	local job = if previous then previous.job else jobs[(#bots + spawning) % #jobs + 1]
	if not previous and desired <= 1 and job == "healer" then
		job = "warrior"
	end
	local retained = previous ~= nil and previous.job == job
	local lo = if retained and previous
		then { actives = table.clone(previous.loadout.actives), passives = table.clone(previous.loadout.passives) }
		else Loadout.randomStarterKit(job)
	assert(lo, "練習兵の装備")
	spawning += 1
	local ok, model = pcall(function()
		return SoldierArmor.create()
	end)
	spawning -= 1
	if not ok or not model then
		warn("[Bot] モデルを作れませんでした:", model)
		return false
	end
	local m = model :: Model
	-- アバター生成中に統合・満員・試合終了になったら、旧陣営を復活させない。
	if not manual and not stillNeeded(side.id) then
		m:Destroy()
		return false
	end
	if manual and #Players:GetPlayers() + #bots >= Config.Server.MaxPlayers then
		m:Destroy()
		return false
	end
	m.Name = if retained and previous then previous.name else `♟ 兵士{counter}（{Jobs.byId[job].name}）`
	local guardNumber = if retained and previous then previous.number else counter
	m:SetAttribute("GuardNumber", guardNumber)
	local cf = MatchService.spawnCFrameFor(side.id) or CFrame.new(0, 5, 20)
	m:PivotTo(cf + Vector3.new(math.random(-6, 6), 0, math.random(-6, 6)))
	m.Parent = workspace
	SoldierArmor.attach(m)
	local root = m:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root:SetNetworkOwner(nil)
	end
	m:SetAttribute("Defender", true)
	m:SetAttribute(
		"CombatStrength",
		if workspace:GetAttribute("PrivateDebugOwner") ~= nil then Config.Match.TestDefenderStrength else Config.Match.DefenderStrength
	)
	GuardAppearance.apply(m, side.color, side.icon, side.image)
	SoldierAnimation.start(m)
	local entity = CombatService.register(m, {
		player = nil,
		name = m.Name,
		job = job,
		guildId = side.id,
		actives = lo.actives,
		passives = lo.passives,
	})
	entity.guardNumber = guardNumber
	MatchService.decorate(m, side.id, nil, job) -- 頭上の札にボットの職業を出す（2026-10-20：全員ウォーリアーと表示されていた）
	table.insert(bots, {
		model = m,
		number = guardNumber,
		entity = entity,
		side = side.id,
		job = job,
		name = m.Name,
		loadout = { actives = table.clone(lo.actives), passives = table.clone(lo.passives) },
		deaths = deaths or 0,
		bornAt = workspace:GetServerTimeNow(),
		patrol = counter,
		approach = counter,
	})
	return true
end

-- マス目の上の最短経路で、次に向かうマスの中心
local function nextWaypoint(map: MapGen.Map, dims: MapGeometry.Dims, from: Vector3, goalX: number, goalY: number, avoidSymbol: boolean?): Vector3?
	local cx, cy = MapGeometry.worldToCell(dims, from.X, from.Z)
	if not cx or not cy then
		return nil
	end
	local sx, sy = cx :: number, cy :: number
	if sy == 0 then
		-- スタート地点：一番近い入口へ
		local best, bestD = map.entrances[1], math.huge
		for _, ex in map.entrances do
			local x = MapGeometry.cellCenter(dims, ex, 1)
			local d = math.abs(x - from.X)
			if d < bestD then
				best, bestD = ex, d
			end
		end
		local x, z = MapGeometry.cellCenter(dims, best, 1)
		if math.abs(x - from.X) > 3 then
			return Vector3.new(x, from.Y, math.max(from.Z, 4))
		end
		return Vector3.new(x, from.Y, z)
	end
	if sy == map.height + 1 then
		-- 城主の復活広場：目隠しの壁を回り込んで、北の門から象徴の部屋へ
		local symX, symZ = MapGeometry.cellCenter(dims, map.symbol.x, map.symbol.y)
		local northZ = -map.height * dims.cellSize
		if from.Z < northZ - 10 then
			local side = if from.X >= symX then 1 else -1
			if math.abs(from.X - symX) < 8.5 then
				return Vector3.new(symX + side * 10, from.Y, from.Z)
			end
			return Vector3.new(symX + side * 10, from.Y, northZ - 7)
		end
		if math.abs(from.X - symX) > 2 then
			return Vector3.new(symX, from.Y, northZ - 7)
		end
		return Vector3.new(symX, from.Y, symZ)
	end
	if sx == goalX and sy == goalY then
		return nil
	end
	-- BFS
	local key = function(x: number, y: number)
		return y * 100 + x
	end
	local prev: { [number]: number } = { [key(sx, sy)] = -1 }
	local queue = { { sx, sy } }
	local head = 1
	local found = false
	while head <= #queue do
		local c = queue[head]
		head += 1
		if c[1] == goalX and c[2] == goalY then
			found = true
			break
		end
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local nx, ny = c[1] + d[1], c[2] + d[2]
			if nx >= 1 and nx <= map.width and ny >= 1 and ny <= map.height and prev[key(nx, ny)] == nil then
				if MapGen.edge(map, c[1], c[2], nx, ny) and not (avoidSymbol and nx == map.symbol.x and ny == map.symbol.y) then
					prev[key(nx, ny)] = key(c[1], c[2])
					table.insert(queue, { nx, ny })
				end
			end
		end
	end
	if not found then
		return nil
	end
	local k = key(goalX, goalY)
	local start = key(sx, sy)
	while prev[k] ~= start and prev[k] ~= -1 do
		k = prev[k]
	end
	local nx, ny = k % 100, math.floor(k / 100)
	-- マス中央の噴水へ寄せず、実際の障害物回避はNavigationに任せる。
	local x, z = MapGeometry.cellCenter(dims, nx, ny)
	return Vector3.new(x, from.Y, z)
end

local function routeTowards(bot: Bot, map: MapGen.Map, dims: MapGeometry.Dims, pos: Vector3, x: number, y: number, avoidSymbol: boolean?): Vector3?
	local checkpoint: Navigation.Checkpoint = bot.checkpoint or {}
	bot.checkpoint = checkpoint
	return Navigation.checkpoint(checkpoint, `{x}:{y}:{avoidSymbol == true}`, pos, function()
		return nextWaypoint(map, dims, pos, x, y, avoidSymbol) or (if avoidSymbol then nextWaypoint(map, dims, pos, x, y) else nil)
	end)
end

local function patrolGoal(bot: Bot, map: MapGen.Map, dims: MapGeometry.Dims, pos: Vector3, defending: boolean): Vector3
	local x, z = MapGeometry.cellCenter(dims, map.symbol.x, map.symbol.y)
	local radius = dims.cellSize * 0.29
	local goals = {}
	for _, d in { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 }, { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } } do
		table.insert(goals, Vector3.new(x + d[1] * radius, pos.Y, z + d[2] * radius))
	end
	if defending then
		for _, d in { { 0, -1 }, { 1, 0 }, { -1, 0 } } do
			local nx, ny = map.symbol.x + d[1], map.symbol.y + d[2]
			if MapGen.edge(map, map.symbol.x, map.symbol.y, nx, ny) then
				local gx, gz = MapGeometry.cellCenter(dims, nx, ny)
				table.insert(goals, Navigation.safeGoal(pos, Vector3.new(gx, pos.Y, gz)))
			end
		end
	end
	local index = ((bot.patrol or 1) - 1) % #goals + 1
	local goal = goals[index]
	local now = workspace:GetServerTimeNow()
	if (goal - pos).Magnitude < Config.Match.BotPatrolReach or now >= (bot.patrolAt or now + 1) then
		bot.patrol = (bot.patrol or 1) + 1
		bot.patrolAt = now + 8
		goal = goals[index % #goals + 1]
	elseif not bot.patrolAt then
		bot.patrolAt = now + 8
	end
	local gx, gy = MapGeometry.worldToCell(dims, goal.X, goal.Z)
	local cx, cy = MapGeometry.worldToCell(dims, pos.X, pos.Z)
	return if gx and gy and (gx ~= cx or gy ~= cy) then routeTowards(bot, map, dims, pos, gx, gy) or goal else goal
end

local function assaultGoal(bot: Bot, map: MapGen.Map, dims: MapGeometry.Dims, pos: Vector3): Vector3
	local entrances = {}
	for _, d in { { 0, -1 }, { 1, 0 }, { -1, 0 } } do
		local x, y = map.symbol.x + d[1], map.symbol.y + d[2]
		if MapGen.edge(map, map.symbol.x, map.symbol.y, x, y) then
			table.insert(entrances, { x, y })
		end
	end
	if #entrances > 1 and bot.lastEntry then
		local alternatives = {}
		for _, entry in entrances do
			if `{entry[1]}:{entry[2]}` ~= bot.lastEntry then
				table.insert(alternatives, entry)
			end
		end
		if #alternatives > 0 then
			entrances = alternatives
		end
	end
	local cx, cy = MapGeometry.worldToCell(dims, pos.X, pos.Z)
	if #entrances > 0 and not bot.approachDone and not (cx == map.symbol.x and cy == map.symbol.y) then
		local entry = entrances[((bot.approach or 1) - 1) % #entrances + 1]
		if cx == entry[1] and cy == entry[2] then
			bot.approachDone = true
			bot.lastEntry = `{entry[1]}:{entry[2]}`
		else
			local x, z = MapGeometry.cellCenter(dims, entry[1], entry[2])
			return routeTowards(bot, map, dims, pos, entry[1], entry[2], true) or Vector3.new(x, pos.Y, z)
		end
	end
	return patrolGoal(bot, map, dims, pos, false)
end

local function lineOfSight(a: Vector3, b: Vector3): boolean
	return workspace:Raycast(a, b - a, wallParams) == nil
end

local function think(bot: Bot)
	local e = bot.entity
	if not e.alive or MatchService.getPhase() ~= "running" then
		return
	end
	local map, built = MatchService.getMap()
	if not map or not built then
		return
	end
	local pos = e.root.Position
	local owner = MatchService.getOwner()
	local cx, cy = MapGeometry.worldToCell(built.dims, pos.X, pos.Z)
	if owner ~= bot.side and cx == map.symbol.x and cy == map.symbol.y and bot.lastCell then
		local previous = bot.lastCell
		if previous[1] ~= cx or previous[2] ~= cy then
			bot.lastEntry = `{previous[1]}:{previous[2]}`
		end
	end
	if cx and cy then
		bot.lastCell = { cx, cy }
	end
	local inStart = MapGeometry.isStartArea(built.dims, pos.X, pos.Z)
	-- 近くの敵（無敵エリア内の敵は攻撃が効かないので狙わない。自身が無敵エリアにいる間はまず出撃を優先）
	local target: CombatService.Entity? = nil
	local bestD = SIGHT
	if not inStart then
		for _, other in CombatService.allEntities() do
			local retaliating = e.lastAttacker == other and workspace:GetServerTimeNow() - e.lastAttackedAt <= 10
			if
				other.alive
				and other.guildId ~= e.guildId
				and (owner == bot.side or other.guildId == owner or retaliating)
				and CombatService.canSee(e, other)
			then
				local otherInStart = MapGeometry.isStartArea(built.dims, other.root.Position.X, other.root.Position.Z)
				if not (otherInStart and owner ~= other.guildId) then
					local d = (other.root.Position - pos).Magnitude
					local ox, oy = MapGeometry.worldToCell(built.dims, other.root.Position.X, other.root.Position.Z)
					local inRoom = ox == map.symbol.x and oy == map.symbol.y
					-- 11/28ユーザー（#435）：守るときは象徴の部屋のすぐ外（部屋とつながる入口のマス）も索敵する。
					local nearRoom = owner == bot.side
						and ox ~= nil
						and oy ~= nil
						and math.abs(ox - map.symbol.x) + math.abs(oy - map.symbol.y) == 1
						and MapGen.edge(map, map.symbol.x, map.symbol.y, ox, oy)
					local roomIntruder = d < Config.Match.BotRoomSight and ((other.player ~= nil and inRoom) or nearRoom)
					local humanPriority = other.player ~= nil and (not target or target.player == nil)
					local samePriority = not target or (other.player ~= nil) == (target.player ~= nil)
					if (d < SIGHT or roomIntruder) and (humanPriority or (samePriority and d < bestD)) and lineOfSight(pos, other.root.Position) then
						target, bestD = other, d
					end
				end
			end
		end
	end
	local aimAt: Vector3? = nil
	local moveTo: Vector3? = nil
	if target then
		bot.engagedUntil = workspace:GetServerTimeNow() + 3
		aimAt = target.root.Position
	elseif owner ~= bot.side then
		local sp = built.symbolPosition
		if (sp - pos).Magnitude < 16 and not inStart then
			aimAt = sp
		end
		moveTo = assaultGoal(bot, map, built.dims, pos)
		-- 城へ進む味方に、見通せる近距離で合流する。入口/防衛を放置して追い回さない。
		if not inStart and not (cx == map.symbol.x and cy == map.symbol.y) then
			local nearest = 36
			for _, ally in CombatService.allEntities() do
				if ally.player and ally.alive and ally.guildId == e.guildId then
					local ap = ally.root.Position
					local distance = (ap - pos).Magnitude
					if
						distance > 8
						and distance < nearest
						and (ap - built.symbolPosition).Magnitude + 8 < (pos - built.symbolPosition).Magnitude
						and not MapGeometry.isStartArea(built.dims, ap.X, ap.Z)
						and lineOfSight(pos, ap)
					then
						nearest, moveTo = distance, ap + Vector3.new((bot.number % 3 - 1) * 5, 0, 4)
					end
				end
			end
		end
	else
		moveTo = patrolGoal(bot, map, built.dims, pos, true)
	end
	if aimAt then
		local dist = (Vector3.new(aimAt.X, 0, aimAt.Z) - Vector3.new(pos.X, 0, pos.Z)).Magnitude
		local dir = Vector3.new(aimAt.X - pos.X, 0, aimAt.Z - pos.Z)
		-- 使える技のうち、射程が合うもの
		local now = workspace:GetServerTimeNow()
		local bestSlot: number? = nil
		local bestRange = 0
		for slot, id in e.actives do
			local w = Weapons.byId[id]
			if w and (e.cooldowns[slot] or 0) <= now then
				local reach = if w.kind == "self" then 12 elseif w.kind == "place" then 20 else w.range + 2
				if dist <= reach and (w.damage > 0 or math.random() < 0.2) then
					if w.range > bestRange or bestSlot == nil then
						bestSlot, bestRange = slot, w.range
					end
				end
			end
		end
		if bestSlot and CombatService.useSkill(e, bestSlot, dir, aimAt) then
			bot.engagedUntil = workspace:GetServerTimeNow() + 3
		end
		-- 近接職は詰め、遠距離職は距離を取る
		local preferred = if bot.job == "mage" or bot.job == "archer" or bot.job == "gunner" then 30 else 6
		-- 象徴へ攻撃中も室内巡回を続け、遠距離職が室外へ後退しない。
		if target and dist > preferred + 2 then
			moveTo = aimAt
		elseif target and dist < preferred - 8 then
			moveTo = pos - dir.Unit * 8
		elseif target and dir.Magnitude > 0.01 then
			-- 2026-10-20 会社：止まって撃つだけでなく、動きながら戦う。
			-- 相手の周りを回り込み、1.5〜3秒ごとに向きを変える。壁に当たるなら逆へ
			local clock = os.clock()
			if not bot.strafeSign or clock >= (bot.strafeUntil or 0) then
				bot.strafeSign = if math.random() < 0.5 then -1 else 1
				bot.strafeUntil = clock + 1.5 + math.random() * 1.5
			end
			local sign = bot.strafeSign :: number
			local tangent = Vector3.new(-dir.Z, 0, dir.X).Unit * sign
			local radial = if dist > preferred then dir.Unit * 2 else -dir.Unit * 1
			local step = pos + tangent * 7 + radial
			if not lineOfSight(pos, step) then
				bot.strafeSign = -sign
				step = pos - tangent * 7 + radial
			end
			moveTo = step
		end
	end
	if moveTo then
		local nav: Navigation.State = bot.navigation or {}
		bot.navigation = nav
		local goal = Navigation.safeGoal(pos, moveTo)
		local waypoint = Navigation.next(nav, pos, goal, workspace:GetServerTimeNow())
		if (nav.stuck or 0) >= 2 then
			bot.checkpoint = nil
			bot.approach, bot.approachDone = (bot.approach or 1) + 1, false
			bot.patrol, bot.patrolAt = (bot.patrol or 1) + 1, 0
			nav.stuck, nav.points = 0, nil
		end
		e.humanoid:MoveTo(waypoint or pos)
	end
end

-- 各ギルドの最低人数（プレイヤー＋bot）。練習用のコマンドから変える
function BotService.setPerSide(n: number)
	if not manual then
		for _, b in bots do
			CombatService.unregister(b.model)
			b.model:Destroy()
		end
		table.clear(bots)
	end
	manual = true
	perSide = math.clamp(math.floor(n), 0, Config.Server.MaxPlayers / #SIDES)
	trimBudget()
	for _, side in SIDES do
		for i = #bots, 1, -1 do
			local b = bots[i]
			if b.side == side.id and countSide(side.id) > perSide then
				CombatService.unregister(b.model)
				b.model:Destroy()
				table.remove(bots, i)
			end
		end
		local phase = MatchService.getPhase()
		local _, map = MatchService.getMap()
		if map and (phase == "running" or phase == "countdown") then
			while countSide(side.id) < perSide do
				if not spawnBot(side) then
					break
				end
			end
		end
	end
end

local function removeAt(i: number)
	local b = table.remove(bots, i)
	if b then
		CombatService.removePlaceablesOf(b.entity)
		CombatService.unregister(b.model)
		b.model:Destroy()
	end
end

local function soldierCount(side: string): number
	local count = 0
	for _, bot in bots do
		if bot.side == side then
			count += 1
		end
	end
	return count
end

-- 人の入場枠を兵士で消費しない。戦っている余剰兵は戦闘が切れるか死亡してから退場。
local function engaged(bot: Bot, now: number): boolean
	-- 共用の無敵エリアで、別陣営が近くにいるだけなら交戦中ではない。
	return now - bot.entity.lastAttackedAt < 6 or now < (bot.engagedUntil or 0)
end

function BotService.reconcile()
	if manual then
		return
	end
	local t = workspace:GetServerTimeNow()
	local owner = MatchService.getOwner()
	if previousOwner ~= owner then
		for _, b in bots do
			b.navigation, b.checkpoint, b.approachDone, b.patrolAt = nil, nil, false, 0
		end
	end
	previousOwner = owner
	local phase = MatchService.getPhase()
	local teams: { [string]: any } = {}
	if phase == "running" or phase == "countdown" then
		for _, team in MatchService.soldierTeams() do
			teams[team.id] = team
		end
	end
	for i = #bots, 1, -1 do
		local b = bots[i]
		local team = teams[b.side]
		if not team then
			removeAt(i) -- 兵団の統合、無人になった実ギルド、試合終了。
			continue
		end
		local desired = Corps.missing(team.humans)
		local total = soldierCount(b.side)
		if total > desired and (not b.entity.alive or not engaged(b, t)) then
			removeAt(i)
			continue
		end
		if not b.entity.alive or not b.model.Parent then
			if not b.respawnAt then
				local survived = math.floor((t - (b.bornAt or t)) / Config.Match.RespawnSurvivalWindow)
				b.deaths = math.max(0, (b.deaths or 0) - survived) + 1
				b.respawnAt = t
					+ math.min(
						Config.Match.DefenderMaxRespawnSeconds,
						Config.Match.DefenderRespawnSeconds + ((b.deaths or 1) - 1) * Config.Match.DefenderRespawnPenalty
					)
			end
			if t >= b.respawnAt then
				removeAt(i)
				if not spawnBot(team, b.deaths, b) then
					table.insert(bots, i, b)
				end
			end
		end
	end
	local count = 0
	for _, team in teams do
		local desired = Corps.missing(team.humans)
		while soldierCount(team.id) < desired do
			if not spawnBot(team) then
				break
			end
		end
	end
	for _, b in bots do
		if b.side == Corps.Defender then
			count += 1
		end
	end
	workspace:SetAttribute("DefenderCount", count)
	workspace:SetAttribute("SoldierCount", #bots)
end

function BotService.start()
	local configured = workspace:GetAttribute("PrivateDebugBots")
	if typeof(configured) == "number" then
		manual = true
		perSide = math.clamp(math.floor(configured), 0, 24)
	end
	refreshParams()
	MatchService.Reset:Connect(function()
		refreshParams()
		for i = #bots, 1, -1 do
			removeAt(i)
		end
		previousOwner = nil
	end)
	task.spawn(function()
		while true do
			task.wait(0.3)
			if not manual then
				BotService.reconcile()
			else
				trimBudget()
			end
			for i = #bots, 1, -1 do
				local b = bots[i]
				if manual and (not b.entity.alive or not b.model.Parent) then
					local t = workspace:GetServerTimeNow()
					if not b.respawnAt then
						local survived = math.floor((t - (b.bornAt or t)) / Config.Match.RespawnSurvivalWindow)
						b.deaths = math.max(0, (b.deaths or 0) - survived) + 1
						b.respawnAt = t
							+ math.min(
								Config.Match.DefenderMaxRespawnSeconds,
								Config.Match.DefenderRespawnSeconds + ((b.deaths or 1) - 1) * Config.Match.DefenderRespawnPenalty
							)
					end
					if t >= b.respawnAt and (MatchService.getPhase() == "running" or MatchService.getPhase() == "countdown") then
						local deaths, sideId = b.deaths, b.side
						removeAt(i)
						for _, side in SIDES do
							if side.id == sideId then
								if not spawnBot(side, deaths, b) then
									table.insert(bots, i, b)
								end
							end
						end
					end
				elseif b.model.Parent and not b.thinking then
					b.thinking = true
					task.spawn(function()
						local ok, err = pcall(function()
							think(b)
							return ""
						end)
						b.thinking = false
						if not ok then
							warn("[Bot] navigation:", err)
						end
					end)
				end
			end
		end
	end)
	task.spawn(function()
		while true do
			task.wait(Config.Match.RespawnSeconds)
			local phase = MatchService.getPhase()
			if manual and (phase == "running" or phase == "countdown") then
				for _, side in SIDES do
					while countSide(side.id) < perSide do
						if not spawnBot(side) then
							break
						end
						task.wait()
					end
				end
			end
		end
	end)
end

return BotService
