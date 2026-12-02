--!strict
-- Production admission and soldier reconciliation: 50 humans + 30 soldiers.
-- This measures the simulator, not native Studio FPS or network latency.
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, privateServerId = "corps-load", jobId = "corps-load" })
rt:mountProject("battle.project.json")
local rep, common = rt.game.ReplicatedStorage, rt.game.ServerScriptService.Common
local config = rt.requireInstance(rep.Shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds, config.Match.DurationSeconds, config.Match.ResultSeconds = 0.1, 15, 5
local flags = {
	tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
	tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
}
local members = {}
for index = 1, 8 do
	local id = "LOAD" .. index
	flags[id] = { name = id, color = { 70 + index * 12, 90, 150 }, open = false }
	for person = 1, (if index <= 5 then 1 else 15) do
		local player = rt:addPlayer(`Load{index}_{person}`)
		members[tostring(player.UserId)] = id
	end
end
rt.requireInstance(common.MatchBridge).setMatch("corps-load", {
	matchId = "load",
	accessCode = "simulation",
	createdAt = rt.baseTime,
	seed = 42,
	initialOwner = "tmp_B",
	flags = flags,
	members = members,
	mercenaries = {},
})
local start = os.clock()
rt:runServerScript("Battle")
rt:run(8) -- 12/2（#457）兵士は少しずつ出る（0.3秒ごとに4体まで）ので、そろうまで待つ
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local combat = rt.requireInstance(common.CombatService)
local humans, soldiers = 0, 0
for _, entity in combat.allEntities() do
	if entity.player then
		humans += 1
	else
		soldiers += 1
	end
end
assert(humans == 50 and soldiers == 30, `Human capacity is independent: {humans} humans, {soldiers} soldiers`)
assert(rt.workspace:GetAttribute("SoldierCount") == 30, "No global soldier cap consumes player slots")
rt:run(10) -- 合わせて18秒（15秒の試合のあとの結果の間）
assert(match.getPhase() == "ended", "The loaded match reaches its time limit")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(string.format("PASS load: %d humans + %d soldiers, 18 simulated seconds, %.2f CPU seconds, no scheduler errors", humans, soldiers, os.clock() - start))
