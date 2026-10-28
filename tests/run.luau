-- Lune で実行するテスト：lune run tests/run.luau
-- Roblox に依存しない計算部分（src/shared）を検査する。

local process = require("@lune/process")

local Config = require("../src/shared/Config")
local Rng = require("../src/shared/Rng")
local MapGen = require("../src/shared/MapGen")
local Balance = require("../src/shared/Balance")
local Loadout = require("../src/shared/Loadout")
local Combat = require("../src/shared/Combat")
local Scoring = require("../src/shared/Scoring")
local MatchRules = require("../src/shared/MatchRules")
local Gacha = require("../src/shared/Gacha")
local Progression = require("../src/shared/Progression")
local ActivityClock = require("../src/shared/ActivityClock")
local Weapons = require("../src/shared/Data/Weapons")
local Armors = require("../src/shared/Data/Armors")
local Passives = require("../src/shared/Data/Passives")
local Jobs = require("../src/shared/Data/Jobs")
local Settings = require("../src/shared/Settings")
local ScreenMath = require("../src/shared/ScreenMath")

local passed, failed = 0, 0
local failures = {}

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failed += 1
		table.insert(failures, `✗ {name}\n    {err}`)
	end
end

local function eq(a: any, b: any, msg: string?)
	if a ~= b then
		error(`{msg or "値が違う"}: 期待 {tostring(b)} / 実際 {tostring(a)}`, 2)
	end
end

local function ok(v: any, msg: string?)
	if not v then
		error(msg or "条件を満たさない", 2)
	end
end

-- 乱数 -------------------------------------------------------------
test("Rng: 同じ種なら同じ列", function()
	local a, b = Rng.new(123), Rng.new(123)
	for _ = 1, 100 do
		eq(a:next(), b:next())
	end
end)

test("Rng: 範囲と偏り", function()
	local r = Rng.new(7)
	local counts = { 0, 0, 0, 0, 0, 0 }
	for _ = 1, 60000 do
		local v = r:int(1, 6)
		ok(v >= 1 and v <= 6, "範囲外")
		counts[v] += 1
	end
	for i = 1, 6 do
		ok(math.abs(counts[i] - 10000) < 600, `偏りが大きい: {i}={counts[i]}`)
	end
end)

-- マップ生成 -------------------------------------------------------
test("MapGen: 同じ種なら同じ城", function()
	local a = MapGen.generate(99)
	local b = MapGen.generate(99)
	eq(MapGen.toAscii(a), MapGen.toAscii(b))
end)

test("MapGen: 種が違えば違う城", function()
	local seen = {}
	local distinct = 0
	for seed = 1, 20 do
		local s = MapGen.toAscii(MapGen.generate(seed))
		if not seen[s] then
			distinct += 1
			seen[s] = true
		end
	end
	ok(distinct >= 18, `違う城が少ない: {distinct}`)
end)

