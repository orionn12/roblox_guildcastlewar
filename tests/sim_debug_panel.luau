--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game:GetService("ReplicatedStorage")
local config = rt.requireInstance(rep.Shared.Config)
config.Match.CountdownSeconds = 0.1
rt:runServerScript("Battle")
local p = rt:addPlayer("Practice")
rt:run(2)
local ctx = rt:createClient(p)
local panel = rt:require(ctx, rt.game:GetService("StarterPlayer").StarterPlayerScripts.BattleClient.DebugPanel)
panel.start()
local gui = p:FindFirstChild("PlayerGui").StudioDebugUi
rt:click(gui.DebugPanelButton)
rt:run(0.1)
local function click(name)
	rt:click(gui:FindFirstChild(name, true))
	rt:run(0.6)
	assert(gui:FindFirstChild("DebugStatus", true).Text == "練習設定を変更しました", name)
end
click("DebugInvincibleOn")
assert(p:GetAttribute("StudioInvincible") == true, "無敵の設定をサーバーに保存")
click("DebugInvincibleOff")
assert(p:GetAttribute("StudioInvincible") == false, "無敵解除")
click("DebugSymbol1")
click("DebugTime120")
assert(not rt:invokeServer("StudioDebug", p, "time", 0 / 0), "非数値の時間を拒否")
rt:run(0.6)
assert(not rt:invokeServer("StudioDebug", p, "job", "invalid"), "存在しない職業を拒否")
rt:run(0.6)
click("DebugJob_mage")
assert(p:GetAttribute("Job") == "mage", "職業変更と復活")
click("DebugBots25")
local combat = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.CombatService)
local count = 0
for _ in combat.allEntities() do
	count += 1
end
assert(count == 50, "botと参加者の合計50人")
click("DebugBots0")
count = 0
for _ in combat.allEntities() do
	count += 1
end
assert(count == 1, "botを減らすと既存botも除去しプレイヤーを保持")
-- 11/28（#438）：兵士は読み込んだひな形の複製で作るので、生成の入口（SoldierArmor.create）で失敗させる。
local armor = rt.requireInstance(rt.game.ServerScriptService.Battle.SoldierArmor)
local createModel = armor.create
local failures = 0
armor.create = function()
	failures += 1
	error("intentional unavailable avatar model")
end
click("DebugBots25")
assert(failures == 2, "モデル作成に失敗した側は1回で補充ループを止める")
armor.create = createModel
click("DebugBots0")
for i = 1, 27 do
	rt:addPlayer("Extra" .. i)
end
rt:run(2)
click("DebugBots25")
count = 0
for _ in combat.allEntities() do
	count += 1
end
assert(count <= 50, "一方に参加者が偏ってもプレイヤーとbotの合計50人まで")
rt:addPlayer("LateHuman")
rt:run(2)
count = 0
for _ in combat.allEntities() do
	count += 1
end
assert(count <= 50, "補充後に人が入った場合もbotを減らして合計50人まで")
click("DebugBots0")
click("DebugFinish")
rt:run(1)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ Studio練習パネル・50人補充/撤去・無敵・職業・時間・象徴・終了 OK")
