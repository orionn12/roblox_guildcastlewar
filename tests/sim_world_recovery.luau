--!strict
-- Offline rehearsal of the maintenance sequence, not a production restore command.
-- Historical responses and the operator's shared-store writes are simulated here.
local Runtime = require("./sim/Runtime")
local serde = require("@lune/serde")
local rt = Runtime.new({ live = true, jobId = "world-recovery-rehearsal" })
rt:mountProject("lobby.project.json")
local common = rt.game.ServerScriptService.Common
local ds = rt.services.DataStoreService
local guilds = rt.requireInstance(common.GuildStore)
local profiles = rt.requireInstance(common.PlayerStore)
local progression = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Progression)
local function copy(value)
	return serde.decode("json", serde.encode("json", value))
end
local a, b = rt:addPlayer("RecoveryA"), rt:addPlayer("RecoveryB")
local madeA, ga = guilds.create(a.UserId, a.Name, "Recovery Amber", 1)
local madeB, gb = guilds.create(b.UserId, b.Name, "Recovery Birch", 2)
assert(madeA and madeB and type(ga) == "table" and type(gb) == "table", "create two independent guild fixtures")
local first = { xp = 10, won = true, captures = 1, points = 50 }
local pending = { xp = 4, won = false, captures = 0, points = 20 }
assert(guilds.addResult(ga.id, first, "already-applied"))
assert(guilds.addResult(gb.id, first, "birch-applied"))
-- A stale queue item and an unapplied one both existed at the recovery cutoff.
assert(guilds.queueResult(ga.id, first, "already-applied"))
assert(guilds.queueResult(ga.id, pending, "pending-at-cutoff"))
local pastProfiles = {}
for _, pair in { { a, ga }, { b, gb } } do
	local player, guild = pair[1], pair[2]
	assert(profiles.load(player))
	profiles.update(player, function(data)
		data.gold.free = 777
		data.guildId, data.guildIds = guild.id, { guild.id }
		data.receipts = { "preserved-purchase" }
	end)
	assert(profiles.release(player))
	local key = "u_" .. player.UserId
	pastProfiles[key] = copy(rt.stores.data.PlayerData_v1[key])
	rt.stores.data.PlayerData_v1[key].gold.free = 1
	rt:removePlayer(player)
end
local shared = { "Guilds_v1", "GuildNames_v1", "GuildResultQueue_v1" }
local snapshot = {}
for _, name in shared do
	snapshot[name] = copy(rt.stores.data[name])
end
local week = "GuildRankingWeek_" .. progression.weekNumber(rt.baseTime)
-- A bad release corrupts both primary records and derived indexes.
rt.stores.data.Guilds_v1["g_" .. ga.id].stats.points = 9000
rt.stores.data.GuildRanking_v1[ga.id] = 9000
rt.stores.data[week][ga.id] = 9000
rt.stores.data.GuildRanking_v1["orphan-guild"] = 99999
rt.stores.data.GuildRecruiting_v1 = { ["orphan-guild"] = rt.baseTime }
rt.stores.data.GuildResultQueueIndex_v1 = { ["orphan-queue"] = rt.baseTime }
rt.stores.data.GuildResultQueue_v1 = {}
rt.stores.data.GuildNames_v1 = { ["wrong-name"] = "orphan-guild" }

-- Production DataRecovery is exercised for profiles; only version transport is mocked.
local getStore = ds.GetDataStore
ds.GetDataStore = function(service, name)
	local handle = getStore(service, name)
	if name == "PlayerData_v1" then
		function handle.GetVersionAsync(_, key, version)
			assert(version == "before-release", "read the approved pre-release profile version")
			return copy(pastProfiles[key])
		end
		local update = handle.UpdateAsync
		function handle.UpdateAsync(self, key, fn)
			return update(self, key, function(current)
				return fn(current, {
					Version = "damaged-version",
					GetUserIds = function()
						return { tonumber(key:sub(3)) }
					end,
					GetMetadata = function()
						return { rehearsal = true }
					end,
				})
			end)
		end
	end
	return handle