test("MapGen: 500 個の種すべてがチェック条件を満たす", function()
	local p = MapGen.defaultParams()
	local fallbacks = 0
	for seed = 1, 500 do
		local m = MapGen.generate(seed, p)
		local good, why = MapGen.check(m, p)
		ok(good, `seed {seed} が条件外: {why}`)
		if m.attempt == 0 then
			fallbacks += 1
		end
		-- 固定部分
		eq(m.symbol.y, p.height)
		eq(m.cells[(m.symbol.y - 1) * m.width + m.symbol.x].feature, "symbol")
		ok(#m.entrances >= 2, "入口が少ない")
	end
	ok(fallbacks <= 25, `保険の形が多すぎる: {fallbacks}`)
end)

test("MapGen: 保険の形も条件を満たす", function()
	local p = MapGen.defaultParams()
	p.maxAttempts = 0
	local m = MapGen.generate(5, p)
	eq(m.attempt, 0)
	local good, why = MapGen.check(m, p)
	ok(good, `保険の形が条件外: {why}`)
end)

test("MapGen: 全マスにスタート地点から行ける", function()
	for seed = 1, 50 do
		local m = MapGen.generate(seed)
		local seen = { ["0,0"] = true }
		local queue = { { 0, 0 } }
		local head = 1
		local function nbrs(x, y)
			local r = {}
			if y == 0 then
				for _, ex in m.entrances do
					table.insert(r, { ex, 1 })
				end
				return r
			end
			for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local nx, ny = x + d[1], y + d[2]
				if ny >= 1 and ny <= m.height and nx >= 1 and nx <= m.width and MapGen.edge(m, x, y, nx, ny) then
					table.insert(r, { nx, ny })
				end
			end
			return r
		end
		while head <= #queue do
			local c = queue[head]
			head += 1
			for _, n in nbrs(c[1], c[2]) do
				local k = `{n[1]},{n[2]}`
				if not seen[k] then
					seen[k] = true
					table.insert(queue, n)
				end
			end
		end
		for y = 1, m.height do
			for x = 1, m.width do
				ok(seen[`{x},{y}`], `seed {seed}: ({x},{y}) に行けない`)
			end
		end
	end
end)

test("MapGen: ルート数の計算（一本道は 1）", function()
	local p = MapGen.defaultParams()
	p.width, p.height = 3, 3
	local m = {
		seed = 0,
		attempt = 0,
		width = 3,
		height = 3,
		cells = {},
		edges = {},
		entrances = { 2 },
		symbol = { x = 2, y = 3 },
		stats = {},
	}
	for y = 1, 3 do
		for x = 1, 3 do
			m.cells[(y - 1) * 3 + x] = { x = x, y = y, feature = "corridor" }
		end
	end
	m.edges[MapGen.edgeKey(2, 0, 2, 1)] = "open"
	m.edges[MapGen.edgeKey(2, 1, 2, 2)] = "open"
	m.edges[MapGen.edgeKey(2, 2, 2, 3)] = "open"
	eq(MapGen.countRoutes(m :: any, 3), 1)
	eq(MapGen.shortestDistance(m :: any), 3)
	-- 入口を 2 つにし、左回りの道を足すと 2 本
	table.insert(m.entrances, 1)
	m.edges[MapGen.edgeKey(1, 0, 1, 1)] = "open"
	m.edges[MapGen.edgeKey(1, 1, 1, 2)] = "open"
	m.edges[MapGen.edgeKey(1, 2, 1, 3)] = "open"
	m.edges[MapGen.edgeKey(1, 3, 2, 3)] = "open"
	eq(MapGen.countRoutes(m :: any, 3), 2)
end)

test("MapGeometry: マスの中心とワールド座標の往復", function()
	local MapGeometry = require("../src/shared/MapGeometry")
	local d = {
		width = Config.Map.Width,
		height = Config.Map.Height,
		cellSize = Config.Map.CellSize,
		startDepth = Config.Map.StartDepth,
		plazaDepth = Config.Map.PlazaDepth,
	}
	for y = 1, d.height do
		for x = 1, d.width do
			local cx, cz = MapGeometry.cellCenter(d, x, y)
			local rx, ry = MapGeometry.worldToCell(d, cx, cz)
			eq(rx, x)
			eq(ry, y)
			-- マスの端の少し内側も同じマス
			local ex, ey = MapGeometry.worldToCell(d, cx + d.cellSize / 2 - 0.1, cz - d.cellSize / 2 + 0.1)
			eq(ex, x)
			eq(ey, y)
		end
	end
	local sx, sy = MapGeometry.worldToCell(d, 0, d.startDepth / 2)
	eq(sy, 0, "スタート地点は y=0")
	ok(sx ~= nil)
	local ox = MapGeometry.worldToCell(d, 10000, -10)
	eq(ox, nil, "城の外")
end)

-- データ ------------------------------------------------------------
test("データ: 職業のスロットに合う装備が 1 つ以上ある", function()
	for _, job in Jobs.list do
		for _, cat in job.activeSlots do
			local found = false
			for _, w in Weapons.list do
				if w.system == cat then
					found = true
				end
			end
			ok(found, `{job.name}: {cat} の武器がない`)
		end
		for _, t in job.passiveSlots do
			local found = false
			for _, a in Passives.list do
				if a.system == t then
					found = true
				end
			end
			ok(found, `{job.name}: {t} の防具がない`)
		end
	end
end)

test("データ: 職業のスロット数は各 4（設計書の初期値）", function()
	for _, job in Jobs.list do
		eq(#job.activeSlots, 4, job.name .. " 武器")
		eq(#job.passiveSlots, 4, job.name .. " 防具")
	end
end)

test("データ: 武器の必須項目", function()
	for _, w in Weapons.list do
		ok(w.cooldown > 0, w.id .. " cooldown")
		ok(w.castTime >= 0, w.id .. " castTime")
		ok(Weapons.categoryNames[w.category] ~= nil, w.id .. " category")
		if w.kind == "projectile" then
			ok((w.speed or 0) > 0, w.id .. " speed")
		end
		if w.kind == "ground" or w.kind == "place" then
			eq(w.aim, "ground", w.id .. " aim")
		end
		if w.kind == "melee" then
			ok(w.angle ~= nil, w.id .. " angle")
		end
		if w.kind == "place" then
			ok(w.placeKind ~= nil and (w.placeHp or 0) > 0 and (w.duration or 0) > 0, w.id .. " place")
		end
	end
end)

test("Company skill cadence: longer cooldowns and casting on magic", function()
	for _, w in Weapons.list do
		ok(w.cooldown >= 1.5, w.id .. " minimum cadence")
		if w.category == "staff" and not Config.SystemSkills[w.id] and not w.mechanic then
			ok(w.castTime >= Config.Combat.StaffMinimumCast, w.id .. " staff casting")
		elseif w.category == "greatstaff" and not w.mechanic then
			ok(w.castTime >= Config.Combat.GreatstaffMinimumCast, w.id .. " great magic casting")
			ok(w.cooldown >= Config.Combat.GreatstaffMinimumCooldown, w.id .. " great magic cooldown")
		end
		local score = Balance.weaponScore(w)
		ok(score == nil or (score > 0 and score < math.huge), w.id .. " diagnostic score is finite")
	end
end)

test("パッシブ：40種類・正しい系統・同一品の重複で効果が増えない", function()
	eq(#Passives.list, 40)
	for _, p in Passives.list do
		ok(p.value > 0 and p.system ~= nil)
		eq(Loadout.bonus({ p.id, p.id }, p.system, p.effect), p.value)
		eq(Loadout.bonus({ p.id }, "unrelated", p.effect), 0)
	end
end)

-- 装備 --------------------------------------------------------------
test("Loadout: 最初に選べる4職は初期装備で4+4が埋まる", function()
	eq(#Jobs.starterChoices, 4)
	ok(table.find(Jobs.starterChoices, "warrior") ~= nil, "戦士を含む")
	for _, jobId in Jobs.starterChoices do
		local kit = Loadout.starterKit(jobId)
		ok(kit ~= nil, jobId .. " の初期装備がない")
		local owned = {}
		for _, id in kit.actives do
			owned[id] = true
		end
		for _, id in kit.passives do
			owned[id] = true
		end
		eq(#kit.actives, 4, jobId)
		eq(#kit.passives, 4, jobId)
		local fast = 0
		for _, id in kit.actives do
			if Weapons.byId[id].cooldown <= 7 then
				fast += 1
			end
		end
		ok(fast >= 1 or jobId == "healer", jobId .. " has a short initial skill")
		local good, why = Loadout.validate(jobId, kit, owned)
		ok(good, `{jobId}: {why}`)
	end
	eq(Loadout.starterKit("twinblade"), nil, "特殊職は最初に選べない")
end)

test("Loadout: 種類違い・未所持・二重装備は弾く", function()
	local owned = { sword_slash = true, fist_jab = true, sword_spin = true }
	ok(not Loadout.validate("warrior", { actives = { "fist_jab" }, passives = {} }, owned), "種類違い")
	ok(not Loadout.validate("warrior", { actives = { "sword_rush" }, passives = {} }, owned), "未所持")
	ok(not Loadout.validate("warrior", { actives = { "sword_slash", "sword_slash" }, passives = {} }, owned), "二重")
	ok(Loadout.validate("warrior", { actives = { "sword_slash", "", "sword_spin" }, passives = {} }, owned), "正しい装備")
end)

test("Loadout: 能力値の上限", function()
	local s = Loadout.computeStats({ "acc_ward", "acc_ward", "acc_ward", "acc_ward", "acc_ward", "acc_ward", "acc_ward" })
	eq(s.damageReduction, 0, "旧防具は能力値を増やさない")
	local base = Loadout.computeStats({})
	eq(base.maxHp, Config.Character.BaseHp)
	eq(base.speedMultiplier, 1)
end)

-- 戦闘 --------------------------------------------------------------
test("Combat: 向き補正は角度内の一番近い向きの敵へ", function()
	local o = Combat.vec(0, 0)
	local dir = Combat.vec(0, -1)
	local targets = { Combat.vec(10, -10), Combat.vec(2, -20), Combat.vec(0, 30) }
	local d, idx = Combat.aimAssist(o, dir, targets, 30, 60)
	eq(idx, 2)
	ok(math.abs(Combat.len(d) - 1) < 1e-6)
	local _, none = Combat.aimAssist(o, dir, { Combat.vec(0, 30) }, 30, 60)
	eq(none, nil)
	local _, far = Combat.aimAssist(o, dir, { Combat.vec(0, -100) }, 30, 60)
	eq(far, nil)
end)

test("Combat: 扇形の当たり判定", function()
	local o = Combat.vec(0, 0)
	local dir = Combat.vec(1, 0)
	ok(Combat.inArc(o, dir, Combat.vec(5, 1), 8, 90))
	ok(not Combat.inArc(o, dir, Combat.vec(-5, 0), 8, 90))
	ok(Combat.inArc(o, dir, Combat.vec(-5, 0), 8, 360))
	ok(not Combat.inArc(o, dir, Combat.vec(20, 0), 8, 360))
end)

test("Combat: 線分との距離", function()
	eq(Combat.segmentDistance(Combat.vec(0, 0), Combat.vec(10, 0), Combat.vec(5, 3)), 3)
	eq(Combat.segmentDistance(Combat.vec(0, 0), Combat.vec(10, 0), Combat.vec(13, 4)), 5)
end)

test("Combat: ダメージ計算", function()
	eq(Combat.damage(100, 0, 0, 0), 100)
	eq(Combat.damage(100, 0.2, 0.1, 0), 108)
	eq(Combat.damage(100, 0, 0, 0.6), 40)
	eq(Combat.damage(1, 0, 0.4, 0.6), 1)
end)

test("Combat: 状態異常は時間更新・再付与の待ち時間なし", function()
	local state = Combat.newStatusState()
	eq(Combat.applyStatus(state, "stun", 1, 0, 0), 1)
	ok(not Combat.canAct(state, 0.5))
	eq(Combat.applyStatus(state, "stun", 1, 0, 0.5), 1.5)
	eq(Combat.applyStatus(state, "stun", 1, 0, 1.5), 2.5)
	eq(Combat.applyStatus(state, "slow", 2, 1, 0), nil, "耐性100%ではかからない")
	eq(Combat.applyStatus(state, "slow", 2, 0, 0), 2, "耐性0%は本来の時間")
	eq(Combat.speedFactor(state, 0.5), 0)
end)

-- 得点 --------------------------------------------------------------
test("Scoring: 最後の城主が勝者、戦功は保持時間と撃破", function()
	local s = Scoring.new()
	Scoring.capture(s, "A", 100)
	Scoring.kill(s, "B")
	Scoring.capture(s, "B", 400)
	local r = Scoring.finish(s, { "A", "B", "C" }, 500)
	eq(r.winner, "B")
	eq(r.ranking[1].guildId, "A") -- A: 100 + 300 = 400, B: 100 + 100 + 5 = 205
	eq(r.ranking[1].points, 400)
	eq(r.ranking[2].points, 205)
	eq(r.ranking[3].guildId, "C")
	eq(r.ranking[3].points, 0)
end)

test("Scoring: 城主が出なければ引き分け", function()
	local s = Scoring.new()
	local r = Scoring.finish(s, { "A", "B" }, 1200)
	eq(r.winner, nil)
end)

-- 試合のルール ------------------------------------------------------
test("MatchRules: 開始条件", function()
	ok(not MatchRules.canStart({}), "無人では始まらない")
	ok(MatchRules.canStart({ { guildId = "A", players = 1 } }), "1チーム1人でも始まる")
	ok(MatchRules.canStart({ { guildId = "A", players = 1 }, { guildId = "B", players = 2 } }), "3人でも始まる")
	ok(MatchRules.canStart({ { guildId = "A", players = 2 }, { guildId = "B", players = 2 } }), "2 本 4 人で始まる")
end)

test("MatchRules: 人数の上限（部屋の数の上限はない。設計書 11.1b）", function()
	local flags = {}
	for i = 1, 12 do
		table.insert(flags, { guildId = `G{i}`, players = 6, createdAt = i })
	end
	local sel = MatchRules.selectFlags(flags)
	local total = 0
	for _, f in sel do
		total += f.players
	end
	ok(total <= Config.Server.MaxPlayers)
	eq(sel[1].guildId, "G1", "古い順")
	-- 小さな部屋がたくさんあっても、人数の上限までは全部入る（以前の「8 つまで」はやめた）
	local small = {}
	for i = 1, 12 do
		table.insert(small, { guildId = `S{i}`, players = 3, createdAt = i })
	end
	eq(#MatchRules.selectFlags(small), 12)
	local ok12 = MatchRules.canJoin(
		{ remainingSeconds = 600, totalPlayers = 20, flags = { A = 2, B = 2, C = 2, D = 2, E = 2, F = 2, G = 2, H = 2, I = 2, J = 2 } },
		"NEW"
	)
	ok(ok12, "部屋が 10 あっても新しいギルドが途中参加できる")
end)

test("MatchRules: 途中参加", function()
	local b = { remainingSeconds = 600, totalPlayers = 12, flags = { A = 8, B = 3, C = 1 } }
	local good, flag = MatchRules.canJoin(b, "B")
	ok(good)
	eq(flag, "B")
	ok(MatchRules.canJoin(b, "A"), "既存ギルドは人数の偏りに関係なく20人まで入れる")
	local _, merc = MatchRules.canJoin(b, nil)
	eq(merc, "C", "傭兵は最少のフラッグへ")
	local _, newFlag = MatchRules.canJoin(b, "D")
	eq(newFlag, "D", "新しいフラッグ")
	ok(not MatchRules.canJoin({ remainingSeconds = 200, totalPlayers = 2, flags = { A = 1 } }, "A"), "締め切り")
	ok(not MatchRules.canJoin({ remainingSeconds = 900, totalPlayers = 40, flags = { A = 20, B = 20 } }, "A"), "満員")
end)

test("MatchRules: 40人超の新規チーム制限と50人の境界", function()
	local b = { remainingSeconds = 900, totalPlayers = 40, flags = { A = 19, B = 20, tmp_A = 1 } }
	ok(MatchRules.canJoin(b, "NEW"), "40人ちょうどなら新規ギルド可")
	ok(MatchRules.canJoin(b, "tmp_B"), "40人ちょうどなら新規臨時チーム可")
	b.totalPlayers = 41
	b.flags.tmp_A = 2
	local good, _, why = MatchRules.canJoin(b, "NEW")
	ok(not good and why == "join.newTeamClosed", "41人から新規ギルド不可")
	ok(not MatchRules.canJoin(b, "tmp_B"), "新規臨時チームも不可")
	ok(MatchRules.canJoin(b, "A"), "既存19人ギルドへの補充可")
	b.totalPlayers = 49
	b.flags.tmp_A = 10
	ok(MatchRules.canJoin(b, "A"), "49人でも既存19人ギルドへの補充可")
	ok(not MatchRules.canJoin(b, "tmp_A"), "臨時チーム10人は満員")
	local _, merc = MatchRules.canJoin(b, nil)
	eq(merc, "A", "満員臨時チームを傭兵候補から除外")
	b.totalPlayers = 50
	b.flags.A = 20
	local full, _, reason = MatchRules.canJoin(b, "A")
	ok(not full and reason == "join.full", "50人から全参加を拒否")
end)

test("象徴：採用職の初期攻撃が有効で人数による倍率が有限", function()
	eq(Jobs.byId.gunner, nil, "旧追加職を公開しない")
	for _, job in Jobs.list do
		local kit = Loadout.starterKit(job.id)
		local attacks = {}
		for _, id in kit.actives do
			if Weapons.byId[id].damage > 0 then
				table.insert(attacks, Weapons.byId[id])
			end
		end
		local dps = Balance.sustainedDps(attacks, Config.Combat.GlobalCooldown, true)
		ok((dps > 0 or job.id == "healer") and dps < math.huge, job.id .. " の攻撃（回復中心のヒーラーを除く）")
	end
end)

test("MatchRules: 通常チーム20人・臨時10人、傭兵は受け入れチームへ", function()
	eq(MatchRules.maxPerFlag(), 20)
	eq(MatchRules.maxPerFlag("tmp_A"), 10)
	local cap = MatchRules.maxPerFlag()
	local b = { remainingSeconds = 900, totalPlayers = cap + 2, flags = { A = cap, B = 2 } }
	local good, _, why = MatchRules.canJoin(b, "A")
	ok(not good and why == "join.flagFull", "上限のフラッグには入れない")
	local _, merc = MatchRules.canJoin({ remainingSeconds = 900, totalPlayers = 5, flags = { A = 1, B = 4 }, open = { A = false, B = true } }, nil)
	eq(merc, "B", "ギルドのみのフラッグには傭兵は入らない")
end)

-- ガチャ ------------------------------------------------------------
test("Gacha: 確率の表示は合計 100%", function()
	local probs = Gacha.probabilities(Gacha.pool())
	local sum = 0
	for _, p in probs do
		sum += p.percent
		ok(p.percent > 0)
	end
	ok(math.abs(sum - 100) < 1e-6, `合計 {sum}`)
end)

test("Gacha: 排出は均等、重複はポイント", function()
	local pool = Gacha.pool()
	local rng = Rng.new(1)
	local counts = {}
	for _ = 1, 20000 do
		local r = Gacha.roll(pool, {}, function()
			return rng:next()
		end)
		counts[r.id] = (counts[r.id] or 0) + 1
	end
	local expected = 20000 / #pool
	for _, e in pool do
		ok(math.abs((counts[e.id] or 0) - expected) < expected * 0.25, `{e.id} の偏り`)
	end
	local owned = { [pool[1].id] = true }
	local r = Gacha.roll(pool, owned, function()
		return 0
	end)
	ok(r.duplicate)
	eq(r.points, Config.Gacha.DuplicatePoints)
end)

test("Gacha: 交換専用品は出ない。初期装備は出る（選ばなかった職業の装備も手に入る）", function()
	local inPool = {}
	for _, e in Gacha.pool() do
		local w = Weapons.byId[e.id]
		local a = Armors.byId[e.id]
		local source = if w then w.source elseif a then a.source else "?"
		ok(source ~= "exchange", e.id)
		inPool[e.id] = true
	end
	for _, w in Weapons.list do
		if w.source == "starter" then
			ok(inPool[w.id], "初期装備がガチャに無い: " .. w.id)
		end
	end
end)

test("Gacha: お金は無料分から使う", function()
	local t = { free = 2, paid = 5 }
	local good, f, p = Gacha.spend(t, 3)
	ok(good)
	eq(f, 2)
	eq(p, 1)
	eq(t.free, 0)
	eq(t.paid, 4)
	ok(not Gacha.spend(t, 10), "足りない")
	eq(t.paid, 4, "失敗時は減らない")
end)

test("Gacha：91品の指定交換とヒーラー50ポイント", function()
	eq(Gacha.catalogEntry("job:twinblade"), nil)
	eq(#Gacha.catalog(), 92)
	for _, e in Gacha.catalog() do
		if e.kind == "job" then
			eq(e.id, "job_healer")
			eq(e.cost, 50)
		else
			eq(e.cost, 300)
		end
	end
end)

-- 成長と報酬 --------------------------------------------------------
test("行動時計：放置・死亡・開始前を数えず、再開前の空白を埋めない", function()
	local s = ActivityClock.new(0, 0)
	ActivityClock.step(s, 100, 20, false, 15)
	eq(s.seconds, 0, "開始前は加算しない")
	ActivityClock.step(s, 101, 21, true, 15)
	ActivityClock.step(s, 201, 21, true, 15)
	eq(s.seconds, 16, "一度の行動で延々と時間を稼げない")
	ActivityClock.step(s, 202, 22, true, 15)
	eq(s.seconds, 17, "再開前の放置時間を加算しない")
	ActivityClock.step(s, 203, 22, false, 15)
	ActivityClock.step(s, 303, 22, true, 15)
	eq(s.seconds, 17, "死亡で猶予を止める")
end)

test("報酬：実行動時間を使い、ゼロ時間・被ダメージだけはゼロ、内訳の合計が一致", function()
	local a = {
		damageDealt = 500,
		damageTaken = 0,
		support = 0,
		moved = 50,
		kills = 2,
		assists = 0,
		captures = 0,
		won = true,
		playedSeconds = 1200,
		activeSeconds = 0,
	}
	eq(Progression.money(a), 0, "入場直後の最低保証で稼げない")
	a.activeSeconds = 60
	local total, lines = Progression.money(a)
	eq(total, 15, "在席20分でも行動1分は15")
	local sum = 0
	for _, line in lines do
		sum += line.amount
	end
	eq(sum, total, "表示内訳と付与額を一致させる")
	eq(
		Progression.money({ damageDealt = 0, damageTaken = 999, support = 0, moved = 0, kills = 0, assists = 0, captures = 0 }),
		0,
		"攻撃されるだけの放置はゼロ"
	)
end)

test("Progression: レベルとメンバー上限", function()
	eq(Progression.levelFromXp(0), 1)
	eq(Progression.levelFromXp(Progression.xpToNext(1)), 2)
	eq(Progression.memberCap(1), 50)
	eq(Progression.memberCap(3), 50)
	eq(Progression.memberCap(10), 50)
	eq(Progression.levelFromXp(10 ^ 9), Config.Guild.MaxLevel)
end)

test(
	"Progression: ギルドで出撃は1.5倍、毎日の初出撃・初勝利はそれぞれ2割増し、10分死守は時間の割合100%（#105）",
	function()
		local base = { damageDealt = 0, damageTaken = 0, support = 0, moved = 50, kills = 0, assists = 0, captures = 0, won = true }
		local plain = Progression.money(base)
		eq(plain, 200, "臨時ギルドで勝ち（活躍なし）は 200")
		local guild = table.clone(base)
		guild.guild = true
		eq(Progression.money(guild), 300, "ギルドで出撃すると 1.5 倍")
		local daily = table.clone(guild)
		daily.dailyBattle = true
		daily.dailyWin = true
		local total, lines = Progression.money(daily)
		eq(total, 420, "初出撃・初勝利はそれぞれ 2 割増し（300 + 60 + 60）")
		local sum = 0
		for _, l in lines do
			sum += l.amount
		end
		eq(sum, total, "内訳の合計が受け取る額と一致する")
		local short = table.clone(base)
		short.activeSeconds = 300
		short.matchDurationSeconds = 1200
		eq(Progression.money(short), 50, "行動した時間が 5 分なら 4 分の 1")
		local held = table.clone(short)
		held.fullTime = true
		eq(Progression.money(held), 200, "10 分死守（戦闘あり）は時間の割合を 100% として計算")
	end
)

test("Progression: お金は活躍度と勝敗で0〜3回分（放置は0、普通1、勝利または活躍2、勝利かつ活躍3）", function()
	local idle = Progression.money({ damageDealt = 0, damageTaken = 0, support = 0, moved = 0, kills = 0, assists = 0, captures = 0 })
	eq(idle, 0, "放置は 0")
	local standard = Progression.money({ damageDealt = 0, damageTaken = 0, support = 0, moved = 50, kills = 0, assists = 0, captures = 0 })
	eq(standard, 100, "普通に戦った（動いた）は 100（1回分）")
	local active = Progression.money({ damageDealt = 500, damageTaken = 100, support = 0, moved = 50, kills = 1, assists = 0, captures = 0 })
	eq(active, 200, "活躍した（負け）は 200（2回分）")
	local win = Progression.money({ damageDealt = 0, damageTaken = 0, support = 0, moved = 50, kills = 0, assists = 0, captures = 0, won = true })
	eq(win, 200, "勝った（活躍なし）は 200（2回分）")
	local winAndActive, lines =
		Progression.money({ damageDealt = 500, damageTaken = 100, support = 0, moved = 50, kills = 2, assists = 1, captures = 0, won = true })
	eq(winAndActive, 300, "勝って活躍したは 300（3回分）")
	ok(#lines == 3, "内訳3つ（基本・勝利・活躍）")
	local halfMatch = Progression.money({
		damageDealt = 500,
		damageTaken = 100,
		support = 0,
		moved = 50,
		kills = 2,
		assists = 1,
		captures = 0,
		won = true,
		playedSeconds = 600,
		matchDurationSeconds = 1200,
	})
	eq(halfMatch, 150, "半分の時間なら 150")
end)

test("Scoring: 城主が 10 分守り切ったら勝ち、壊されたら数え直し", function()
	local s = Scoring.new()
	ok(not Scoring.holdWon(s, 1e6), "城主なし")
	Scoring.capture(s, "A", 100)
	Scoring.tick(s, 300)
	ok(not Scoring.holdWon(s, 100 + Config.Match.HoldToWinSeconds - 1))
	ok(Scoring.holdWon(s, 100 + Config.Match.HoldToWinSeconds))
	Scoring.capture(s, "B", 500)
	eq(Scoring.heldFor(s, 560), 60)
end)

-- 言語（設計書 5：日本語・英語。文字はすべて翻訳表を経由） --------------------
local fs = require("@lune/fs")
local Locale = require("../src/shared/Locale")
local Strings = require("../src/shared/Strings")
local DataStrings = require("../src/shared/DataStrings")

local function placeholders(text: string): { [string]: boolean }
	local set = {}
	for name in string.gmatch(text, "{([%w_]+)}") do
		set[name] = true
	end
	return set
end

test("言語：すべての文言に日本語と英語があり、引数がそろっている", function()
	local bad = {}
	for key, e in Strings do
		if type(e.ja) ~= "string" or e.ja == "" or type(e.en) ~= "string" or e.en == "" then
			table.insert(bad, key .. "（空）")
		else
			local a, b = placeholders(e.ja), placeholders(e.en)
			for n in a do
				if not b[n] then
					table.insert(bad, `{key}（英語に {n} がない）`)
				end
			end
			for n in b do
				if not a[n] then
					table.insert(bad, `{key}（日本語に {n} がない）`)
				end
			end
		end
	end
	ok(#bad == 0, table.concat(bad, ", "))
end)

test("言語：装備と職業の英語名に抜けがない", function()
	local bad = {}
	for _, w in Weapons.list do
		local e = DataStrings.weapons[w.id]
		if not e or not e.name or not e.desc then
			table.insert(bad, w.id)
		end
	end
	for _, a in Armors.list do
		local e = DataStrings.armors[a.id]
		if not e or not e.name or not e.desc then
			table.insert(bad, a.id)
		end
	end
	for _, j in Jobs.list do
		local e = DataStrings.jobs[j.id]
		if not e or not e.name or not e.role or not e.desc then
			table.insert(bad, j.id)
		end
	end
	ok(#bad == 0, "英語がない: " .. table.concat(bad, ", "))
	eq(Locale.weaponName("sword_slash", "en"), "Sweeping Cut")
	eq(Locale.weaponName("sword_slash", "ja"), "払い切り")
end)

local function sourceFiles(dir: string, out: { string })
	for _, name in fs.readDir(dir) do
		local path = dir .. "/" .. name
		if fs.isDir(path) then
			sourceFiles(path, out)
		elseif string.match(name, "%.luau$") then
			table.insert(out, path)
		end
	end
	return out
end

test("お金：活躍でないと判定された人には活躍の1回分が入らない（6章の仮決定）", function()
	local a = {
		damageDealt = 5000,
		damageTaken = 0,
		support = 0,
		moved = 500,
		kills = 5,
		assists = 0,
		captures = 0,
		won = false,
		activeSeconds = Config.Match.DurationSeconds,
		matchDurationSeconds = Config.Match.DurationSeconds,
	}
	a.active = true
	local top = Progression.money(a)
	a.active = false
	local normal = Progression.money(a)
	eq(top, 2 * Config.Money.PullGold)
	eq(normal, Config.Money.PullGold)
	a.won = true
	eq(Progression.money(a), 2 * Config.Money.PullGold)
	a.active = true
	eq(Progression.money(a), 3 * Config.Money.PullGold)
end)

test("お金：象徴攻撃の貢献度を活躍報酬にも使い、順位と放置判定を維持する", function()
	local a = {
		damageDealt = 120,
		damageTaken = 0,
		contributionScore = 40,
		support = 0,
		moved = 0,
		kills = 0,
		assists = 0,
		captures = 0,
		active = true,
	}
	eq(Progression.money(a), 2 * Config.Money.PullGold)
	a.contributionScore = 39
	eq(Progression.money(a), Config.Money.PullGold)
	a.contributionScore = 40
	a.active = false
	eq(Progression.money(a), Config.Money.PullGold)
	a.active = true
	a.damageDealt = 0
	eq(Progression.money(a), 0, "スコアだけでは放置報酬を得られない")
end)

test("職業の印：全職業に固有のアイコンがあり、廃止した職業IDは残さない", function()
	local used = {}
	for _, job in Jobs.list do
		local icon = Jobs.icons[job.id]
		ok(icon ~= nil and icon ~= "", job.id)
		ok(not used[icon], "違う職業を同じ印で表示しない")
		used[icon] = true
	end
	for id in Jobs.icons do
		ok(Jobs.byId[id] ~= nil, "実在する職業の印だけを持つ")
	end
end)

test("職業：全品所持でも空き枠を勝手に埋めず選んだ系統だけ装備できる", function()
	local all = {}
	for _, w in Weapons.list do
		all[w.id] = true
	end
	for _, p in Passives.list do
		all[p.id] = true
	end
	for _, job in Jobs.list do
		local empty = Loadout.autoFill(job.id, nil, all)
		for i = 1, 4 do
			eq(empty.actives[i], "")
			eq(empty.passives[i], "")
		end
		local kit = Loadout.starterKit(job.id)
		ok(Loadout.validate(job.id, kit, all))
	end
end)

test("ガチャ：実際に引いた割合が、表示した確率どおりになる（有料ランダムアイテムの表示と一致）", function()
	local pool = Gacha.pool()
	local shown = {}
	for _, e in Gacha.probabilities(pool) do
		shown[e.id] = e.percent
	end
	local N = 200000
	-- 種を固定した乱数（毎回同じ結果になる）。自作の簡易な乱数は偏りが大きく、確率の確認には使えない
	math.randomseed(20261003)
	local function nextNumber(): number
		return math.random()
	end
	local counts = {}
	for _ = 1, N do
		local r = Gacha.roll(pool, {}, nextNumber)
		counts[r.id] = (counts[r.id] or 0) + 1
	end
	for _, e in pool do
		local expected = shown[e.id] / 100
		local actual = (counts[e.id] or 0) / N
		-- 1 品あたり約 1.5% を 20 万回：標準偏差は約 0.03 ポイント。0.3 ポイント以内なら表示どおり
		ok(math.abs(actual - expected) < 0.003, `{e.id}: 表示 {string.format("%.3f", expected * 100)}% / 実際 {string.format("%.3f", actual * 100)}%`)
	end
	-- 端（0 と 1 に近い乱数）でも、最初と最後の品が正しく出る
	eq(
		Gacha.roll(pool, {}, function()
			return 0
		end).id,
		pool[1].id
	)
	eq(
		Gacha.roll(pool, {}, function()
			return 0.9999999
		end).id,
		pool[#pool].id
	)
end)

test("象徴の矢印：画面の外の点へ向けて、画面の端に置く", function()
	local W, H, M = 1000, 600, 50
	-- 右の外
	local x, y, r = ScreenMath.edgeArrow(2000, 300, 10, W, H, M)
	eq(math.floor(x + 0.5), W - M)
	eq(math.floor(y + 0.5), 300)
	eq(math.floor(r + 0.5), 90) -- 上向きが 0、右向きが 90
	-- 上の外
	x, y, r = ScreenMath.edgeArrow(500, -900, 10, W, H, M)
	eq(math.floor(x + 0.5), 500)
	eq(math.floor(y + 0.5), M)
	eq(math.floor(r + 0.5) % 360, 0)
	-- カメラの後ろ（右に写る点）は左を指す
	x, y = ScreenMath.edgeArrow(900, 300, -5, W, H, M)
	eq(math.floor(x + 0.5), M)
	-- 斜めでも画面の中に収まる
	x, y = ScreenMath.edgeArrow(5000, 4000, 10, W, H, M)
	ok(x >= M - 0.01 and x <= W - M + 0.01 and y >= M - 0.01 and y <= H - M + 0.01, "画面の中")
end)

test("戦功が同点なら、占領の回数 → 撃破数の順（G-14）", function()
	local s = Scoring.new()
	s.points = { A = 100, B = 100, C = 100 }
	s.captures = { A = 0, B = 1, C = 0 }
	s.kills = { A = 5, B = 0, C = 9 }
	local r = Scoring.finish(s, { "A", "B", "C" }, 0)
	eq(r.ranking[1].guildId, "B")
	eq(r.ranking[2].guildId, "C")
	eq(r.ranking[3].guildId, "A")
end)

test("Premiumのお金は1.2倍・放置は0・内訳は受取額と一致", function()
	local activity = {
		damageDealt = 1000,
		damageTaken = 0,
		support = 0,
		moved = 100,
		kills = 0,
		assists = 0,
		captures = 0,
		won = true,
		guild = true,
		dailyBattle = true,
		dailyWin = true,
		premium = true,
	}
	local premium, lines = Progression.money(activity)
	activity.premium = false
	local ordinary = Progression.money(activity)
	eq(premium, math.floor(ordinary * 1.2 + 1e-6))
	local sum = 0
	for _, line in lines do
		sum += line.amount
	end
	eq(sum, premium)
	activity.premium = true
	activity.damageDealt, activity.moved = 0, 0
	eq(Progression.money(activity), 0)
	eq(Config.Gacha.ExchangeGachaItemCost, 300)
	eq(Config.Gacha.ExchangeSpecialJobCost, 300)
end)

test("週間ランキング：週は月曜 0 時（日本時間）に変わる", function()
	local monday = 1790521200 -- 2026-09-28 (月) 00:00 JST
	ok(Progression.weekNumber(monday - 1) == Progression.weekNumber(monday) - 1, "日曜の最後は前の週")
	eq(Progression.weekNumber(monday + 7 * 86400 - 1), Progression.weekNumber(monday))
	eq(Progression.weekNumber(monday + 7 * 86400), Progression.weekNumber(monday) + 1)
end)

test("設定：技ボタンの割り当て（2026-10-20 会社）", function()
	eq(table.concat(Settings.default().buttonOrder, ","), "1,2,3,4")
	eq(table.concat(Settings.sanitize({ buttonOrder = { 3, 1, 2, 4 } }).buttonOrder, ","), "3,1,2,4")
	eq(table.concat(Settings.sanitize({ buttonOrder = { 1, 1, 2, 4 } }).buttonOrder, ","), "1,2,3,4")
	eq(table.concat(Settings.sanitize({ buttonOrder = { 1, 2, 3 } }).buttonOrder, ","), "1,2,3,4")
	eq(table.concat(Settings.sanitize({ buttonOrder = { 1, 2, 3, 9 } }).buttonOrder, ","), "1,2,3,4")
	eq(table.concat(Settings.ordered({ "a", "b", "c", "d" }, { 3, 1, 2, 4 }), ","), "c,a,b,d")
	eq(table.concat(Settings.ordered({ "a", "b" }, nil), ","), "a,b,,")
end)

test("設定：変な値は既定値・範囲内・刻みにそろえる", function()
	local d = Settings.default()
	local s = Settings.sanitize({ zoom = 0 / 0, buttonScale = 99, volume = -1, language = "fr" })
	eq(s.zoom, d.zoom)
	eq(s.buttonScale, Settings.Ranges.buttonScale.max)
	eq(s.volume, 0)
	eq(s.language, "auto")
	eq(Settings.sanitize("garbage").zoom, d.zoom)
	eq(Settings.stepped(d, "zoom", 1).zoom, 1)
	eq(Settings.stepped(d, "volume", -1).volume, 0.25)
	local low = d
	for _ = 1, 20 do
		low = Settings.stepped(low, "zoom", -1)
	end
	eq(low.zoom, Settings.Ranges.zoom.min)
end)

test("言語：コードで使っているキーがすべて文言表にある", function()
	local missing = {}
	local prefixes = {
		"common.",
		"facility.",
		"bar.",
		"status.",
		"practice.",
		"world.",
		"starter.",
		"tutorial.",
		"board.",
		"flag.",
		"recruit.",
		"battle.",
		"join.",
		"notify.",
		"kick.",
		"job.",
		"equip.",
		"loadout.",
		"detail.",
		"kind.",
		"effect.",
		"buff.",
		"category.",
		"armorType.",
		"gacha.",
		"shop.",
		"exchange.",
		"guild.",
		"filter.",
		"title.",
		"phase.",
		"hud.",
		"hint.",
		"announce.",
		"feed.",
		"banner.",
		"result.",
		"lastResult.",
		"money.",
		"rooms.",
		"skill.",
		"pin.",
		"debug.",
		"tag.",
		"quick.",
		"profile.",
		"ach.",
		"achDesc.",
		"settings.",
	}
	for _, path in sourceFiles("src", {}) do
		if not string.find(path, "Strings.luau", 1, true) then
			for key in string.gmatch(fs.readFile(path), '"([a-z][%w]*%.[%w_.]+)"') do
				local known = false
				for _, p in prefixes do
					if string.sub(key, 1, #p) == p then
						known = true
					end
				end
				-- 末尾が「.」のものは動的なキーの頭（下で個別に確かめる）
				if known and string.sub(key, -1) ~= "." and not Locale.has(key) then
					missing[key] = true
				end
			end
		end
	end
	-- 動的に組み立てるキー
	local dynamic = {
		systemJob = { "warrior", "scout", "archer", "mage", "healer" },
		equipment = { "active", "passive", "notOwned", "usableJobs", "collection" },
		system = { "onehand_sword", "twohand_sword", "dagger", "stealth", "bow", "trap", "onehand_staff", "twohand_staff", "prayer", "scripture" },
		phase = { "waiting", "countdown", "running", "ended", "rooms" },
		kind = { "melee", "projectile", "ground", "dash", "self", "place" },
		effect = { "stun", "root", "slow", "silence" },
		["guild.role"] = { "master", "sub", "member" },
		["guild.perm"] = { "open", "approve", "report" },
		["guild.scope"] = { "open", "members" },
		["exchange.kind"] = { "weapon", "armor", "job" },
		pin = { "attack", "defend", "danger", "attack.icon", "defend.icon", "danger.icon" },
		bar = { "board", "loadout", "gacha", "exchange", "guild" },
		title = { "1", "3", "5", "8", "10" },
		quick = Config.Communication.QuickPhrases,
		settings = { "zoom", "buttonScale", "volume", "lang.auto", "lang.ja", "lang.en" },
		["ops.kind"] = { "bug", "request", "other" },
		["ops.status"] = { "adopt", "reject", "pending" },
	}
	-- 組み立てるキー（L("x." .. id) や L(`x.{id}`)）の頭は、上の表（または下で個別に確かめるもの）にあること。
	-- 表に無い頭（例：L(`job.{id}`)）は、存在しないキーで画面に「job.mage」と出てしまう
	local checkedPrefixes = { ach = true, ["settings.lang"] = true, category = true, armorType = true }
	for _, path in sourceFiles("src", {}) do
		local text = fs.readFile(path)
		local prefixes = {}
		for prefix in string.gmatch(text, "L%(`([%a_][%w_.]-)%.{") do
			table.insert(prefixes, prefix)
		end
		for prefix in string.gmatch(text, 'L%("([%a_][%w_.]-)%." %.%.') do
			table.insert(prefixes, prefix)
		end
		for _, prefix in prefixes do
			if not dynamic[prefix] and not checkedPrefixes[prefix] then
				missing[prefix .. ".* (" .. path .. ")"] = true
			end
		end
	end
	for prefix, names in dynamic do
		for _, n in names do
			if not Locale.has(prefix .. "." .. n) then
				missing[prefix .. "." .. n] = true
			end
		end
	end
	for c in Weapons.categoryNames do
		if not Locale.has("category." .. c) then
			missing["category." .. c] = true
		end
	end
	for t in Armors.typeNames do
		if not Locale.has("armorType." .. t) then
			missing["armorType." .. t] = true
		end
	end
	-- お金の内訳（Progression.money が返すキー）
	local _, lines = Progression.money({ damageDealt = 1e6, damageTaken = 1e6, support = 1e6, moved = 1e6, kills = 9, assists = 9, captures = 9 })
	for _, l in lines do
		if not Locale.has(l.key) then
			missing[l.key] = true
		end
	end
	-- 途中参加の理由
	for _, b in
		{
			{ remainingSeconds = 1, totalPlayers = 1, flags = {} },
			{ remainingSeconds = 999, totalPlayers = 999, flags = {} },
			{ remainingSeconds = 999, totalPlayers = 1, flags = {} },
		}
	do
		local _, _, why = MatchRules.canJoin(b, nil)
		if why and not Locale.has(why) then
			missing[why] = true
		end
	end
	local list = {}
	for k in missing do
		table.insert(list, k)
	end
	table.sort(list)
	ok(#list == 0, "文言表にない: " .. table.concat(list, ", "))
end)

test("言語：画面側のコードに日本語の文字列を直接書いていない", function()
	local bad = {}
	local files = sourceFiles("src/client", {})
	for _, path in files do
		local n = 0
		for line in string.gmatch(fs.readFile(path) .. "\n", "([^\n]*)\n") do
			n += 1
			local code = string.gsub(line, "%-%-.*$", "") -- 行末のコメントを外す
			for literal in string.gmatch(code, '"([^"]*)"') do
				-- ひらがな・カタカナ・漢字・全角記号（UTF-8 の先頭バイト E3〜E9）
				if string.find(literal, "[\227-\233]") then
					table.insert(bad, `{path}:{n}`)
				end
			end
			for literal in string.gmatch(code, "`([^`]*)`") do
				if string.find(literal, "[\227-\233]") then
					table.insert(bad, `{path}:{n}`)
				end
			end
		end
	end
	ok(#bad == 0, "日本語の文字列: " .. table.concat(bad, ", "))
end)

test("ギルド：マークの枠色の番号に、ギルドの色の番号がそのまま使える（画面はギルドの色の番号を送る）", function()
	-- マークの保存（GuildStore.setMark）は枠色を 1〜MarkColors で確かめる。ギルドの色を足したら MarkColors も増やす
	assert(
		#Progression.FlagColors <= Config.Guild.MarkColors,
		`ギルドの色 {#Progression.FlagColors} 色 > マークの枠色 {Config.Guild.MarkColors} 色`
	)
end)

test('言語：L("キー", { ... }) で渡す引数が、文言の {名前} をすべて埋めている', function()
	-- 引数が足りないと、画面に「{name}」のような字がそのまま出る（1 行で書かれた呼び出しだけを見る）
	local bad = {}
	for _, path in sourceFiles("src", {}) do
		if not string.find(path, "Strings.luau", 1, true) then
			local text = fs.readFile(path)
			for line in string.gmatch(text, "[^\n]+") do
				local code = string.match(line, "^(.-)%-%-") or line
				local from = 1
				while true do
					-- 画面の L("キー", 引数) と、サーバーの fail("キー", 引数)（同じ形で画面に出る）
					local startAt, endAt, key = string.find(code, '%f[%w]L%("([%a_][%w_.]*)"', from)
					local s2, e2, k2 = string.find(code, '%f[%w]fail%("([%a_][%w_.]*)"', from)
					if s2 and (not startAt or s2 < startAt) then
						startAt, endAt, key = s2, e2, k2
					end
					-- success(データ, "キー", 引数)
					local s3, e3, k3 = string.find(code, '%f[%w]success%([^,()]*,%s*"([%a_][%w_.]*)"', from)
					if s3 and (not startAt or s3 < startAt) then
						startAt, endAt, key = s3, e3, k3
					end
					-- { key = "キー", args = { ... } }（知らせ・トースト）
					local s4, e4, k4 = string.find(code, '{%s*key%s*=%s*"([%a_][%w_.]*)"%s*,%s*args%s*=', from)
					local tableForm = false
					if s4 and (not startAt or s4 < startAt) then
						startAt, endAt, key = s4, e4, k4
						tableForm = true
					end
					if not startAt then
						break
					end
					from = endAt + 1
					local rest = string.sub(code, endAt + 1)
					local e = Strings[key]
					if e and type(e.ja) == "string" then
						local given = {}
						-- 引数の表：L("キー", { ... }) は「, { ... }」、{ key = "キー", args = { ... } } は「args =」の直後
						local argText = if tableForm then string.match(rest, "^%s*(%b{})") else string.match(rest, "^%s*,%s*(%b{})")
						if argText then
							for name in string.gmatch(argText, "([%a_][%w_]*)%s*=") do
								given[name] = true
							end
						end
						-- 変数で渡している、または表が次の行へ続く（中身が 1 行では分からない）ものは見ない
						local lead = if tableForm then "^%s*" else "^%s*,%s*"
						local dynamicArgs = string.match(rest, lead .. "[%a_]") ~= nil or (argText == nil and string.match(rest, lead .. "{") ~= nil)
						-- Locale.msg は achievement（実績の ID）を name（名前）に置き換える
						if given.achievement then
							given.name = true
						end
						if not dynamicArgs then
							for name in placeholders(e.ja) do
								if not given[name] then
									table.insert(bad, `{key}（{name} を渡していない：{path}）`)
								end
							end
						end
					end
				end
			end
		end
	end
	ok(#bad == 0, table.concat(bad, ", "))
end)

test("言語：英語の文言に日本語の文字が混じっていない（言語の選択肢「日本語」は除く）", function()
	local bad = {}
	local allowed = { ["settings.lang.ja"] = true }
	for key, e in Strings do
		-- ひらがな・カタカナ・漢字・全角記号（UTF-8 の先頭バイト E3〜E9）
		if not allowed[key] and type(e.en) == "string" and string.find(e.en, "[\227-\233]") then
			table.insert(bad, key)
		end
	end
	for kind, list in { actives = DataStrings.weapons, passives = DataStrings.armors, jobs = DataStrings.jobs } do
		for id, e in list do
			for field, text in e do
				if type(text) == "string" and string.find(text, "[\227-\233]") then
					table.insert(bad, `{kind}.{id}.{field}`)
				end
			end
		end
	end
	table.sort(bad)
	ok(#bad == 0, "英語に日本語: " .. table.concat(bad, ", "))
end)

test("言語：会社決定の用語（フラッグ→部屋、サブリーダー→サブマスター）が画面の文言に戻っていない", function()
	local bad = {}
	for key, e in Strings do
		if type(e.ja) == "string" and (string.find(e.ja, "フラッグ", 1, true) or string.find(e.ja, "サブリーダー", 1, true)) then
			table.insert(bad, key .. "（日本語）")
		end
		if type(e.en) == "string" then
			-- {flags} などの差し込み用の名前は除いて見る
			local text = string.lower((string.gsub(e.en, "{[%w_]+}", "")))
			if string.find(text, "flag", 1, true) or string.find(text, "sub-leader", 1, true) then
				table.insert(bad, key .. "（英語）")
			end
		end
	end
	table.sort(bad)
	ok(#bad == 0, "古い用語: " .. table.concat(bad, ", "))
end)

test("言語：メッセージの引数（職業・品物）は名前に置き換わる", function()
	eq(Locale.msg({ key = "job.changed", args = { job = "mage" } }, "en"), "Class changed to Magician.")
	eq(Locale.msg({ key = "exchange.done", args = { item = "job:warrior" } }, "ja"), "ウォーリアー と交換しました")
	eq(Locale.fromLocaleId("ja-jp"), "ja")
	eq(Locale.fromLocaleId("en-us"), "en")
	eq(Locale.fromLocaleId("ko-kr"), "en")
	eq(Locale.flagName("Bob", true, "en"), "Bob's room")
end)

-- 結果 --------------------------------------------------------------
print(`\n{passed} passed, {failed} failed`)
for _, f in failures do
	print(f)
end
if failed > 0 then
	process.exit(1)
end
