--!strict
local Auto = require("../src/shared/AutoMatch")
local Progression = require("../src/shared/Progression")
local Config = require("../src/shared/Config")
local function state(flags, open, total, remaining)
	return { flags = flags, open = open or {}, totalPlayers = total or 0, remainingSeconds = remaining or 1200 }
end
local function target(b, id, open, rng)
	local result = Auto.choose(b, id, open, rng)
	return result and result.guildId, result and result.replaces
end
assert(target(state({}), nil, nil, function()
	return 1
end) == "tmp_A", "first solo can join Expedition")
assert(target(state({}), nil, nil, function()
	return 2
end) == "tmp_A", "first solo always starts on the attacking Expedition side")
assert(target(state({ tmp_A = 1, tmp_B = 0 }, {}, 1)) == "tmp_B", "second solo starts the opponent B")
assert(target(state({ tmp_A = 3, tmp_B = 2 }, {}, 5)) == "tmp_B", "join the smallest side")
assert(target(state({ tmp_A = 1, tmp_B = 1 }, {}, 2), nil, nil, function()
	return 1
end) == "tmp_A", "tie can choose A")
assert(target(state({ tmp_A = 1, tmp_B = 1 }, {}, 2), nil, nil, function()
	return 2
end) == "tmp_B", "tie can choose B")
assert(target(state({ tmp_A = 20, G = 19 }, { G = true }, 39)) == "G", "temporary cap is twenty")
assert(target(state({ G = 39 }, {}, 39)) == "tmp_A", "closed/full flags cannot receive a mercenary")
assert(target(state({ tmp_A = 19, tmp_B = 20 }, {}, 40)) == nil, "automatic stops at forty")
assert(target(state({ tmp_A = 1 }, {}, 1, 300)) == nil, "automatic stops exactly at five minutes")
assert(target(state({ G = 19 }, {}, 49, 1), "G") == "G", "existing guild can join at forty-nine and one second")
assert(target(state({ G = 19 }, {}, 50, 1), "G") == nil, "server cap is fifty")
assert(target(state({ G = 20 }, {}, 30, 1), "G") == nil, "existing team cap still applies")
local id, replaces = target(state({ tmp_A = 2, tmp_B = 3, Closed = 1 }, { Closed = false }, 6), "Open1", true)
assert(id == "Open1" and replaces == "tmp_A", "open guild takes A even after a closed guild")
id, replaces = target(state({ Open1 = 3, tmp_B = 3, Closed = 1 }, { Open1 = true, Closed = false }, 7), "Closed2", false)
assert(id == "Closed2" and replaces == nil, "closed guild does not take B")
id, replaces = target(state({ Open1 = 3, tmp_B = 3, Closed = 1, Closed2 = 1 }, { Open1 = true, Closed = false, Closed2 = false }, 8), "Open2", true)
assert(id == "Open2" and replaces == "tmp_B", "next open guild takes B regardless of closed guilds")
assert(target(state({ A = 1, B = 1, C = 1, D = 1, E = 1 }, {}, 5), "Sixth", false) == "Sixth", "no cap on guild count")
local replaced = state({ Open1 = 2, Open2 = 3 }, { Open1 = false, Open2 = true }, 5)
assert(target(replaced) == "Open2", "closing recruitment cannot recreate either replaced corps")
local Rules = require("../src/shared/MatchRules")
local legacy, legacyReason = Rules.canJoinAs(replaced, "tmp_A")
assert(not legacy and legacyReason == "join.noFlag", "a delayed legacy ticket cannot resurrect a replaced corps")
local activity = {
	damageDealt = 10,
	damageTaken = 0,
	support = 0,
	moved = 50,
	kills = 0,
	assists = 0,
	captures = 0,
	activeSeconds = 600,
	ownerContributionScore = 0,
	occupationSeconds = 600,
}
local plain, lines = Progression.money(activity)
activity.guild = true
assert(Progression.money(activity) == plain, "membership does not multiply rewards")
local sum, occupation = 0, 0
for _, line in lines do
	sum += line.amount
	if line.key == "money.occupation" then
		occupation += line.amount
	end
