--!strict
-- 攻城戦の得点（戦功ポイント）と勝者の決定（設計書 4.5）。
--  勝者：時間切れの時点の城選択中のギルド。または、象徴を壊されずに 10 分守り続けた城主（その時点で勝ち）
--        延長戦はなし。城主が一度も出なければ引き分け
--  戦功：城主である間 1 秒ごとに 1 点、象徴を壊すと 100 点、撃破 1 回で 5 点

local Config = require("./Config")

export type State = {
	owner: string?, -- 城選択中のギルドの ID
	ownerSince: number, -- 保持時間の集計に使う（tick のたびに進む）
	heldSince: number, -- いまの城主になった時刻（壊されるまで変わらない）
	points: { [string]: number },
	holdSeconds: { [string]: number },
	captures: { [string]: number },
	kills: { [string]: number },
}

local Scoring = {}

function Scoring.new(): State
	return { owner = nil, ownerSince = 0, heldSince = 0, points = {}, holdSeconds = {}, captures = {}, kills = {} }
end

local function add(t: { [string]: number }, k: string, v: number)
	t[k] = (t[k] or 0) + v
end

-- 城主の保持時間を now まで進める
function Scoring.tick(s: State, now: number)
	if s.owner then
		local dt = now - s.ownerSince
		if dt > 0 then
			add(s.holdSeconds, s.owner, dt)
			add(s.points, s.owner, dt * Config.Score.PerHoldSecond)
		end
	end
	s.ownerSince = now
end

function Scoring.capture(s: State, guildId: string, now: number)
	Scoring.tick(s, now)
	s.owner = guildId
	s.ownerSince = now
	s.heldSince = now
	add(s.captures, guildId, 1)
	add(s.points, guildId, Config.Score.Capture)
end

-- いまの城主が壊されずに守っている秒数（城主がいなければ 0）
-- 城主がいなくなった（G-6）：空き城に戻す。それまでの保持の得点は残る
function Scoring.abandon(s: State, now: number)
	Scoring.tick(s, now)
	s.owner = nil
	s.ownerSince = now
	s.heldSince = 0
end

-- 不戦勝（G-7）：残ったギルドを勝者にする（占領数には数えない）
function Scoring.forfeitTo(s: State, guildId: string, now: number)
	Scoring.tick(s, now)
	s.owner = guildId
	s.ownerSince = now
end

function Scoring.heldFor(s: State, now: number): number
	if not s.owner then
		return 0
	end
	return math.max(0, now - s.heldSince)
end

-- 10 分守り切ったか
function Scoring.holdWon(s: State, now: number): boolean
	return s.owner ~= nil and Scoring.heldFor(s, now) >= Config.Match.HoldToWinSeconds
end

function Scoring.kill(s: State, guildId: string)
	add(s.kills, guildId, 1)
	add(s.points, guildId, Config.Score.Kill)
end

export type Result = {
	winner: string?, -- nil = 引き分け
	ranking: { { guildId: string, points: number } },
}

-- guildIds：参加したすべてのギルド（得点 0 のギルドも順位に入れる）
function Scoring.finish(s: State, guildIds: { string }, now: number): Result
	Scoring.tick(s, now)
	local ranking = {}
	for _, g in guildIds do
		table.insert(ranking, { guildId = g, points = math.floor(s.points[g] or 0) })
	end
	-- 同点のとき（設計書 11.2 G-14 の仮決定）：占領の回数 → 撃破数 → ギルドID の順で決める
	table.sort(ranking, function(a, b)
		if a.points ~= b.points then
			return a.points > b.points
		end
		local ca, cb = s.captures[a.guildId] or 0, s.captures[b.guildId] or 0
		if ca ~= cb then
			return ca > cb
		end
		local ka, kb = s.kills[a.guildId] or 0, s.kills[b.guildId] or 0
		if ka ~= kb then
			return ka > kb
		end
		return a.guildId < b.guildId
	end)
	return { winner = s.owner, ranking = ranking }
end

return Scoring