end
local recovery = rt.requireInstance(common.DataRecovery)
for _, player in { a, b } do
	assert(recovery.restore(player.UserId, "before-release", "damaged-version"))
end

-- Operator-controlled shared restoration in an offline fixture only. No live command.
for _, name in shared do
	local handle = ds:GetDataStore(name)
	local keys = {}
	for key in rt.stores.data[name] do
		keys[key] = true
	end
	for key in snapshot[name] do
		keys[key] = true
	end
	for key in keys do
		if snapshot[name][key] then
			handle:UpdateAsync(key, function()
				return copy(snapshot[name][key])
			end)
		else
			handle:RemoveAsync(key)
		end
	end
end
-- Normal result delivery intentionally uses max(old, points); it cannot lower a bad rank.
assert(guilds.addResult(ga.id, first, "already-applied"))
assert(rt.stores.data.GuildRanking_v1[ga.id] == 9000, "normal writes cannot repair inflated rankings")
-- Keep an extra orphan reservation, a dissolved guild's stale index entries, and a missing active name reservation so rebuildGuildIndexes repairs all of them.
rt.stores.data.GuildNames_v1["wrong-name"] = "orphan-guild"
rt.stores.data.GuildNames_v1["recovery birch"] = nil
rt.stores.data.Guilds_v1["g_" .. ga.id].recruitPublished = true
rt.stores.data.Guilds_v1["g_" .. gb.id].recruitPublished = true
local preservedRecruitAt = rt.baseTime - 3600
rt.stores.data.GuildRecruiting_v1[gb.id] = preservedRecruitAt
rt.stores.data.Guilds_v1["g_dissolved1"] = {
	id = "dissolved1",
	name = "Old Dissolved",
	dissolved = true,
	stats = { matches = 5, wins = 2, captures = 3, points = 500 },
	weekly = { week = progression.weekNumber(rt.baseTime), points = 500 },
	recruitPublished = true,
}
rt.stores.data.GuildRanking_v1["dissolved1"] = 500
rt.stores.data[week]["dissolved1"] = 500
rt.stores.data.GuildRecruiting_v1["dissolved1"] = rt.baseTime
rt.stores.data.GuildNames_v1["old dissolved"] = { id = "dissolved1", at = rt.baseTime }
for i = 1, 105 do
	rt.stores.data.GuildRanking_v1["orphan-page-" .. i] = i
end

