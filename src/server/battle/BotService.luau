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
	idleFrom: Vector3?, -- 11/30（#450）：動けていない時間を測る起点
	idleAt: number?,
	escapeTo: Vector3?, -- 動けなかったときに、いったんずれて出直す先
	escapeUntil: number?,
	spotAngle: number?, -- 11/30（#452）：守るときの先頭のまわりの自分の場所（ときどき変える）
	spotRadius: number?,
	spotAt: number?,
	target: CombatService.Entity?, -- いま狙っている相手（味方が助けに来るときの行き先）
	pushUntil: number?, -- 入口で弓を撃ったあと、弓を引かずに部屋へ進む時刻まで
}

local bots: { Bot } = {}
local spawning = 0
-- 11/30ユーザー（#451）：連携用。戦っている人・兵士と、どの陣営を攻撃している敵か（0.3秒ごとにまとめて作る）。
local fighting: { [CombatService.Entity]: boolean } = {}
local threats: { [CombatService.Entity]: { [string]: boolean } } = {}
local function refreshFights(now: number)
	table.clear(fighting)
	table.clear(threats)
	local window = Config.Match.BotHelpSeconds
	for _, victim in CombatService.allEntities() do
		if victim.alive then
			if now - victim.lastAttackedAt <= window then
				fighting[victim] = true
			end
			for attacker, at in victim.recentDamagers do
				if now - at <= window and attacker.guildId ~= victim.guildId then
					fighting[attacker], fighting[victim] = true, true
					local set = threats[attacker] or {}
					set[victim.guildId] = true
					threats[attacker] = set
				end
			end
		end
	end
	for _, b in bots do
		if b.entity.alive and now < (b.engagedUntil or 0) then
			fighting[b.entity] = true
		end
	end
