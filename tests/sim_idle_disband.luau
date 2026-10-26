-- 3分間戦闘がなければ部屋を解散する（設計書 4.5・#106）。テストでは秒数を短くして確かめる：
--  ① 戦闘がないまま時間がたつと、先に「あと◯秒で解散」の知らせが出て、その後に解散（理由 idle）
--  ② 途中で戦闘（HPが減る）があると、数え直しになって解散しない
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.Match.AbsenceRulesInTest = true
config.Match.NoCombatDisbandSeconds = 30
config.Match.NoCombatWarnBeforeSeconds = 10
config.Match.ResultSeconds = 1
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local scripts = rt.game:GetService("ServerScriptService")
local combat = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("CombatService"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()
-- 練習試合では 1 人目が赤、2 人目が青
local alice, bob = rt:addPlayer("Alice"), rt:addPlayer("Bob")
rt:run(14)
assert(match.getPhase() == "running", "match starts after countdown")

-- ② 20 秒たったところで戦闘（Bob が攻撃を受ける）→ 数え直し。最初から 35 秒たっても続いている
rt:run(20)
-- 戦闘があったことにする（Bob が攻撃を受けてHPが減った、と同じ記録）。スタート地点では技が使えないため、記録を直接足す
local b = combat.entityOf(bob)
b.contribution.damageTaken += 25
rt:run(1)
rt:run(14)
assert(match.getPhase() == "running", `combat resets the no-combat timer ({match.getPhase()})`)

-- ① そのまま戦闘なし：知らせが出てから解散
local warned = false
local result = nil
for _ = 1, 40 do
	rt:run(1)
	for _, e in rt:remoteFired("Feed") do
		local d = e.args[1]
		if type(d) == "table" and d.t == "announce" and d.key == "announce.idleWarning" then
			warned = true
		end
		if type(d) == "table" and d.t == "result" and e.to == alice then
			result = d
		end
	end
	if result then
		break
	end
end
assert(warned, "players are warned before the room closes")
assert(result ~= nil and result.reason == "idle", `the room closes after the no-combat time ({result and result.reason})`)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 戦闘がなければ部屋を解散するテスト OK")
