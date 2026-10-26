-- 引き分け（設計書 11.2 G-13）：だれも城主にならないまま時間切れ → 引き分け。勝利数には数えない。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local scripts = rt.game:GetService("ServerScriptService")
local store = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("PlayerStore"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()
local a, b = rt:addPlayer("A"), rt:addPlayer("B")
for _ = 1, 80 do
	rt:run(0.25)
	if match.getPhase() == "running" then
		break
	end
end
assert(match.getPhase() == "running", "match starts")
local winsBefore = store.get(a).stats.wins + store.get(b).stats.wins
match.setRemaining(1)
rt:run(4)
assert(match.getOwner() == nil, "nobody owns the castle")
local results = {}
for _, e in rt:remoteFired("Feed") do
	if e.args[1].t == "result" then
		results[e.to] = e.args[1]
	end
end
assert(results[a] and results[b], "both players receive results")
for _, r in results do
	assert(r.draw == true and r.won == false, "the match is a draw for everyone")
end
assert(store.get(a).stats.wins + store.get(b).stats.wins == winsBefore, "a draw is not counted as a win")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 引き分けのテスト OK")
