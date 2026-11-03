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

-- Maintenance must replace indexes, removing stale keys as well as setting valid ones.
local indexNames = { "GuildRanking_v1", week, "GuildRecruiting_v1", "GuildResultQueueIndex_v1" }
for _, name in indexNames do
	local handle = ds:GetOrderedDataStore(name)
	local keys = {}
	for key in rt.stores.data[name] do
		table.insert(keys, key)
	end
	for _, key in keys do
		handle:RemoveAsync(key)
	end
end
for _, guild in rt.stores.data.Guilds_v1 do
	if not guild.dissolved then
		ds:GetOrderedDataStore("GuildRanking_v1"):SetAsync(guild.id, guild.stats.points)
		if guild.weekly then
			ds:GetOrderedDataStore("GuildRankingWeek_" .. guild.weekly.week):SetAsync(guild.id, guild.weekly.points)
		end
		if guild.recruitPublished then
			ds:GetOrderedDataStore("GuildRecruiting_v1"):SetAsync(guild.id, rt.baseTime)
		end
	end
end
for key, item in rt.stores.data.GuildResultQueue_v1 do
	ds:GetOrderedDataStore("GuildResultQueueIndex_v1"):SetAsync(key, item.at)
end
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
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS offline world recovery rehearsal: profiles, guilds, names, queue, stale index removal, exact-once pending results")
