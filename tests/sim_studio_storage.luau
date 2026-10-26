--!strict
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")
if process.args[1] == "transient" then
	-- Studio with working APIs must retain persistence after a transient probe failure.

	local retry = Runtime.new({ live = true, jobId = "studio-api-enabled" })
	retry.services.RunService.IsStudio = function()
		return true
	end
	local getStore = retry.services.DataStoreService.GetDataStore
	local attempts = 0
	retry.services.DataStoreService.GetDataStore = function(service, name)
		local ds = getStore(service, name)
		if name == "Guilds_v1" then
			local getAsync = ds.GetAsync
			ds.GetAsync = function(self, key)
				if key == "__studio_access_probe" then
					attempts += 1
					if attempts == 1 then
						error("503: transient service failure")
					end
				end
				return getAsync(self, key)
			end
		end
		return ds
	end
	retry:mountProject("lobby.project.json")
	local persistent = retry.requireInstance(retry.game:GetService("ServerScriptService").Common.GuildStore)
	local created, result = persistent.create(12345, "Owner", "PersistentGuild", 1)
	assert(created and type(result) == "table", "retry succeeds after transient failure")
	assert(attempts == 2, "Studio access is rechecked then cached")
	assert(retry.stores.data.Guilds_v1["g_" .. result.id], "working Studio APIs still persist the guild")
	assert(#retry.errors == 0, table.concat(retry.errors, "\n"))
	print("PASS Studio transient probe failure retries without discarding persistence")

	return
end
-- Published Studio can acquire DataStore handles while every API request is denied.
local rt = Runtime.new({ live = true, jobId = "studio-api-disabled" })
rt.services.RunService.IsStudio = function()
	return true
end
local deniedReads, deniedWrites, rankingReads = 0, 0, 0
local original = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local ds = original(service, name)
	ds.GetAsync = function()
		deniedReads += 1
		error("403: Studio access to APIs is not allowed.")
	end
	ds.UpdateAsync = function()
		deniedWrites += 1
		error("403: Cannot write to DataStore from studio if API access is not enabled.")
	end
	return ds
end
local originalRanking = rt.services.DataStoreService.GetOrderedDataStore
rt.services.DataStoreService.GetOrderedDataStore = function(service, name)
	local ds = originalRanking(service, name)
	ds.GetSortedAsync = function()
		rankingReads += 1
		error("403: Studio access to APIs is not allowed.")
	end
	return ds
end
rt:mountProject("lobby.project.json")
local common = rt.game:GetService("ServerScriptService").Common
local playerStore = rt.requireInstance(common.PlayerStore)
local guildStore = rt.requireInstance(common.GuildStore)
local p = rt:addPlayer("StudioPlayer")
assert(playerStore.load(p) and playerStore.isMemoryOnly(), "Studio player uses a practice profile")
local ok, guild = guildStore.create(p.UserId, p.Name, "PracticeGuild", 1)
assert(ok and type(guild) == "table", "guild creation remains playable without APIs")
for _ = 1, 5 do
	guildStore.topRanking(12)
	guildStore.topRanking(6, true)
end
assert(deniedReads == 1 and deniedWrites == 1, "each store detects denied access once")
assert(rankingReads == 0, "no repeating live ranking requests after Studio fallback")
assert(playerStore.save(p, false), "practice saves stay in memory")
assert(deniedWrites == 1 and #rt.errors == 0, "practice data is never written over live data")
print("PASS published Studio without API access: player and guild practice data, no ranking retry loop")
