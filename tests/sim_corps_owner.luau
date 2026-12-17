--!strict
local Runtime = require("./sim/Runtime")
local mode = require("@lune/process").args[1] or "fortress"
local rt = Runtime.new({ live = true, privateServerId = "corps-owner", jobId = "corps-owner" })
rt:mountProject("battle.project.json")
local rep, common = rt.game.ReplicatedStorage, rt.game.ServerScriptService.Common
local config = rt.requireInstance(rep.Shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds, config.Match.DurationSeconds, config.Match.ResultSeconds = 0.1, 12, 10
local player = rt:addPlayer("FortressMercenary")
rt.requireInstance(common.MatchBridge).setMatch("corps-owner", {
	matchId = "owner",
	accessCode = "simulation",
	createdAt = rt.baseTime,
	seed = 42,
	initialOwner = if mode == "fortress" then "tmp_B" else "tmp_A",
	flags = {
		tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
		tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
	},
	members = { [tostring(player.UserId)] = "tmp_B" },
	mercenaries = { [tostring(player.UserId)] = true },
})
rt:runServerScript("Battle")
rt:run(2)
local combat = rt.requireInstance(common.CombatService)
local entity = assert(combat.entityOf(player), "兵団の傭兵が参戦する")
entity.contribution.moved = 100
rt:run(12)
local result = rt.requireInstance(common.PlayerStore).get(player).lastResult
assert(result and result.won == (mode == "fortress"), "城塞兵団の人も勝利し、兵だけの遠征兵団の勝利では敗北する")
local occupation = 0
for _, line in result.moneyLines do
	if line.key == "money.occupation" then
		occupation += line.amount
	end
end
assert((mode == "fortress" and occupation >= 1) or (mode ~= "fortress" and occupation == 0), "制圧中の兵団の人にだけ制圧金を支給する")
assert(#result.board == 1 and result.board[1].userId == player.UserId, "個人成績には人だけを載せる")
local profiles = rt.stores.data.PlayerData_v1 or {}
for key in profiles do
	assert(key == "u_" .. player.UserId, "兵士のプロフィールや保存報酬を作らない")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 兵団の人の勝利・制圧金、兵だけの勝利、人だけの結果/保存: " .. mode)
