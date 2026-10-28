-- 10/28: departures do not end the match; ownership and normal time limits decide the winner.
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.Symbol.MaxHp = 1
config.Symbol.InvulnerableSeconds = 1
config.Match.HoldToWinSeconds = 600
config.Match.ResultSeconds = 1
config.Match.AbsenceRulesInTest = true
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local scripts = rt.game:GetService("ServerScriptService")
local combat = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("CombatService"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()
-- 練習試合では 1 人目が赤、2 人目が青、3 人目が赤
local alice, bob, carol = rt:addPlayer("Alice"), rt:addPlayer("Bob"), rt:addPlayer("Carol")
rt:run(14)
assert(match.getPhase() == "running", "match starts after countdown")
local _, built = match.getMap()
combat.graceMovement(alice.Character, 20)
alice.Character:PivotTo(roblox.CFrame.new(built.symbolPosition + roblox.Vector3.new(0, 0, 5)))
local a = combat.entityOf(alice)
a.actives = { "sword_slash", "sword_rush" }
assert(combat.useSkill(a, 1, roblox.Vector3.new(0, 0, -1)), "attack accepted")
rt:run(0.6)
local red = a.guildId
assert(match.getOwner() == red, "Alice's guild owns the castle")

-- 10/28: One human team remaining no longer grants a forfeit victory.
rt:removePlayer(alice)
rt:removePlayer(carol)
rt:run(1)
assert(match.getPhase() == "running", "match continues with one human team")
assert(match.getOwner() == red, "ownership does not change merely because someone left")
assert(match.hitSymbolForTest(bob, 10000), "remaining team may capture normally")
assert(match.getOwner() == combat.entityOf(bob).guildId, "capture transfers ownership")
assert(match.setRemaining(1), "finish by ordinary time limit")
rt:run(1.2)
local result
for _, e in rt:remoteFired("Feed") do
	if e.to == bob and e.args[1].t == "result" then
		result = e.args[1]
	end
end
assert(result and result.won and result.reason == "time", "winner follows ownership at the time limit")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS no forfeit victory; capture and normal time limit determine winner")
