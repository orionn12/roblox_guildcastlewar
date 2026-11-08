-- Shared flag cleanup must not erase members who join during an optimistic update.
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "flag-update-conflicts" })
rt:mountProject("lobby.project.json")
local bridge = rt.requireInstance(rt.game.ServerScriptService.Common.MatchBridge)
local service = rt.services.MemoryStoreService
local getMap = service.GetSortedMap
local flags = getMap(service, "Flags_v1")
local update = flags.UpdateAsync
local target, other = "91234", "56789"
local key, phase = "", ""
local conflicts = 0
flags.UpdateAsync = function(self, id, transform, ttl)
	if id ~= key then
		return update(self, id, transform, ttl)
	end
	conflicts += 1
	if phase == "retry" then
		transform(self:GetAsync(id)) -- Discard the first optimistic transform.
		update(self, id, function(old)
			old.members[other] = { lobby = "other", name = "Keep", at = 1 }
			return old
		end, ttl)
	end
	local result = update(self, id, transform, ttl)
	if phase == "afterCommit" then
		update(self, id, function(old)
			old.members[other] = { lobby = "other", name = "Keep", at = 1 }
			return old
		end, ttl)
	end
	return result
end
service.GetSortedMap = function(self, name)
	return if name == "Flags_v1" then flags else getMap(self, name)
end

for _, operation in { "update", "erase" } do
	for _, timing in { "retry", "afterCommit" } do
		local id = operation .. timing
		bridge.updateFlag(id, function()
			return {
				guildId = id,
				name = id,
				color = { 1, 2, 3 },
				members = { [target] = { lobby = "remove", name = "Remove", at = 1 } },
				createdAt = 1,
				updatedAt = 1,
				status = "recruiting",
			}
		end)
		key, phase = id, timing
		if operation == "erase" then
			assert(bridge.eraseUser(tonumber(target), { id }), "erasure completes without deleting the shared flag")
		else
			bridge.updateFlag(id, function(old)
				old.members[target] = nil
				return old
			end)
		end
		key = ""
		local retained = bridge.getFlag(id)
		assert(retained and retained.members[other] and not retained.members[target], operation .. "/" .. timing .. ": retain the concurrent member")
	end
end
assert(conflicts == 4, "both cleanup paths encounter both conflict timings")
bridge.updateFlag("empty", function()
	return { guildId = "empty", members = {}, status = "recruiting", createdAt = 1 }
end)
assert(bridge.getFlag("empty") == nil, "empty flags are absent to callers")
for _, flag in bridge.listFlags() do
	assert(next(flag.members) ~= nil, "empty flags are absent from matchmaking")
end
assert(flags:GetAsync("empty") ~= nil, "empty storage is left to expire rather than removed in a race")
for i = 1, 250 do
	local id = string.format("a-empty-%04d", i)
	bridge.updateFlag(id, function()
		return { guildId = id, members = {}, status = "recruiting", createdAt = 1 }
	end)
end
local visible = bridge.listFlags()
assert(#visible == 4, "expired-looking empty records must not hide active flags beyond the first read page")
assert(
	bridge.updateFlag("empty", function(old)
		assert(old == nil, "a new party must not inherit the empty party's launch state")
		return {
			guildId = "empty",
			members = { [other] = { lobby = "new", name = "Keep", at = 1 } },
			status = "recruiting",
			createdAt = 1,
		}
	end),
	"empty flags can immediately be reused"
)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS shared flags retain concurrent members during retry and after commit; empty flags stay hidden until expiry")