end
assert(sum == plain and occupation == 60, "ten active occupation minutes pay sixty and itemization agrees")
activity.moved, activity.damageDealt = 0, 0
assert(Progression.money(activity) == 0, "idle play never receives occupation money")
assert(Config.Match.MaxPerTemporaryTeam == 20 and Config.Money.GuildRate == 1 and Config.Match.HoldToWinSeconds == 0, "new baseline rules")

local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true })
rt:mountProject("lobby.project.json")
local bridge = rt.requireInstance(rt.game.ServerScriptService.Common.MatchBridge)
local service = rt.services.MemoryStoreService
local getMap = service.GetSortedMap
local map = getMap(service, "Battles_v1")
local update = map.UpdateAsync
local inject = false
map.UpdateAsync = function(self, key, transform, ttl)
	if inject then
		inject = false
		transform(self:GetAsync(key)) -- この楽観的な判断は破棄する。
		update(self, key, function(old)
			old.totalPlayers, old.flags.tmp_A, old.autoClosed = 40, 20, true
			return old
		end, ttl)
	end
	return update(self, key, transform, ttl)
end
service.GetSortedMap = function(self, name)
	return if name == "Battles_v1" then map else getMap(self, name)
end
local function publish(total)
	bridge.publishBattle({
		privateServerId = "reserved",
		matchId = "m",
		accessCode = "code",
		flags = { tmp_A = 19, tmp_B = total - 19 },
		names = {},
		totalPlayers = total,
		remainingSeconds = 900,
		updatedAt = rt.baseTime,
		createdAt = rt.baseTime - 300,
	})
end
publish(39)
assert(bridge.reserveBattle("reserved", 100, nil, true), "reserve the fortieth slot")
assert(not bridge.reserveBattle("reserved", 101, nil, true), "another lobby cannot reserve a forty-first automatic slot")
publish(39)
local rows = bridge.listBattles()
assert(rows[1].totalPlayers == 40 and rows[1].pending["100"], "heartbeat retains an in-flight reservation")
assert(bridge.releaseBattle("reserved", 100), "failed teleport releases the reservation")
rows = bridge.listBattles()
assert(rows[1].totalPlayers == 39 and rows[1].pending["100"] == nil, "capacity becomes available again")
assert(not bridge.reserveBattle("reserved", 101, nil, true), "once forty is reached, departures do not reopen automatic admission")
bridge.removeBattle("reserved")
publish(39)
assert(bridge.reserveBattle("reserved", 102, nil, true), "reserve before erasure")
assert(bridge.eraseUser(102), "erase new transient reservation data")
rows = bridge.listBattles()
assert(rows[1].pending["102"] == nil and rows[1].totalPlayers == 39, "erasure removes the user's reservation and returns capacity")
-- Listing cannot accidentally discard the oldest battlefield beyond the first fifty keys.
for i = 1, 205 do
	bridge.publishBattle({
		privateServerId = string.format("page-%03d", i),
		matchId = tostring(i),
		accessCode = "code",
		flags = {},
		names = {},
		totalPlayers = 0,
		remainingSeconds = 900,
		updatedAt = rt.baseTime,
		createdAt = rt.baseTime - i,
	})
end
rows = bridge.listBattles()
assert(#rows == 206, "routing and erasure read every page")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
bridge.publishBattle({
	privateServerId = "race",
	matchId = "race",
	accessCode = "code",
	names = {},
	flags = { tmp_A = 19, tmp_B = 20 },
	totalPlayers = 39,
	remainingSeconds = 900,
	updatedAt = rt.baseTime,
})
inject = true
local reserved, choice = bridge.reserveBattle("race", 9001, nil, true)
assert(not reserved and not choice and not inject, "競合後は満員を再判定し、破棄された参加先を返さない")
for _, row in bridge.listBattles() do
	if row.privateServerId == "race" then
		assert(row.totalPlayers == 40, "40人の共有枠を超過させない")
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS automatic allocation boundaries, replacement order, tie choices, equal rates, occupation, shared reservations, erasure and pagination")
