--!strict
-- 城のランダムマップ生成（設計書 4.6）。
--  固定部分：象徴の部屋（最上段の中央）、スタート地点（最下段の外側 = y=0 の行）、外側の城壁
--  ランダム部分：その間の通路（マス目の間の壁のあり・なし、門、高台、広間）
-- 生成後にチェックし、条件を満たさなければ作り直す。乱数の種（seed）が同じなら同じ城になる。

local Config = require("./Config")
local Rng = require("./Rng")

export type EdgeType = "open" | "gate"
export type Feature = "corridor" | "railed" | "hall" | "highground" | "symbol"

export type Cell = {
	x: number,
	y: number,
	feature: Feature,
}

export type Stats = {
	distance: number,
	routes: number,
	gates: number,
	highGrounds: number,
	branches: number,
	bridges: number,
}

export type Params = {
	width: number,
	height: number,
	extraOpeningRatio: number,
	minRoutes: number,
	minDistance: number,
	maxDistance: number,
	minGates: number,
	minHighGrounds: number,
	minBranches: number,
	maxAttempts: number,
}

export type Map = {
	seed: number,
	attempt: number, -- 何回目で条件を満たしたか（0 = 保険の形）
	width: number,
	height: number,
	cells: { [number]: Cell }, -- index = (y-1)*width + x
	edges: { [string]: EdgeType },
	entrances: { number }, -- スタート地点とつながる最下段の x
	symbol: { x: number, y: number },
	stats: Stats,
}

local MapGen = {}

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

function MapGen.defaultParams(): Params
	local m = Config.Map
	return {
		width = m.Width,
		height = m.Height,
		extraOpeningRatio = m.ExtraOpeningRatio,
		minRoutes = m.MinRoutes,
		minDistance = m.MinDistance,
		maxDistance = m.MaxDistance,
		minGates = m.MinGates,
		minHighGrounds = m.MinHighGrounds,
		minBranches = m.MinBranches,
		maxAttempts = m.MaxAttempts,
	}
end

function MapGen.edgeKey(x1: number, y1: number, x2: number, y2: number): string
	if y1 > y2 or (y1 == y2 and x1 > x2) then
		x1, y1, x2, y2 = x2, y2, x1, y1
	end
	return `{x1},{y1}|{x2},{y2}`
end

function MapGen.edge(map: Map, x1: number, y1: number, x2: number, y2: number): EdgeType?
	return map.edges[MapGen.edgeKey(x1, y1, x2, y2)]
end

function MapGen.cell(map: Map, x: number, y: number): Cell?
	if x < 1 or x > map.width or y < 1 or y > map.height then
		return nil
	end
	return map.cells[(y - 1) * map.width + x]
end

-- 通れる隣のマス。y=0 はスタート地点（1つのノードとして扱う）
local function neighbors(map: Map, x: number, y: number): { { number } }
	local result = {}
	if y == 0 then
		for _, ex in map.entrances do
			table.insert(result, { ex, 1 })
		end
		return result
	end
	for _, d in DIRS do
		local nx, ny = x + d[1], y + d[2]
		if ny == 0 then
			if map.edges[MapGen.edgeKey(x, y, nx, ny)] then
				table.insert(result, { 0, 0 })
			end
		elseif nx >= 1 and nx <= map.width and ny >= 1 and ny <= map.height then
			if map.edges[MapGen.edgeKey(x, y, nx, ny)] then
				table.insert(result, { nx, ny })
			end
		end
	end
	return result
end

function MapGen.degree(map: Map, x: number, y: number): number
	return #neighbors(map, x, y)
end

local function nodeId(width: number, x: number, y: number): number
	if y == 0 then
		return 0
	end
	return (y - 1) * width + x
end

-- スタート地点から象徴までの最短のマス数（到達できなければ math.huge）
function MapGen.shortestDistance(map: Map): number
	local w = map.width
	local target = nodeId(w, map.symbol.x, map.symbol.y)
	local dist: { [number]: number } = { [0] = 0 }
	local queue = { { 0, 0 } }
	local head = 1
	while head <= #queue do
		local cur = queue[head]
		head += 1
		local cid = nodeId(w, cur[1], cur[2])
		if cid == target then
			return dist[cid]
		end
		for _, n in neighbors(map, cur[1], cur[2]) do
			local nid = nodeId(w, n[1], n[2])
			if dist[nid] == nil then
				dist[nid] = dist[cid] + 1
				table.insert(queue, n)
			end
		end
	end
	return math.huge
