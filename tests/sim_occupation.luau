--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new({ live = true, jobId = "occupation", privateServerId = "occupation" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.ArrivalWaitSeconds, config.Match.CountdownSeconds = 0.1, 0.1
config.Match.DurationSeconds, config.Match.HoldToWinSeconds = 60, 2
config.Symbol.MaxHp, config.Symbol.SiegePerSecond = 1, 0
local a, b = rt:addPlayer("Owner"), rt:addPlayer("Opponent")
local bridge = rt.requireInstance(common.MatchBridge)
bridge.setMatch("occupation", {
	matchId = "occupation",
	accessCode = "code",
	seed = 42,
	createdAt = rt.baseTime,
	flags = { A = { name = "A", color = { 200, 60, 60 }, open = true }, B = { name = "B", color = { 60, 100, 200 }, open = true } },
	members = { [tostring(a.UserId)] = "A", [tostring(b.UserId)] = "B" },
	mercenaries = {},
})
rt:runServerScript("Battle")
rt:run(2)
local match, combat, store =
	rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService), rt.requireInstance(common.CombatService), rt.requireInstance(common.PlayerStore)
local _, built = match.getMap()
combat.graceMovement(a.Character, 30)
a.Character:PivotTo(R.CFrame.new(built.symbolPosition + R.Vector3.new(0, 0, 5)))
local entity = combat.entityOf(a)
entity.actives = { "sword_slash" }
assert(combat.useSkill(entity, 1, R.Vector3.new(0, 0, -1)), "capture through actual combat")
rt:run(0.6)
assert(match.getOwner() == "A", "human team captures")
for _ = 1, 8 do
	entity.contribution.moved += 5
	rt:run(2)
end
assert(match.getPhase() == "running", "holding beyond obsolete two-second test threshold cannot finish the match")
assert(store.get(a).gold.free > config.Gacha.StarterGold, "earned reward is credited during the match")
local before = store.get(a).gold.free
assert(match.setRemaining(1), "end at a time deadline")
rt:run(2)
local result = store.get(a).lastResult
assert(result and result.won and result.reason == "time", "last human owner wins at time up")
local occupation = 0
for _, line in result.moneyLines do
	if line.key == "money.occupation" then
		occupation += line.amount
	end
end
assert(occupation > 0 and occupation <= 3, "active occupation is credited at configured rate, without inflating elapsed time")
assert(store.get(a).gold.free >= before, "final result never takes back already credited money")
assert(store.get(b).lastResult.money == 0, "idle opposing team gets no occupation or activity money")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS actual capture, active occupation accrual, incremental payment, time-only finish, result itemization and idle rejection")
