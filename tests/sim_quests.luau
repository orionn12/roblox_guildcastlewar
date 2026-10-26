--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "quest-battle", privateServerId = "quest-room" })
rt:mountProject("battle.project.json")
local rep = rt.game:GetService("ReplicatedStorage")
local config = rt.requireInstance(rep.Shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 100, 200
config.Match.CountdownSeconds, config.Match.DurationSeconds, config.Match.ResultSeconds = 0.1, 45, 0.1
local scripts = rt.game:GetService("ServerScriptService")
local bridge = rt.requireInstance(scripts.Common.MatchBridge)
bridge.setMatch("quest-room", {
	matchId = "quests",
	accessCode = "test",
	seed = 42,
	createdAt = rt.baseTime,
	flags = { tmp_A = { name = "A", color = { 80, 170, 255 }, temporary = true }, tmp_B = { name = "B", color = { 255, 155, 65 }, temporary = true } },
	members = { ["1001"] = "tmp_A", ["1002"] = "tmp_B" },
	mercenaries = {},
})
rt:runServerScript("Battle")
local a, idle = rt:addPlayer("Active"), rt:addPlayer("Idle")
rt:run(2)
local store = rt.requireInstance(scripts.Common.PlayerStore)
local combat = rt.requireInstance(scripts.Common.CombatService)
local before = store.get(a).gold.free
for _ = 1, 35 do
	combat.entityOf(a).contribution.damage += 50
	rt:run(1)
end
rt:run(12)
local data = store.get(a) or rt.stores.data.PlayerData_v1["u_" .. a.UserId]
assert(data.quests.claimed.daily_match and data.quests.claimed.daily_contribution, "本番の活動した試合で日替わり達成")
assert(not (store.get(idle) or rt.stores.data.PlayerData_v1["u_" .. idle.UserId]).quests.claimed.daily_match, "放置した参加者は対象外")
local result = data.lastResult
assert(data.gold.free - before == result.money, "クエストを含む受取額と所持金の差分が一致")
local sum, quest = 0, 0
for _, line in result.moneyLines do
	sum += line.amount
	if line.key == "money.quests" then
		quest += line.amount
	end
end
assert(sum == result.money and quest == 200, "結果内訳にクエスト2件分を各100で一度だけ表示")
local claimed = data.gold.free
rt:run(1)
assert((store.get(a) or rt.stores.data.PlayerData_v1["u_" .. a.UserId]).gold.free == claimed, "結果後に再付与しない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 本番試合のクエスト・放置除外・自動受取・結果内訳・所持金一致 OK")
