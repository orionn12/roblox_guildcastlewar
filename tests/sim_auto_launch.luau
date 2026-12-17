-- Allocation uses the committed roster, even if MemoryStore retries its transform.
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "auto-launch-conflict" })
rt:mountProject("lobby.project.json")
local common = rt.game.ServerScriptService.Common
local bridge = rt.requireInstance(common.MatchBridge)
local maps = rt.services.MemoryStoreService
local getMap = maps.GetSortedMap
local flags = getMap(maps, "Flags_v1")
local update = flags.UpdateAsync
local first, late
local retries, injected = 0, false
flags.UpdateAsync = function(self, key, transform, ttl)
	local old = self:GetAsync(key)
	local candidate = transform(old)
	if candidate and candidate.status == "allocating" and not injected then
		injected = true
		-- This arrival commits after the launch worker's initial queue read.
		update(self, key, function(current)
			current.members[tostring(late.UserId)] = { lobby = "auto-launch-conflict", name = late.Name, at = 1, merc = true }
			return current
		end, ttl)
		retries += 1
	elseif candidate and candidate.status == "launching" then
		retries += 1
	end
	return update(self, key, transform, ttl)
end
maps.GetSortedMap = function(self, name)
	return if name == "Flags_v1" then flags else getMap(self, name)
end
rt:runServerScript("Lobby")
first, late = rt:addPlayer("First"), rt:addPlayer("Late")
rt:run(1)
assert(rt:invokeServer("LobbyRequest", first, "chooseStarter", "warrior").ok, "starter selection succeeds")
assert(rt:invokeServer("LobbyRequest", first, "sortie").ok, "direct sortie succeeds")
rt:run(12)
local match = bridge.getMatch("psid-1")
assert(match and match.members[tostring(first.UserId)] == match.members[tostring(late.UserId)], "committed late arrival is in the final admission roster")
assert(retries >= 2 and #rt.teleports == 1 and #rt.teleports[1].players == 2, "optimistic retries send precisely the two admitted players")
local battles = bridge.listBattles()
assert(
	#battles == 1 and battles[1].totalPlayers == 2 and battles[1].flags[match.members[tostring(first.UserId)]] == 2,
	"the published reservation matches the admission roster"
)
bridge.updateFlag("stale", function()
	return {
		guildId = "stale",
		name = "stale",
		color = { 1, 2, 3 },
		status = "allocating",
		allocateUntil = rt.baseTime - 1,
		createdAt = rt.baseTime,
		readyAt = rt.baseTime + 1000,
		members = { ["123456"] = { lobby = "elsewhere", name = "Waiting", at = 1 } },
	}
end)
rt:run(3)
assert(bridge.getFlag("stale").status == "recruiting", "an abandoned allocation lease recovers")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS automatic launch: committed concurrent arrivals, retry-safe admission and capacity, expired lease recovery")
