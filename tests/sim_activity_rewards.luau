--!strict
-- サーバーの報酬経路で、一度だけ動いた後の放置を区別する。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.Match.DurationSeconds = 120
config.Match.ResultSeconds = 30
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local scripts = rt.game:GetService("ServerScriptService")
local combat = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("CombatService"))
local store = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("PlayerStore"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()
local once, active, passive, idle = rt:addPlayer("Once"), rt:addPlayer("Active"), rt:addPlayer("Passive"), rt:addPlayer("Idle")
local passiveTwin = rt:addPlayer("PassiveTwin")
rt:run(14)
assert(match.getPhase() == "running", "試合が開始する")
combat.entityOf(once).contribution.moved += 50
combat.entityOf(passive).contribution.damageTaken += 400
combat.entityOf(passiveTwin).contribution.damageTaken += 9000
-- 象徴攻撃120点は貢献度40。通常ダメージとして12点に減らしてはいけない。
combat.entityOf(active).contribution.symbolDamage += 120
combat.entityOf(once).contribution.symbolDamage += 120
local afterIdle = 0
for second = 1, 80 do
	combat.entityOf(active).contribution.moved += 25
	rt:run(1)
	if second == 40 then
		afterIdle = store.get(once).gold.free
	end
end
assert(afterIdle > config.Gacha.StarterGold, "最初の行動時間の分は付与する")
assert(store.get(once).gold.free == afterIdle, "その後の放置で報酬は増えない")
assert(store.get(active).gold.free > afterIdle, "継続行動したプレイヤーの報酬は増える")
assert(store.get(passive).gold.free == config.Gacha.StarterGold, "被ダメージだけで報酬は増えない")
assert(store.get(idle).gold.free == config.Gacha.StarterGold, "放置プレイヤーの報酬は増えない")
assert(match.setRemaining(1), "試合を終了できる")
rt:run(2)
local personal = store.get(active).lastResult
assert(personal ~= nil, "結果が保存される")
assert(personal.contribution == 40, "象徴攻撃の貢献度は40点")
local hasActive = false
local sum = 0
local hasDailyBattle = false
for _, line in personal.moneyLines do
	sum += line.amount
	if line.key == "money.active" then
		hasActive = true
	end
	if line.key == "money.dailyBattle" then
		hasDailyBattle = true
	end
end
assert(sum == personal.money, "結果内訳の合計が実際の報酬額と一致する")
assert(hasActive, "象徴攻撃の活躍評価がサーバー経由で報酬にも反映される")
assert(hasDailyBattle, "行動したプレイヤーに初出撃ボーナスが付与される (C-19)")
assert(store.get(active).lastMatchDay > 0, "lastMatchDay が記録される")

local idleResult = store.get(idle).lastResult
local idleDailyBattle = false
if idleResult and idleResult.moneyLines then
	for _, line in idleResult.moneyLines do
		if line.key == "money.dailyBattle" then
			idleDailyBattle = true
		end
	end
end
assert(not idleDailyBattle, "放置プレイヤーには初出撃ボーナスは付与されない (C-19)")

-- ギルド内の順位：同点は同じ順位（自分より点が高い人の数 + 1）
local everyone = { once, active, passive, idle, passiveTwin }
local tied = false
for _, p in everyone do
	local r = store.get(p).lastResult
	local higher = 0
	for _, q in everyone do
		local o = store.get(q).lastResult
		if q ~= p and o.guildName == r.guildName then
			if o.contribution > r.contribution then
				higher += 1
			elseif o.contribution == r.contribution then
				tied = true
			end
		end
	end
	assert(r.rank == higher + 1, `rank of {p.Name} should be {higher + 1} (got {r.rank}, score {r.contribution})`)
end
assert(tied, "the scenario includes a tie (two players with the same score)")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 行動時間：継続行動・放置・受動被弾・結果内訳")