-- Production DataRecovery.rebuildGuildIndexes replaces derived indexes, removing stale keys and orphan name reservations.
local badOk, badReason = recovery.rebuildGuildIndexes(0)
assert(not badOk and badReason == "invalid-time", "reject invalid timestamp for index rebuild")
local rebuilt, rebuildErr = recovery.rebuildGuildIndexes(rt.baseTime)
assert(rebuilt and rebuildErr == nil, "rebuild derived guild indexes and clean orphan name reservations")
assert(rt.stores.data.GuildRanking_v1["orphan-page-105"] == nil, "remove stale ranking entries across multiple sorted pages")
assert(
	rt.stores.data.GuildRanking_v1["dissolved1"] == nil
		and rt.stores.data[week]["dissolved1"] == nil
		and rt.stores.data.GuildRecruiting_v1["dissolved1"] == nil
		and rt.stores.data.GuildNames_v1["old dissolved"] == nil,
	"dissolved guilds are purged from all ranking, recruiting, and name indexes"
)
assert(
	rt.stores.data.GuildNames_v1["recovery birch"] and rt.stores.data.GuildNames_v1["recovery birch"].id == gb.id,
	"missing name reservation for active guild is restored"
)
assert(rt.stores.data.GuildRecruiting_v1[ga.id] == rt.baseTime, "recruiting index is restored for active recruiting guild missing an entry")
assert(
	rt.stores.data.GuildRecruiting_v1[gb.id] == preservedRecruitAt,
	"existing positive recruiting timestamp is preserved instead of overwritten by rebuild timestamp"
)
local writesBeforeIdempotentRebuild = rt.stores.writes
local rebuiltAgain, rebuildAgainErr = recovery.rebuildGuildIndexes(rt.baseTime)
assert(rebuiltAgain and rebuildAgainErr == nil, "idempotent rebuildGuildIndexes succeeds")
assert(
	rt.stores.writes == writesBeforeIdempotentRebuild,
	"rebuildGuildIndexes performs zero DataStore/OrderedDataStore writes when indexes are already synchronized"
)
assert(guilds.drainQueue(10) == 2, "restored queue is discoverable after rebuilding its index")
assert(guilds.drainQueue(10) == 0, "resuming processing cannot apply the queue twice")
local final = guilds.get(ga.id, true)
assert(final.stats.points == 70 and final.stats.matches == 2, "old queued result deduplicated; pending result applied once")
assert(rt.stores.data.GuildRanking_v1[ga.id] == 70 and rt.stores.data[week][ga.id] == 70, "both rankings match restored points")
assert(rt.stores.data.GuildRanking_v1["orphan-guild"] == nil, "remove stale ranking entries")
assert(rt.stores.data.GuildRecruiting_v1["orphan-guild"] == nil, "remove stale recruitment entries")
assert(rt.stores.data.GuildResultQueueIndex_v1["orphan-queue"] == nil, "remove stale queue index entries")
assert(rt.stores.data.GuildNames_v1["wrong-name"] == nil, "remove corrupt name reservations")
for _, pair in { { a, ga }, { b, gb } } do
	local player, guild = pair[1], pair[2]
	local profile = rt.stores.data.PlayerData_v1["u_" .. player.UserId]
	local restored = guilds.get(guild.id, true)
	assert(profile.gold.free == 777 and profile.receipts[1] == "preserved-purchase", "restore balance without rewinding receipts")
	assert(profile.guildId == guild.id and restored.members[tostring(player.UserId)] == player.Name, "membership is reciprocal")
	assert(restored.ownerId == player.UserId and restored.memberCount == 1, "guild ownership and member count remain consistent")
end

-- Step 2 & Step 5 read-only consistency audit (verifyWorldConsistency)
local writesBeforeAudit = rt.stores.writes
local validWorld, worldIssues, auditErr = recovery.verifyWorldConsistency()
assert(validWorld and worldIssues and #worldIssues == 0 and auditErr == nil, "clean restored world passes read-only consistency audit")
assert(rt.stores.writes == writesBeforeAudit, "verifyWorldConsistency is strictly read-only")

-- Inject reciprocal mismatches and verify that verifyWorldConsistency detects each one without writing.
rt.stores.data.PlayerData_v1["u_" .. a.UserId].guildIds = { ga.id, "ghost-guild" }
rt.stores.data.Guilds_v1["g_" .. ga.id].members["999999"] = "GhostMember"
rt.stores.data.Guilds_v1["g_" .. gb.id].allianceId = "al_broken"
rt.stores.data.Guilds_v1["g_" .. gb.id].allies = { ga.id }
local badWorld, detectedIssues = recovery.verifyWorldConsistency()
assert(
	not badWorld and detectedIssues and #detectedIssues >= 4,
	"detect one-sided player guild, one-sided guild member, memberCount mismatch, and one-sided alliance"
)
assert(rt.stores.writes == writesBeforeAudit, "verifyWorldConsistency writes nothing even when anomalies are found")
local foundKinds: { [string]: boolean } = {}
for _, issue in detectedIssues :: any do
	foundKinds[issue.kind] = true
end
assert(
	foundKinds["one-sided-player-guild"] and foundKinds["one-sided-guild-member"] and foundKinds["member-count-mismatch"] and foundKinds["one-sided-alliance"],
	"all injected consistency issue kinds are reported"
)

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS offline world recovery rehearsal: profiles, guilds, names, queue, stale index removal, exact-once pending results")
