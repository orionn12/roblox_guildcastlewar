-- Castle guards own the untouched castle: timeout is a loss for humans.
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
assert(match.getOwner() == "CASTLE_GUARD", "Guards retain the untouched castle")
local results = {}
for _, e in rt:remoteFired("Feed") do
	if e.args[1].t == "result" then
		results[e.to] = e.args[1]
	end
end
assert(results[a] and results[b], "both players receive results")
for _, r in results do
	assert(r.draw == false and r.won == false, "Guard victory is a loss for all humans")
end
assert(store.get(a).stats.wins + store.get(b).stats.wins == winsBefore, "A guard victory never increments human wins")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS untouched guard castle: timeout defeats all human teams")
