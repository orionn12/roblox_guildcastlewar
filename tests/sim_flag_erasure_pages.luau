-- 削除対象が201件目以降の期限付き名簿にいる場合と、途中の読取り障害からの再試行。
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")
local fallback = process.args[1] == "fallback"
local rt = Runtime.new({ live = not fallback, jobId = "flag-erasure-pages" })
rt:mountProject("lobby.project.json")
local bridge = rt.requireInstance(rt.game.ServerScriptService.Common.MatchBridge)
local uid, retained = "91234", "56789"
local rangeCalls, flagWrites, failPage = 0, 0, false
if not fallback then
	local service = rt.services.MemoryStoreService
	local get = service.GetSortedMap
	local flags = get(service, "Flags_v1")
	local range, update = flags.GetRangeAsync, flags.UpdateAsync
	flags.GetRangeAsync = function(self, direction, count, lower, upper)
		rangeCalls += 1
		if failPage and rangeCalls == 2 then
			error("second page unavailable")
		end
		return range(self, direction, count, lower, upper)
	end
	flags.UpdateAsync = function(self, ...)
		flagWrites += 1
		return update(self, ...)
	end
	service.GetSortedMap = function(self, name)
		return if name == "Flags_v1" then flags else get(self, name)
	end
end
for i = 1, 401 do
	local id = string.format("f%04d", i)
	assert(
		bridge.updateFlag(id, function()
			return {
				guildId = id,
				name = id,
				color = { 1, 2, 3 },
				members = { [retained] = { lobby = "keep", name = "Keep", at = 1 } },
				recruitQueue = if i == 225 then { [uid] = 100 } else nil,
				createdAt = 1,
				updatedAt = 1,
				status = "recruiting",
			}
		end),
		"prepare flag"
	)
end
for _, i in { 1, 201, 401 } do
	assert(
		bridge.updateFlag(string.format("f%04d", i), function(flag)
			flag.members[uid] = { lobby = "remove", name = "Remove", at = 1 }
			return flag
		end),
		"prepare membership beyond the first page"
	)
end
local untouchedAt = bridge.getFlag("f0200").updatedAt
if not fallback then
	rangeCalls, flagWrites, failPage = 0, 0, true
	assert(not bridge.eraseUser(tonumber(uid)), "a failed later page cannot report erasure success")
	assert(flagWrites == 0, "all pages must be read before changing discovered flags")
	assert(bridge.getFlag("f0001").members[uid] ~= nil, "failed scan preserves discovered memberships for retry")
	rangeCalls, flagWrites, failPage = 0, 0, false
end
assert(bridge.eraseUser(tonumber(uid)), "erase memberships through all pages")
for _, i in { 1, 201, 401 } do
	local flag = bridge.getFlag(string.format("f%04d", i))
	assert(flag and flag.members[uid] == nil and flag.members[retained] ~= nil, "remove only the target and retain the other member")
end
assert(bridge.getFlag("f0225").recruitQueue[uid] == nil, "remove recruitment entries beyond the first page")
assert(bridge.getFlag("f0200").updatedAt == untouchedAt, "unrelated flags remain unchanged")
if not fallback then
	assert(rangeCalls == 3 and flagWrites == 4, "401 flags use three read pages and only four relevant writes")
end
assert(bridge.eraseUser(tonumber(uid)), "repeating completed erasure is safe")
print("PASS paginated flag erasure, late-page failure, retry and unrelated members", if fallback then "fallback" else "live")
