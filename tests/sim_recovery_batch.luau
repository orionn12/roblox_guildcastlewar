--!strict
local Runtime = require("./sim/Runtime")
local serde = require("@lune/serde")
local rt = Runtime.new({ live = true, jobId = "batch-recovery" })
rt:mountProject("lobby.project.json")
local common = rt.game.ServerScriptService.Common
local playerStore = rt.requireInstance(common.PlayerStore)
local bucket = rt.stores.data.PlayerData_v1
local past, versions = {}, {}
local function copy(value)
	return serde.decode("json", serde.encode("json", value))
end
for i = 1, 55 do
	local key = "u_" .. (10000 + i)
	local profile = playerStore.prepareRecovery({ version = 9, gold = { free = 1000 + i, paid = 100 }, points = i })
	assert(profile, "valid fixture migrates to a recoverable profile")
	profile.guildId, profile.guildIds = "past-guild", { "past-guild" }
	profile.receipts = { "purchase-" .. i }
	past[key] = copy(profile)
	profile.gold.free, profile.points = 0, 0
	profile.guildId, profile.guildIds = "present-guild", { "present-guild" }
	bucket[key], versions[key] = profile, "current-" .. i
end
bucket.u_10052.receipts = { "purchase-52", "later-purchase" }
bucket.u_10053.lock = { jobId = "live-server", at = rt.baseTime }
bucket.u_10054.erasing = "deletion-in-progress"
local failPage = false
local getStore = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getStore(service, name)
	if name ~= "PlayerData_v1" then
		return handle
	end
	local get, update, list = handle.GetAsync, handle.UpdateAsync, handle.ListKeysAsync
	local function info(key)
		return {
			Version = versions[key],
			GetUserIds = function()
				return { tonumber(key:sub(3)) }
			end,
			GetMetadata = function()
				return { preserve = true }
			end,
		}
	end
	function handle.GetAsync(self, key, options)
		assert(options and options.UseCache == false, "recovery planning bypasses stale local cache")
		return get(self, key), info(key)
	end
	function handle.UpdateAsync(self, key, transform)
		return update(self, key, function(value)
			local result, userIds, metadata = transform(value, info(key))
			if result then
				assert(userIds[1] == tonumber(key:sub(3)) and metadata.preserve, "restore retains current user ids and metadata")
				versions[key] ..= "-restored"
			end
			return result
		end)
	end
	function handle.ListVersionsAsync(_, key, direction, minTime, maxTime, pageSize)
		assert(direction.Name == "Descending", "select newest version before cutoff")
		assert(minTime == nil and maxTime == (rt.baseTime - 60) * 1000 and pageSize == 50, "version query uses exact requested time")
		return {
			GetCurrentPage = function()
				return { { Version = "past", IsDeleted = key == "u_10055" } }
			end,
		}
	end
	function handle.GetVersionAsync(_, key, version)
		assert(version == "past", "read the selected past version")
		return copy(past[key])
	end
	function handle.ListKeysAsync(self, prefix, size)
		local pages = list(self, prefix, size)
		local advance = pages.AdvanceToNextPageAsync
		function pages.AdvanceToNextPageAsync(self)
			if failPage then
				error("second page unavailable")
			end
			advance(self)
		end
		return pages
	end
	return handle
end
local recovery = rt.requireInstance(common.DataRecovery)
local writes = rt.stores.writes
local plan, why = recovery.planAt((rt.baseTime - 60) * 1000)
assert(plan, tostring(why))
assert(#plan.requests == 51 and #plan.blocked == 4, "all 55 keys on two pages are classified")
local reasons = {}
for _, blocked in plan.blocked do
	reasons[blocked.userId] = blocked.reason
end
assert(reasons[10052] == "receipts-changed", "new purchases are excluded")
assert(reasons[10053] == "player-online", "live server lock is excluded")
assert(reasons[10054] == "erasure-pending", "deletion in progress is excluded")
assert(reasons[10055] == "missing-source", "do not skip a deleted version and resurrect older data")
assert(rt.stores.writes == writes, "planning must never write")
failPage = true
assert(recovery.planAt((rt.baseTime - 60) * 1000) == nil, "page failure must not return an apparently complete plan")
failPage = false
assert(recovery.planAt(math.huge) == nil, "invalid cutoff is refused")
assert(not recovery.restoreBatch({ plan.requests[1], plan.requests[1] }), "duplicate users are refused before writes")
assert(rt.stores.writes == writes, "invalid batch does not write")
local ok, results = recovery.restoreBatch(plan.requests)
assert(ok and #results == 51, "bulk restore all eligible profiles")
for i = 1, 51 do
	local data = bucket["u_" .. (10000 + i)]
	assert(data.gold.free == 1000 + i and data.gold.paid == 100 and data.points == i, "all eligible balances restored")
	assert(data.guildId == "present-guild" and data.guildIds[1] == "present-guild", "current shared guild links retained")
	assert(data.receipts[1] == "purchase-" .. i and data.lock == nil, "purchase id retained without old server lock")
end
-- A subsequent request can race even after a complete read-only plan.
local partial = {
	{ userId = 10001, sourceVersion = "past", expectedVersion = versions.u_10001 },
	{ userId = 10002, sourceVersion = "past", expectedVersion = "stale-version" },
	{ userId = 10003, sourceVersion = "past", expectedVersion = versions.u_10003 },
}
local before = versions.u_10003
local finished, attempted = recovery.restoreBatch(partial)
assert(not finished and #attempted == 2 and attempted[1].ok and not attempted[2].ok, "report the exact success and failure prefix")
assert(attempted[2].reason == "changed-version" and versions.u_10003 == before, "stop at failure and report exact partial success")
assert(#rt.errors == 0, "no scheduled runtime errors")
print("PASS read-only recovery plan: 55 profiles, paging failure, purchase/deletion/live exclusions; bulk and partial restore")
