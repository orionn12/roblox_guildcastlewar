--!strict
-- Independent module states share one simulated DataStore service (not real servers).
local Runtime = require("./sim/Runtime")
local a = Runtime.new({ live = true, jobId = "erase-owner" })
a:mountProject("lobby.project.json")
local first = a.requireInstance(a.game.ServerScriptService.Common.PlayerStore)
local dsHandle = a.services.DataStoreService:GetDataStore("PlayerData_v1")
local player = a:addPlayer("EraseFence")
local uid, key = player.UserId, "u_" .. player.UserId
assert(first.load(player))
assert(first.release(player))
a:removePlayer(player)

local b = a
local second = a:require({ modules = {}, values = a.server.values }, a.game.ServerScriptService.Common.PlayerStore)
local stalePlayer = b:addPlayer("StaleSession", function(p)
	p.UserId = uid
end)
assert(second.load(stalePlayer))
local bucket = a.stores.data.PlayerData_v1
bucket[key].lock.at -= 100 -- a lost session whose lease has expired
local originalGold = bucket[key].gold.free
local claimedToken
local ok = first.erase(uid, function()
	claimedToken = bucket[key].erasing
	assert(type(claimedToken) == "string", "claim persists before related cleanup")
	assert(not first.erase(uid), "same-server overlapping erasure is refused")
	assert(not second.erase(uid), "other-server overlapping erasure is refused")
	assert(not second.save(stalePlayer), "expired session cannot overwrite the deletion claim")
	assert(bucket[key].gold.free == originalGold, "rejected stale save preserves profile")
	local joining = b:addPlayer("Rejoining", function(p)
		p.UserId = uid
	end)
	assert(second.load(joining) == nil and joining.Parent == nil, "rejoin is refused during cleanup")
	assert(first.prepareRecovery(bucket[key]) == nil, "deletion claim cannot become a recovery candidate")
	return false
end)
assert(not ok and bucket[key].erasing == claimedToken, "failed cleanup leaves retryable fenced profile")
assert(not second.erase(uid), "other server cannot silently take over an interrupted cleanup")
assert(
	first.erase(uid, function()
		return true
	end),
	"original server can retry its claim"
)
assert(bucket[key] == nil, "successful retry deletes current profile")
assert(not second.save(stalePlayer), "stale session cannot recreate a deleted profile")

local fresh = b:addPlayer("FreshAfterErase", function(p)
	p.UserId = uid
end)
assert(second.load(fresh), "a new profile is allowed only after erasure has finished")
assert(second.release(fresh))
b:removePlayer(fresh)
assert(not first.erase(uid, nil, "interrupted-server-token"), "stale resume token must not erase a fresh post-erasure profile without matching erasing marker")
assert(bucket[key] ~= nil and bucket[key].erasing == nil, "fresh post-erasure profile remains intact")
bucket[key].erasing = "interrupted-server-token"
bucket[key].lock = { jobId = "erase:interrupted-server-token", at = a.baseTime - 200 }
assert(not first.erase(uid), "timeout alone does not grant takeover of a potentially live deletion")
assert(first.erase(uid, nil, "interrupted-server-token"), "explicit offline maintenance can resume the exact interrupted claim")
assert(bucket[key] == nil, "exact interrupted claim is removed")
-- A request can commit on the backend and still report a transport failure.
-- Inject the failure after the real mock UpdateAsync has already stored the marker.
local getStore = a.services.DataStoreService.GetDataStore
local uncertainClaim = true
a.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getStore(service, name)
	if name == "PlayerData_v1" then
		local update = handle.UpdateAsync
		function handle.UpdateAsync(self, requestedKey, transform)
			local result = update(self, requestedKey, transform)
			if uncertainClaim and result then
				uncertainClaim = false
				error("commit succeeded but response was lost")
			end
			return result
		end
	end
	return handle
end
-- Existing PlayerStore holds an earlier handle, so load an independent module state.
local uncertain = a:require({ modules = {}, values = a.server.values }, a.game.ServerScriptService.Common.PlayerStore)
assert(not uncertain.erase(uid), "ambiguous claim response reports failure")
assert(type(bucket[key].erasing) == "string", "backend claim was actually committed")
assert(uncertain.erase(uid), "retry retains the token from the ambiguous committed claim")
assert(bucket[key] == nil, "ambiguous claim retry completes erasure")
assert(dsHandle:GetAsync(key) == nil, "deletion is visible through another datastore handle")
for _, badId in { 0, -1, math.huge, 1.5 } do
	assert(not first.erase(badId), "invalid user id must not create a deletion marker")
end
assert(#a.errors == 0 and #b.errors == 0, "no scheduled runtime errors")
print("PASS erasure fencing: concurrent claims, stale saves, rejoin, retry and explicit offline resume")
