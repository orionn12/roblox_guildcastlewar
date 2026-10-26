-- 復活のときの職業変更（設計書 11.4 E-9 の仮決定）：復活待ちの間だけ、持っている装備で組める職業に変えられる。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.Match.RespawnSeconds = 5
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local scripts = rt.game:GetService("ServerScriptService")
local store = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("PlayerStore"))
local loadout = rt.requireInstance(shared:FindFirstChild("Loadout"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()
local alice = rt:addPlayer("Alice")
rt:run(14)
assert(match.getPhase() == "running", "match starts")
assert(alice:GetAttribute("Job") == "warrior", "practice player starts as warrior")

-- マジシャンの初期装備も持たせる
store.update(alice, function(d)
	local kit = loadout.starterKit("mage")
	for _, id in kit.actives do
		d.items[id] = true
	end
	for _, id in kit.passives do
		d.items[id] = true
	end
end)

-- 生きている間は変えられない
rt:fireServer("ChangeJob", alice, "mage")
rt:run(0.5)
assert(alice:GetAttribute("Job") == "warrior", "cannot change class while alive during the match")

-- 倒れる → 復活待ちの知らせに選べる職業・セットが入る
local humanoid = alice.Character:FindFirstChildOfClass("Humanoid")
humanoid.Health = 0
rt:run(0.5)
local choices
local sets
for _, e in rt:remoteFired("Feed") do
	if e.to == alice and e.args[1].t == "respawn" then
		choices = e.args[1].jobs
		sets = e.args[1].sets
	end
end
_ = choices
assert(sets and #sets == 3, "respawn notice lists 3 equipment sets")
-- 会社決定（11.1b E-9）：職業を直接選ぶことはできない。切り替えられるのは 3 つのセットだけ
rt:fireServer("ChangeJob", alice, "mage")
rt:fireServer("ChangeJob", alice, "twinblade")
rt:run(0.2)
assert(alice:GetAttribute("Job") == "warrior", "a class outside the 3 sets cannot be chosen directly")

-- セット切り替えのテスト（設計書 4.3・4.5 E-9）
-- セット 3 をマジシャンに設定
store.update(alice, function(d)
	d.equipmentSets[3] = { job = "mage", loadout = loadout.starterKit("mage") }
end)
rt:fireServer("SelectSet", alice, 3)
rt:run(0.2)
assert(alice:GetAttribute("Job") == "mage", "class changes to set 3 job while waiting to respawn")
assert(alice:GetAttribute("ActiveSet") == 3, "active set becomes 3")
assert(store.get(alice).activeSet == 3, "active set choice is saved")
assert(store.get(alice).job == "mage", "class choice is saved")

rt:run(8)
local c = alice.Character
local h = c and c:FindFirstChildOfClass("Humanoid")
assert(h and h.Health > 0, "respawned")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 復活時の職業変更・装備セット切り替えの統合テスト OK")
