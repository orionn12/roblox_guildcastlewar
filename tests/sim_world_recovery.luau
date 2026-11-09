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

-- Production DataRecovery is exercised for both profiles and shared stores; only version transport is mocked.
local sharedVersions: { [string]: { [string]: string } } = {}
local knownSharedKeys: { [string]: { string } } = {}
for _, name in shared do
	sharedVersions[name] = {}
	knownSharedKeys[name] = {}
	for key in snapshot[name] do
		table.insert(knownSharedKeys[name], key)
	end
	for key in rt.stores.data[name] do
		sharedVersions[name][key] = "damaged-shared-" .. key
	end
end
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
	elseif table.find(shared, name) ~= nil then
		local get = handle.GetAsync
		function handle.GetAsync(self, key, options)
			local val = get(self, key, options)
			if val == nil then
				return nil, nil
			end
			return val,
				{
					Version = sharedVersions[name][key] or "damaged-shared-" .. key,
					GetUserIds = function()
						return {}
					end,
					GetMetadata = function()
						return { sharedRehearsal = true }
					end,
				}
		end
		function handle.ListVersionsAsync(_, key, direction, minTime, maxTime, pageSize)
			assert(direction.Name == "Descending" and minTime == nil and pageSize == 50, "shared version query uses Descending and pageSize 50")
			assert(maxTime == (rt.baseTime - 60) * 1000, "shared version query uses cutoffMillis")
			if snapshot[name][key] ~= nil then
				return {
					GetCurrentPage = function()
						return { { Version = "before-release", IsDeleted = false } }
					end,
				}
			end
			return {
				GetCurrentPage = function()
					return {}
				end,
			}
		end
		function handle.GetVersionAsync(_, key, version)
			assert(version == "before-release", "read the approved pre-release shared version")
			return copy(snapshot[name][key])
		end
		local update = handle.UpdateAsync
		function handle.UpdateAsync(self, key, fn)
			return update(self, key, function(current)
				local info = if current == nil
					then nil
					else {
						Version = sharedVersions[name][key] or "damaged-shared-" .. key,
						GetUserIds = function()
							return {}
						end,
						GetMetadata = function()
							return { sharedRehearsal = true }
						end,
					}
				local updated = fn(current, info)
				if updated ~= nil then
					sharedVersions[name][key] = "restored-shared-" .. key
				end
				return updated
			end)
		end
		local remove = handle.RemoveAsync
		function handle.RemoveAsync(self, key)
			sharedVersions[name][key] = nil
			return remove(self, key)
		end
	end
	return handle
end
local recovery = rt.requireInstance(common.DataRecovery)
for _, player in { a, b } do
	assert(recovery.restore(player.UserId, "before-release", "damaged-version"))
end

