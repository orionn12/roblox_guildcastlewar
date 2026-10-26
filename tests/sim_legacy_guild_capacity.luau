--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "legacy-guild-capacity" })
rt:mountProject("lobby.project.json")
local originalDataStore = rt.stores.dataStore
local raced = false
rt.stores.dataStore = function(name)
	local ds = originalDataStore(name)
	local originalGet = ds.GetAsync
	ds.GetAsync = function(self, key)
		local stale = originalGet(self, key)
		if key == "g_RACE55" and not raced then
			raced = true
			rt.stores.data.Guilds_v1[key] = rt.stores.data.Guilds_v1.g_OLD55
		end
		return stale
	end
	return ds
end
local store = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.GuildStore)
local guild = {
	id = "OLD55",
	name = "Old test guild",
	ownerId = 55,
	colorIndex = 1,
	members = {},
	roles = { ["54"] = "sub" },
	perms = {},
	memberCount = 55,
	xp = 0,
	stats = { matches = 0, wins = 0, captures = 0, points = 0 },
	createdAt = rt.baseTime,
}
for i = 1, 55 do
	guild.members[tostring(i)] = "Member" .. i
	guild.perms[tostring(i)] = { open = true }
end
rt.stores.data.Guilds_v1["g_OLD55"] = guild
local result, loaded = store.read("OLD55", true)
assert(loaded and result.memberCount == 50, "old test guild is atomically reduced to 50")
assert(result.members["55"] and result.members["54"], "master and subleader are kept")
assert(not result.members["49"] and not result.members["53"], "remaining members use a stable user ID order")
assert(not result.perms["49"], "removed members retain no old permission")
assert(rt.stores.data.Guilds_v1["g_OLD55"].memberCount == 50 and result.legacyTrimAt, "cleanup is persisted")
local stamp = result.legacyTrimAt
local again = store.get("OLD55", true)
assert(again.legacyTrimAt == stamp and again.members["55"], "repeated reads do not remove more members")
-- Simulate a second server completing cleanup between GetAsync and UpdateAsync.
rt.stores.data.Guilds_v1.g_RACE55 = guild
local concurrent, raceLoaded = store.read("RACE55", true)
assert(raced and raceLoaded and concurrent.memberCount == 50, "concurrent cleanup returns the current guild")
assert(not concurrent.members["49"], "stale oversized membership is never cached")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 旧55人ギルドを50人へ整理・役職保護・権限撤去・冪等性 OK")