end

-- スタート地点から象徴までの「通路を共有しない」ルートの本数（最大流、上限 limit）
function MapGen.countRoutes(map: Map, limit: number): number
	local w = map.width
	local target = nodeId(w, map.symbol.x, map.symbol.y)
	-- 無向辺を容量1の双方向辺として扱う
	local flow: { [string]: number } = {}
	local function key(a: number, b: number): string
		return `{a}>{b}`
	end
	local coords: { [number]: { number } } = { [0] = { 0, 0 } }
	for y = 1, map.height do
		for x = 1, w do
			coords[nodeId(w, x, y)] = { x, y }
		end
	end
	local routes = 0
	while routes < limit do
		local prev: { [number]: number } = { [0] = -1 }
		local queue = { 0 }
		local head = 1
		local found = false
		while head <= #queue and not found do
			local cid = queue[head]
			head += 1
			local c = coords[cid]
			for _, n in neighbors(map, c[1], c[2]) do
				local nid = nodeId(w, n[1], n[2])
				-- 残余容量 = 1 - flow(c→n) + flow(n→c)
				local residual = 1 - (flow[key(cid, nid)] or 0) + (flow[key(nid, cid)] or 0)
				if prev[nid] == nil and residual > 0 then
					prev[nid] = cid
					if nid == target then
						found = true
						break
					end
					table.insert(queue, nid)
				end
			end
		end
		if not found then
			break
		end
		local v = target
		while v ~= 0 do
			local u = prev[v]
			if (flow[key(v, u)] or 0) > 0 then
				flow[key(v, u)] -= 1
			else
				flow[key(u, v)] = (flow[key(u, v)] or 0) + 1
			end
			v = u
		end
		routes += 1
	end
	return routes
end

function MapGen.computeStats(map: Map): Stats
	local gates = 0
	for _, t in map.edges do
		if t == "gate" then
			gates += 1
		end
	end
	local highGrounds, branches = 0, 0
	local bridges = 0
	local row = math.floor(map.height / 2)
	for x = 1, map.width do
		if MapGen.edge(map, x, row, x, row + 1) ~= nil then
			bridges += 1
		end
	end
	for _, c in map.cells do
		if c.feature == "highground" then
			highGrounds += 1
		end
		if c.feature ~= "symbol" and MapGen.degree(map, c.x, c.y) >= 3 then
			branches += 1
		end
	end
	return {
		distance = MapGen.shortestDistance(map),
		routes = MapGen.countRoutes(map, 3),
		gates = gates,
		highGrounds = highGrounds,
		branches = branches,
		bridges = bridges,
	}
end

function MapGen.check(map: Map, p: Params): (boolean, string?)
	local s = map.stats
	if s.routes < p.minRoutes then
		return false, "routes"
	elseif s.distance < p.minDistance or s.distance > p.maxDistance then
		return false, "distance"
	elseif s.gates < p.minGates then
		return false, "gates"
	elseif s.highGrounds < p.minHighGrounds then
		return false, "highGrounds"
	elseif s.branches < p.minBranches then
		return false, "branches"
	elseif s.bridges < math.min(2, p.minRoutes) then
		return false, "bridges"
	end
	return true, nil
end

local function newMap(seed: number, attempt: number, p: Params): Map
	local cells: { [number]: Cell } = {}
	for y = 1, p.height do
		for x = 1, p.width do
			cells[(y - 1) * p.width + x] = { x = x, y = y, feature = "corridor" }
		end
	end
	local sx = math.ceil(p.width / 2)
	cells[(p.height - 1) * p.width + sx].feature = "symbol"
	return {
		seed = seed,
		attempt = attempt,
		width = p.width,
		height = p.height,
		cells = cells,
		edges = {},
		entrances = {},
		symbol = { x = sx, y = p.height },
		stats = { distance = 0, routes = 0, gates = 0, highGrounds = 0, branches = 0, bridges = 0 },
	}
end