-- Production DataRecovery.planSharedAt and restoreSharedBatch with version-mismatch fencing.
local writesBeforeSharedPlan = rt.stores.writes
local cutoffMillis = (rt.baseTime - 60) * 1000
local sharedPlan, sharedPlanErr = recovery.planSharedAt(cutoffMillis, knownSharedKeys)
assert(sharedPlan and sharedPlanErr == nil, "build read-only shared recovery plan across Guilds_v1, GuildNames_v1, and GuildResultQueue_v1")
assert(rt.stores.writes == writesBeforeSharedPlan, "planSharedAt must never write to any store")
assert(#sharedPlan.requests == 6 and #sharedPlan.blocked == 1, "6 pre-cutoff shared keys planned for restore; 1 post-cutoff orphan key flagged in blocked")
assert(
	sharedPlan.blocked[1].storeName == "GuildNames_v1" and sharedPlan.blocked[1].key == "wrong-name" and sharedPlan.blocked[1].reason == "missing-source",
	"post-cutoff key without pre-cutoff version is reported in blocked"
)
local badVerOk, badVerReason = recovery.restoreShared("Guilds_v1", "g_" .. ga.id, "before-release", "wrong-expected-version")
assert(not badVerOk and badVerReason == "changed-version", "restoreShared refuses to overwrite when expectedVersion does not match")
local badRemOk, badRemReason = recovery.restoreShared("GuildNames_v1", "wrong-name", nil, "wrong-expected-version")
assert(not badRemOk and badRemReason == "changed-version", "restoreShared refuses to remove post-cutoff key when expectedVersion does not match")
local fullSharedRequests = table.clone(sharedPlan.requests)
table.insert(fullSharedRequests, {
	storeName = "GuildNames_v1",
	key = "wrong-name",
	sourceVersion = nil,
	expectedVersion = sharedPlan.blocked[1].expectedVersion :: string,
})
local batchOk, batchResults = recovery.restoreSharedBatch(fullSharedRequests)
assert(batchOk and #batchResults == 7, "restoreSharedBatch restores all 6 pre-cutoff keys and removes 1 post-cutoff orphan key")
-- 旧形式の名前予約はギルドIDの文字列。表形式と同じ過去版復旧の経路で戻せること。
snapshot.GuildNames_v1["legacy reservation"] = ga.id
rt.stores.data.GuildNames_v1["legacy reservation"] = "damaged-owner"
sharedVersions.GuildNames_v1["legacy reservation"] = "legacy-damaged-version"
local legacyOk, legacyWhy = recovery.restoreShared("GuildNames_v1", "legacy reservation", "before-release", "legacy-damaged-version")
assert(legacyOk and rt.stores.data.GuildNames_v1["legacy reservation"] == ga.id, "文字列形式の名前予約を復旧: " .. tostring(legacyWhy))
snapshot.GuildNames_v1["legacy reservation"] = nil
rt.stores.data.GuildNames_v1["legacy reservation"] = nil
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
rt.stores.data.PlayerData_v1["u_" .. a.UserId].pendingGuilds = { "ghost-pending-guild" }
rt.stores.data.Guilds_v1["g_" .. ga.id].members["999999"] = "GhostMember"
rt.stores.data.Guilds_v1["g_" .. ga.id].pending = { ["888888"] = "GhostApplicant" }
rt.stores.data.Guilds_v1["g_" .. ga.id].roles = { [tostring(a.UserId)] = "leader", ["777777"] = "officer" }
rt.stores.data.Guilds_v1["g_" .. gb.id].allianceId = "al_broken"
rt.stores.data.Guilds_v1["g_" .. gb.id].allies = { ga.id }
rt.stores.data.Guilds_v1["g_" .. gb.id].allianceInvites = { ["dissolved1"] = { fromName = "Old Dissolved", at = rt.baseTime } }
rt.stores.data.GuildResultQueue_v1["m_orphan|dissolved1"] = {
	id = "dissolved1",
	matchId = "m_orphan",
	at = rt.baseTime,
	result = { won = true, points = 10, xp = 5, captures = 1 },
}
local badWorld, detectedIssues = recovery.verifyWorldConsistency()
assert(
	not badWorld and detectedIssues and #detectedIssues >= 9,
	"detect one-sided player/guild membership, pending applications, roles, alliance invites, and orphan result queue"
)
assert(rt.stores.writes == writesBeforeAudit, "verifyWorldConsistency writes nothing even when anomalies are found")
local foundKinds: { [string]: boolean } = {}
for _, issue in detectedIssues :: any do
	foundKinds[issue.kind] = true
end
assert(
	foundKinds["one-sided-player-guild"]
		and foundKinds["one-sided-guild-member"]
		and foundKinds["member-count-mismatch"]
		and foundKinds["one-sided-alliance"]
		and foundKinds["one-sided-player-pending"]
		and foundKinds["one-sided-guild-pending"]
		and foundKinds["non-member-role"]
		and foundKinds["dangling-alliance-invite"]
		and foundKinds["orphan-result-queue"],
	"all injected consistency issue kinds are reported"
)

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS offline world recovery rehearsal: profiles, guilds, names, queue, stale index removal, exact-once pending results")