end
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
	-- 12/2（#457）：職業はその陣営の兵士の数で順に決める（全体の数で決めると、少しずつ出したときに陣営ごとの組み合わせが偏る）
	local own = 0
	for _, b in bots do
		if b.side == side.id then
			own += 1
		end
	end
	local job = if previous then previous.job else jobs[own % #jobs + 1]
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
	local inside = {}
	for _, d in { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 }, { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } } do
		table.insert(inside, Vector3.new(x + d[1] * radius, pos.Y, z + d[2] * radius))
	end
	local goals = inside
	if defending then
		-- 11/28ユーザー（#442）：守る兵士は部屋の中だけでうろうろせず、部屋に入りつつ、
		-- ときどき部屋のすぐ外（入口のマスと、その1つ先のマス）へ出て敵を探してから戻る。
		local outside: { Vector3 } = {}
		for _, d in { { 0, -1 }, { 1, 0 }, { -1, 0 } } do
			local nx, ny = map.symbol.x + d[1], map.symbol.y + d[2]
			if MapGen.edge(map, map.symbol.x, map.symbol.y, nx, ny) then
				local gx, gz = MapGeometry.cellCenter(dims, nx, ny)
				table.insert(outside, Vector3.new(gx, pos.Y, gz))
				for _, e in { { 0, -1 }, { 0, 1 }, { 1, 0 }, { -1, 0 } } do
					local fx, fy = nx + e[1], ny + e[2]
					if not (fx == map.symbol.x and fy == map.symbol.y) and MapGen.edge(map, nx, ny, fx, fy) then
						local hx, hz = MapGeometry.cellCenter(dims, fx, fy)
						-- 1つ先のマスは手前の半分まで（離れすぎない）
						table.insert(outside, Vector3.new((gx + hx) / 2, pos.Y, (gz + hz) / 2))
					end
				end
			end
		end
		if #outside > 0 then
			-- 中→外→中→外…の順。兵ごとに始まりをずらして、全員が同時に外へ出ないようにする。
			goals = {}
			local shift = bot.number or 0
			for i = 1, math.max(#inside, #outside) do
				table.insert(goals, inside[(i + shift - 1) % #inside + 1])
				table.insert(goals, outside[(i + shift - 1) % #outside + 1])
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

-- 象徴の部屋とつながる入口のマスか。
local function nearSymbolRoom(map: MapGen.Map, cx: number?, cy: number?): boolean
	if not cx or not cy or math.abs(cx - map.symbol.x) + math.abs(cy - map.symbol.y) ~= 1 then
		return false
	end
	return if MapGen.edge(map, map.symbol.x, map.symbol.y, cx, cy) then true else false
end

-- 入口のマスと直接つながるマスか（入口で殴られて1マス押し出されたところ）。
local function nextToEntry(map: MapGen.Map, cx: number?, cy: number?): boolean
	if not cx or not cy then
		return false
	end
	for _, d in { { 0, -1 }, { 0, 1 }, { 1, 0 }, { -1, 0 } } do
		local ex, ey = cx + d[1], cy + d[2]
		if not (ex == map.symbol.x and ey == map.symbol.y) and nearSymbolRoom(map, ex, ey) and MapGen.edge(map, cx, cy, ex, ey) then
			return true
		end
	end
	return false
end

-- 守る兵士が集まり・助けに行く範囲（象徴の部屋から BotDefendCells マス以内）。
local function inDefendZone(map: MapGen.Map, dims: MapGeometry.Dims, p: Vector3): boolean
	local x, y = MapGeometry.worldToCell(dims, p.X, p.Z)
	if not x or not y then
		return false
	end
	return math.abs(x - map.symbol.x) + math.abs(y - map.symbol.y) <= Config.Match.BotDefendCells
end

-- 一緒に動く先頭（#443・#451）：accept を満たす味方の人で最も近い人、いなければ番号が最も小さい兵士
-- （accept を満たす兵士を先に選ぶ）。自分が先頭ならnil。
local function leaderOf(bot: Bot, pos: Vector3, accept: (Vector3) -> boolean): CombatService.Entity?
	local e = bot.entity
	local human: CombatService.Entity? = nil
	local humanDistance = math.huge
	for _, ally in CombatService.allEntities() do
		if ally.player and ally.alive and ally.guildId == e.guildId and ally.root then
			local ap = ally.root.Position
			if accept(ap) then
				local d = (ap - pos).Magnitude
				if d < humanDistance then
					human, humanDistance = ally, d
				end
			end
		end
	end
	if human then
		return human
	end
	local first: Bot? = nil
	local firstAccepted = false
	for _, other in bots do
		if other.side == bot.side and other.entity.alive and other.model.Parent then
			local accepted = accept(other.entity.root.Position)
			if first == nil or (accepted and not firstAccepted) or (accepted == firstAccepted and other.number < first.number) then
				first, firstAccepted = other, accepted
			end
		end
	end
	return if first and first ~= bot then first.entity else nil
end

-- 戦っている味方（人・兵士）で最も近い者（#451）。守る範囲の中の味方だけ助けに行く。
local function allyInFight(bot: Bot, map: MapGen.Map, dims: MapGeometry.Dims, pos: Vector3): CombatService.Entity?
	local best: CombatService.Entity? = nil
	local bestDistance = Config.Match.BotHelpRange
	for ally in fighting do
		if ally ~= bot.entity and ally.alive and ally.guildId == bot.entity.guildId and ally.root then
			local ap = ally.root.Position
			local d = (ap - pos).Magnitude
			if d < bestDistance and not MapGeometry.isStartArea(dims, ap.X, ap.Z) and inDefendZone(map, dims, ap) then
				best, bestDistance = ally, d
			end
		end
	end
	return best
end

-- 先頭のまわりの自分の場所。11/30ユーザー（#452）：守るときは動きながらばらけ、でも離れすぎない。
-- 兵ごとの向きを中心に、数秒ごと（着いたらすぐ）先頭から BotSpreadMin〜BotSpreadMax の別の場所へ移り、
-- 近くの味方とは BotSpacing スタッドの間をあける。
local function besideLeader(bot: Bot, leaderPos: Vector3, pos: Vector3?): Vector3
	local now = workspace:GetServerTimeNow()
	local cfg = Config.Match
	local base = (bot.number or 0) * 2.4
	local function spot(): Vector3
		local a, r = bot.spotAngle or base, bot.spotRadius or cfg.BotSpreadMin
		return leaderPos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
	end
	local reached = pos ~= nil and Vector2.new(spot().X - pos.X, spot().Z - pos.Z).Magnitude < 2.5
	if not bot.spotAt or now >= bot.spotAt or reached then
		bot.spotAngle = base + (math.random() * 2 - 1) * 1.1
		bot.spotRadius = cfg.BotSpreadMin + math.random() * (cfg.BotSpreadMax - cfg.BotSpreadMin)
		bot.spotAt = now + 2.5 + math.random() * 2
	end
	local goal = spot()
	if pos then
		local push = Vector3.zero
		for _, other in bots do
			if other ~= bot and other.side == bot.side and other.entity.alive and other.entity.root then
				local op = other.entity.root.Position
				local away = Vector3.new(goal.X - op.X, 0, goal.Z - op.Z)
				local d = away.Magnitude
				if d < cfg.BotSpacing then
					local unit = if d > 0.05 then away.Unit else Vector3.new(math.cos(base), 0, math.sin(base))
					push += unit * (cfg.BotSpacing - d)
				end
			end
		end
		goal += push
		-- 押し出されても先頭から BotSpreadMax より離れない
		local off = Vector3.new(goal.X - leaderPos.X, 0, goal.Z - leaderPos.Z)
		if off.Magnitude > cfg.BotSpreadMax then
			off = off.Unit * cfg.BotSpreadMax
		end
		-- 先頭から見て壁の向こうにならないように（部屋の壁の外へ回り道して離れていかない）
		if off.Magnitude > 0.5 then
			local hit = workspace:Raycast(leaderPos, off, wallParams)
			if hit then
				off = off.Unit * math.max(0, (hit.Position - leaderPos).Magnitude - 2.5)
			end
		end
		goal = leaderPos + off
	end
	return goal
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
					-- 11/30ユーザー（#451）：味方を攻撃している敵を少し近いものとみなし、味方と同じ相手を狙う。
					local threat = threats[other]
					local score = if threat and threat[e.guildId] then d - 15 else d
					if (d < SIGHT or roomIntruder) and (humanPriority or (samePriority and score < bestD)) and lineOfSight(pos, other.root.Position) then
						target, bestD = other, score
					end
				end
			end
		end
	end
	bot.target = target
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
		-- 11/28ユーザー（#443）：攻める兵士は、人（PC）か兵士の先頭に集まって一緒に攻める。
		-- 先頭は、出撃の間にいない味方の人のうち最も近い人。人がいなければ番号が最も小さい兵士。
		local inRoomNow = cx == map.symbol.x and cy == map.symbol.y
		-- 象徴の部屋の近く（入口で押し出されたときなど）では先頭へ引き返さず、部屋を目指し続ける（#444）。
		local flatToSymbol = Vector2.new(built.symbolPosition.X - pos.X, built.symbolPosition.Z - pos.Z).Magnitude
		local closeToRoom = flatToSymbol <= built.dims.cellSize * 1.6
		if not inStart and not inRoomNow and not nearSymbolRoom(map, cx, cy) and not closeToRoom then
			local leader = leaderOf(bot, pos, function(p: Vector3): boolean
				return not MapGeometry.isStartArea(built.dims, p.X, p.Z)
			end)
			if leader then
				local lp = leader.root.Position
				local offset = Vector3.new(((bot.number or 0) % 3 - 1) * 5, 0, ((bot.number or 0) % 2) * 4 + 3)
				local distance = (lp - pos).Magnitude
				-- 先頭より象徴に近い（先に行きすぎた）ときや、離れているときは先頭の近くへ戻る。
				local ahead = (pos - built.symbolPosition).Magnitude + 10 < (lp - built.symbolPosition).Magnitude
				if distance > 14 or ahead then
					local lx, ly = MapGeometry.worldToCell(built.dims, lp.X, lp.Z)
					moveTo = if lx and ly and (lx ~= cx or ly ~= cy) then routeTowards(bot, map, built.dims, pos, lx, ly) or (lp + offset) else lp + offset
				end
			end
		end
	else
		-- 11/30ユーザー（#451）：守る兵士も味方の近くに集まって一緒に戦う。
		-- 守る範囲（象徴の部屋から2マス）の中で戦っている味方がいれば助けに行き、
		-- いなければ先頭（範囲の中の味方の人、いなければ番号が最も小さい兵士）のまわりについて動く。先頭の兵士は巡回する。
		local helping = allyInFight(bot, map, built.dims, pos)
		-- 助けに行くときは、味方の横ではなく味方が戦っている敵のほうへ（壁の陰の敵が見えずに横で立ったままにならない）。
		local foe: CombatService.Entity? = nil
		if helping then
			for _, other in bots do
				if other.entity == helping then
					foe = other.target
				end
			end
			local t = workspace:GetServerTimeNow()
			if not foe and helping.lastAttacker and t - helping.lastAttackedAt <= Config.Match.BotHelpSeconds then
				foe = helping.lastAttacker
			end
			if foe and not (foe.alive and foe.root and inDefendZone(map, built.dims, foe.root.Position)) then
				foe = nil
			end
		end
		local follow = foe or helping or leaderOf(bot, pos, function(p: Vector3): boolean
			return inDefendZone(map, built.dims, p)
		end)
		if follow then
			local lp = follow.root.Position
			local lx, ly = MapGeometry.worldToCell(built.dims, lp.X, lp.Z)
			if (lp - pos).Magnitude > Config.Match.BotGroupRadius and lx and ly and (lx ~= cx or ly ~= cy) then
				moveTo = routeTowards(bot, map, built.dims, pos, lx, ly) or besideLeader(bot, lp, pos)
			else
				moveTo = besideLeader(bot, lp, pos)
			end
		else
			moveTo = patrolGoal(bot, map, built.dims, pos, true)
		end
	end
	if aimAt then
		local dist = (Vector3.new(aimAt.X, 0, aimAt.Z) - Vector3.new(pos.X, 0, pos.Z)).Magnitude
		local dir = Vector3.new(aimAt.X - pos.X, 0, aimAt.Z - pos.Z)
		if dir.Magnitude < 0.01 then
			-- 11/30（#450）：陣営どうしの体はすり抜けるので、相手とぴったり重なることがある。
			-- 向きが決まらず回り込みも下がりもできずに2体とも立ったままになっていたので、兵ごとの向きを使う。
			dir = Vector3.new(math.cos(bot.number or 0), 0, math.sin(bot.number or 0)) * 0.05
		end
		-- 使える技のうち、射程が合うもの
		local now = workspace:GetServerTimeNow()
		local bestSlot: number? = nil
		local bestRange = 0
		-- 11/30（#450）：弓は引く間その場に止まる。攻める兵士が入口のマスか手前にいるとき、守る兵士が集まると
		-- 撃ち続けて部屋へ入れなかったので、1回撃ったら1.5秒は弓を引かずに進む（撃つ・進むを交互に）。
		local pushing = owner ~= bot.side and not inStart and (nearSymbolRoom(map, cx, cy) or nextToEntry(map, cx, cy))
		for slot, id in e.actives do
			local w = Weapons.byId[id]
			local holdBow = pushing and w ~= nil and w.system == "bow" and now < (bot.pushUntil or 0)
			if w and not holdBow and (e.cooldowns[slot] or 0) <= now then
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
			local used = Weapons.byId[e.actives[bestSlot]]
			if pushing and used and used.system == "bow" then
				bot.pushUntil = now + (used.castTime or 0) + 2
			end
		end
		-- 近接職は詰め、遠距離職は距離を取る
		local preferred = if bot.job == "mage" or bot.job == "archer" or bot.job == "gunner" then 30 else 6
		-- 象徴へ攻撃中も室内巡回を続け、遠距離職が室外へ後退しない。
		if target and dist > preferred + 2 then
			-- 相手の真上ではなく少し手前へ（重なって止まらない）。
			moveTo = aimAt - dir.Unit * math.min(4, dist)
		elseif target and dist < preferred - 8 then
			local retreat = pos - dir.Unit * 8
			if cx == map.symbol.x and cy == map.symbol.y then
				local rx, rz = MapGeometry.cellCenter(built.dims, map.symbol.x, map.symbol.y)
				retreat = Navigation.retreat(pos, retreat, Vector3.new(rx, pos.Y, rz), built.dims.cellSize, bot.number or 0)
			end
			moveTo = retreat
		elseif target then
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
	-- 11/28ユーザー（#444）：攻める兵士は、象徴の部屋に入れるところ（部屋の中か入口のマス）にいたら、
	-- 戦闘中でも積極的に部屋へ入り、中にとどまって象徴を削る（部屋の外へ敵を追いかけて出ない）。
	if owner ~= bot.side and not inStart and cx and cy then
		local half = built.dims.cellSize / 2 - 2.5
		local rx, rz = MapGeometry.cellCenter(built.dims, map.symbol.x, map.symbol.y)
		local spot = Vector3.new(rx + ((bot.number or 0) % 3 - 1) * 5, pos.Y, rz + ((bot.number or 0) % 2) * 5)
		if cx == map.symbol.x and cy == map.symbol.y then
			local goal = moveTo or spot
			moveTo = Vector3.new(math.clamp(goal.X, rx - half, rx + half), goal.Y, math.clamp(goal.Z, rz - half, rz + half))
		elseif nearSymbolRoom(map, cx, cy) or nextToEntry(map, cx, cy) then
			-- 覚えている経由地は、押し戻しや戦闘で古くなっていることがある（出撃の間側へ引き返す・壁に向かって止まる）。
			-- 入口のマスでは毎回その場から部屋への道を選び直す。
			-- 入口から1マス押し出されたところでも、遠距離職の「敵から距離を取る」で下がらず、入口へ戻って部屋を目指す。
			bot.checkpoint = nil
			moveTo = nextWaypoint(map, built.dims, pos, map.symbol.x, map.symbol.y) or spot
		end
	end
	-- 11/30ユーザー（#450）：棒立ちの兵士。行き先が遠いのに BotIdleSeconds 秒ほぼ動けていなければ
	-- （道が見つからない・引っかかった）、近くの通れる所へいったんずれてから行き先を選び直す。
	local now = workspace:GetServerTimeNow()
	if moveTo and (moveTo.X ~= moveTo.X or moveTo.Z ~= moveTo.Z) then
		moveTo = nil
	end
	if bot.escapeTo and now < (bot.escapeUntil or 0) then
		moveTo = bot.escapeTo
	end
	local wanted = if moveTo then Vector2.new(moveTo.X - pos.X, moveTo.Z - pos.Z).Magnitude else 0
	local idleFrom = bot.idleFrom
	local inRoom = not inStart and cx == map.symbol.x and cy == map.symbol.y
	local canMove = not e.casting and e.humanoid.WalkSpeed >= 1
	-- 室内では、短い詠唱や今いる所に近い目標への切替だけでは巡回を再開したことにしない。
	-- 実際に動いた距離を追い、弓・詠唱などが終わるまでは回避に切り替えない。
	if not idleFrom or Vector2.new(pos.X - idleFrom.X, pos.Z - idleFrom.Z).Magnitude > 2 or (not inRoom and (not canMove or wanted < 4)) then
		bot.idleFrom, bot.idleAt = pos, now
	elseif canMove and now - (bot.idleAt or now) >= Config.Match.BotIdleSeconds then
		local offsetGoal
		if inRoom then
			local rx, rz = MapGeometry.cellCenter(built.dims, map.symbol.x, map.symbol.y)
			offsetGoal = Navigation.roomStep(pos, Vector3.new(rx, pos.Y, rz), built.dims.cellSize)
		else
			local angle = math.random() * math.pi * 2
			offsetGoal = pos + Vector3.new(math.cos(angle) * 10, 0, math.sin(angle) * 10)
		end
		local escape = Navigation.safeGoal(pos, offsetGoal)
		bot.escapeTo, bot.escapeUntil = escape, now + 2
		bot.checkpoint, bot.navigation = nil, nil
		bot.approach, bot.approachDone = (bot.approach or 1) + 1, false
		bot.patrol, bot.patrolAt = (bot.patrol or 1) + 1, 0
		bot.idleFrom, bot.idleAt = pos, now
		moveTo = escape
	end
	if moveTo then
		local nav: Navigation.State = bot.navigation or {}
		bot.navigation = nav
		local goal = Navigation.safeGoal(pos, moveTo)
		local waypoint = Navigation.next(nav, pos, goal, now)
		if not waypoint and Vector2.new(goal.X - pos.X, goal.Z - pos.Z).Magnitude >= 2 then
			-- 道が見つからなくても立ち止まらず、行き先へまっすぐ向かう（階段の前などで道探しに失敗したとき）。
			waypoint = goal
		end
		if (nav.stuck or 0) >= 2 then
			bot.checkpoint = nil
			bot.approach, bot.approachDone = (bot.approach or 1) + 1, false
			bot.patrol, bot.patrolAt = (bot.patrol or 1) + 1, 0
			nav.stuck, nav.points = 0, nil
		end
		-- 入口で決めた目的地のあとに、前の経路や引っ掛かり回避が部屋の外を指すことがある。
		-- 入室済みの攻め手だけ、最終的に歩く地点も室内に保つ。被弾の押し戻しには触れない。
		if waypoint and owner ~= bot.side and inRoom then
			local rx, rz = MapGeometry.cellCenter(built.dims, map.symbol.x, map.symbol.y)
			local half = built.dims.cellSize / 2 - 2.5
			local x, z = math.clamp(waypoint.X, rx - half, rx + half), math.clamp(waypoint.Z, rz - half, rz + half)
			if x ~= waypoint.X or z ~= waypoint.Z then
				waypoint = Vector3.new(x, waypoint.Y, z)
				nav.points, bot.escapeTo = nil, nil
			end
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

local SpawnPerTick = 4 -- 1回の調整（0.3秒ごと）で作る兵士の数（全陣営の合計）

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
	-- 12/2（#457）：足りない兵士を一度にまとめて作ると、その瞬間だけ重くなる（片側30体で1回の処理が約0.5秒）。
	-- 1回の調整（0.3秒ごと）で全陣営あわせて SpawnPerTick 体までにし、1体ごとに1フレーム休む。足りない分は次の調整で出す。
	-- 出す順は前と同じ（1つの陣営を出し切ってから次の陣営）。兵士の番号で立つ場所や先頭が決まるため、順を変えない。
	local made = 0
	for _, team in teams do
		local desired = Corps.missing(team.humans)
		while made < SpawnPerTick and soldierCount(team.id) < desired do
			if not spawnBot(team) then
				break
			end
			made += 1
			task.wait()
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
			refreshFights(workspace:GetServerTimeNow())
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