-- 特徴（門・高台・広間）を置く
local function decorate(map: Map, rng: Rng.Rng, p: Params)
	-- 門：マス同士をつなぐ通路のうち、いくつかを狭くする（入口と象徴の部屋の出入口を優先）
	local openKeys = {}
	local preferred = {}
	for k, t in map.edges do
		if t == "open" then
			local isSymbolDoor = string.find(k, `{map.symbol.x},{map.symbol.y}`, 1, true) ~= nil
			local isEntrance = string.find(k, ",0|", 1, true) ~= nil
			if isSymbolDoor then
				table.insert(preferred, k)
			elseif not isEntrance then
				table.insert(openKeys, k)
			end
		end
	end
	table.sort(openKeys)
	table.sort(preferred)
	rng:shuffle(openKeys)
	for _, k in preferred do
		if rng:chance(0.5) then
			map.edges[k] = "gate"
		end
	end
	local gateCount = rng:int(p.minGates, p.minGates + 3)
	for i = 1, math.min(gateCount, #openKeys) do
		map.edges[openKeys[i]] = "gate"
	end

	-- 高台と広間：象徴の部屋以外。分かれ道（3方向以上）は広間になりやすい
	local candidates = {}
	for y = 1, map.height do
		for x = 1, map.width do
			local c = map.cells[(y - 1) * map.width + x]
			if c.feature ~= "symbol" then
				table.insert(candidates, c)
			end
		end
	end
	rng:shuffle(candidates)
	local highCount = rng:int(p.minHighGrounds, p.minHighGrounds + 2)
	local placedHigh = 0
	for _, c in candidates do
		if placedHigh >= highCount then
			break
		end
		-- 最下段は出撃直後なので避け、行き止まりにも置かない。水路の両側の列にも置かない（階段と橋が重なるため）
		local canalRow = math.floor(map.height / 2)
		if c.y > 1 and c.y ~= canalRow and c.y ~= canalRow + 1 and MapGen.degree(map, c.x, c.y) >= 2 then
			c.feature = "highground"
			placedHigh += 1
		end
	end
	for _, c in candidates do
		if c.feature == "corridor" and MapGen.degree(map, c.x, c.y) >= 3 and rng:chance(0.4) then
			c.feature = "hall"
		end
	end
	-- 手すりで区切った通路。入口と水路・高台の階段には重ねない。
	local railCount = 0
	local canalRow = math.floor(map.height / 2)
	for _, c in candidates do
		if railCount >= 7 then
			break
		end
		if c.feature == "corridor" and c.y > 1 and c.y < map.height and c.y ~= canalRow and c.y ~= canalRow + 1 and MapGen.degree(map, c.x, c.y) >= 2 then
			c.feature = "railed"
			railCount += 1
		end
	end
end

local function generateOnce(seed: number, attempt: number, p: Params): Map
	local rng = Rng.new(seed * 7919 + attempt * 104729)
	local map = newMap(seed, attempt, p)
	local w, h = p.width, p.height
	local sym = map.symbol
	local function isSymbol(x: number, y: number): boolean
		return x == sym.x and y == sym.y
	end

	-- 1) 象徴の部屋以外で迷路（全域木）を作る
	local visited: { [number]: boolean } = {}
	local startX = rng:int(1, w)
	local stack = { { startX, 1 } }
	visited[(1 - 1) * w + startX] = true
	while #stack > 0 do
		local cur = stack[#stack]
		local options = {}
		for _, d in DIRS do
			local nx, ny = cur[1] + d[1], cur[2] + d[2]
			if nx >= 1 and nx <= w and ny >= 1 and ny <= h and not isSymbol(nx, ny) then
				if not visited[(ny - 1) * w + nx] then
					table.insert(options, { nx, ny })
				end
			end
		end
		if #options == 0 then
			table.remove(stack)
		else
			local n = rng:pick(options)
			visited[(n[2] - 1) * w + n[1]] = true
			map.edges[MapGen.edgeKey(cur[1], cur[2], n[1], n[2])] = "open"
			table.insert(stack, n)
		end
	end

	-- 2) 回り道を作るため、壁をいくつか抜く
	for y = 1, h do
		for x = 1, w do
			for _, d in { { 1, 0 }, { 0, 1 } } do
				local nx, ny = x + d[1], y + d[2]
				if nx <= w and ny <= h and not isSymbol(x, y) and not isSymbol(nx, ny) then
					local k = MapGen.edgeKey(x, y, nx, ny)
					if map.edges[k] == nil and rng:chance(p.extraOpeningRatio) then
						map.edges[k] = "open"
					end
				end
			end
		end
	end

	-- 3) 象徴の部屋の出入口：南は必ず、左右は半々
	map.edges[MapGen.edgeKey(sym.x, sym.y, sym.x, sym.y - 1)] = "open"
	local sides = 0
	for _, dx in { -1, 1 } do
		if sym.x + dx >= 1 and sym.x + dx <= w and rng:chance(0.6) then
			map.edges[MapGen.edgeKey(sym.x, sym.y, sym.x + dx, sym.y)] = "open"
			sides += 1
		end
	end
	if sides == 0 then
		local dx = if rng:chance(0.5) then -1 else 1
		map.edges[MapGen.edgeKey(sym.x, sym.y, sym.x + dx, sym.y)] = "open"
	end

	-- Three separated routes prevent a single deployment choke point.
	for _, x in { 1, math.ceil(w / 2), w } do
		if not table.find(map.entrances, x) then
			table.insert(map.entrances, x)
			map.edges[MapGen.edgeKey(x, 0, x, 1)] = "open"
		end
	end
	table.sort(map.entrances)

	decorate(map, rng, p)
	map.stats = MapGen.computeStats(map)
	return map
end

-- 条件を満たす形が作れなかったときの保険：格子状にすべてつなげた城
local function fallback(seed: number, p: Params): Map
	local map = newMap(seed, 0, p)
	local w, h = p.width, p.height
	for y = 1, h do
		for x = 1, w do
			if x < w then
				map.edges[MapGen.edgeKey(x, y, x + 1, y)] = "open"
			end
			if y < h then
				map.edges[MapGen.edgeKey(x, y, x, y + 1)] = "open"
			end
		end
	end
	local sx = map.symbol.x
	-- 象徴の部屋の横は閉じ、南だけを門にする。左右の脇道を分けておく
	map.edges[MapGen.edgeKey(sx, h, sx, h - 1)] = "gate"
	map.edges[MapGen.edgeKey(sx - 1, h, sx, h)] = "gate"
	map.edges[MapGen.edgeKey(sx, h, sx + 1, h)] = nil
	map.edges[MapGen.edgeKey(1, 3, 1, 4)] = "gate"
	map.edges[MapGen.edgeKey(w, 5, w, 6)] = "gate"
	map.entrances = { 1, sx, w }
	for _, x in map.entrances do
		map.edges[MapGen.edgeKey(x, 0, x, 1)] = "open"
	end
	map.cells[(3 - 1) * w + 2].feature = "highground"
	map.cells[(6 - 1) * w + (w - 1)].feature = "highground"
	map.cells[(2 - 1) * w + sx].feature = "railed"
	map.stats = MapGen.computeStats(map)
	return map
end

function MapGen.generate(seed: number, params: Params?): Map
	local p = params or MapGen.defaultParams()
	for attempt = 1, p.maxAttempts do
		local map = generateOnce(seed, attempt, p)
		if MapGen.check(map, p) then
			return map
		end
	end
	return fallback(seed, p)
end

-- デバッグ用の文字の地図（上が象徴、下がスタート地点）
function MapGen.toAscii(map: Map): string
	local lines = {}
	local symbols = { corridor = " ", railed = "=", hall = "H", highground = "^", symbol = "@" }
	for y = map.height, 1, -1 do
		local top = "+"
		local mid = "|"
		for x = 1, map.width do
			local up = if y < map.height then MapGen.edge(map, x, y, x, y + 1) else nil
			top ..= (if up == "open" then "   " elseif up == "gate" then " = " else "---") .. "+"
			local c = map.cells[(y - 1) * map.width + x]
			mid ..= ` {symbols[c.feature]} `
			local right = if x < map.width then MapGen.edge(map, x, y, x + 1, y) else nil
			mid ..= if right == "open" then " " elseif right == "gate" then ":" else "|"
		end
		table.insert(lines, top)
		table.insert(lines, mid)
	end
	local bottom = "+"
	for x = 1, map.width do
		bottom ..= (if table.find(map.entrances, x) then " S " else "---") .. "+"
	end
	table.insert(lines, bottom)
	return table.concat(lines, "\n")
end

return MapGen
