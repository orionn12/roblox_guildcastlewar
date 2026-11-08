--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "alliance-failure" })
rt:mountProject("lobby.project.json")
local handle
local get = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local result = get(service, name)
	if name == "Guilds_v1" then
		handle = result
	end
	return result
end
local store = rt.requireInstance(rt.game.ServerScriptService.Common.GuildStore)
local groups = {}
for i = 1, 3 do
	local ok, value = store.create(1000 + i, "Owner" .. i, "Failure group " .. i, 1)
	assert(ok, "fixture guild must be created before testing peer write failure")
	table.insert(groups, value)
end
assert(store.allianceInvite(groups[1].id, 1001, groups[2].id))
assert(store.allianceInvite(groups[2].id, 1002, groups[1].id), "mutual alliance invite before acceptance")
assert(store.allianceAccept(groups[2].id, 1002, groups[1].id))
assert(
	(store.get(groups[1].id, true).allianceInvites == nil or store.get(groups[1].id, true).allianceInvites[groups[2].id] == nil)
		and #store.summary(store.get(groups[1].id, true)).allianceInvites == 0,
	"mutual alliance invite is scrubbed from both guilds once allied"
)
assert(store.allianceInvite(groups[1].id, 1001, groups[3].id))
assert(store.allianceInvite(groups[2].id, 1002, groups[3].id))
assert(store.allianceAccept(groups[3].id, 1003, groups[2].id))
assert(
	store.get(groups[3].id, true).allianceInvites == nil or store.get(groups[3].id, true).allianceInvites[groups[1].id] == nil,
	"invites from all existing alliance members are cleared on acceptance"
)
local allianceId = store.get(groups[1].id, true).allianceId
local original = handle.UpdateAsync
handle.UpdateAsync = function(self, key, transform)
	if key == "g_" .. groups[2].id then
		error("injected peer write failure")
	end
	return original(self, key, transform)
end
local ok = store.allianceKick(groups[1].id, 1001, groups[3].id)
assert(not ok, "peer storage failure cannot be reported as a successful kick")
handle.UpdateAsync = original
for _, group in groups do
	local actual = store.get(group.id, true)
	assert(actual.allianceId == allianceId and #actual.allies == 2, "failed kick compensates already saved membership changes")
end
assert(store.allianceKick(groups[1].id, 1001, groups[3].id), "retry succeeds after storage recovers")
assert(store.get(groups[3].id, true).allianceId == nil, "target leaves after successful retry")
assert(#store.get(groups[1].id, true).allies == 1 and #store.get(groups[2].id, true).allies == 1, "remaining pair agrees")

-- Also verify allianceDissolve compensates on partial failure instead of leaving a one-sided alliance
handle.UpdateAsync = function(self, key, transform)
	if key == "g_" .. groups[1].id then
		error("injected dissolve write failure")
	end
	return original(self, key, transform)
end
local dissolvedOk = store.allianceDissolve(groups[1].id, 1001)
assert(not dissolvedOk, "allianceDissolve must report failure when a member guild update fails")
handle.UpdateAsync = original
assert(
	store.get(groups[1].id, true).allianceId == allianceId and store.get(groups[2].id, true).allianceId == allianceId,
	"failed allianceDissolve rolls back peers so no one-sided alliance remains"
)
assert(store.allianceDissolve(groups[1].id, 1001), "allianceDissolve succeeds after storage recovers")
assert(store.get(groups[1].id, true).allianceId == nil and store.get(groups[2].id, true).allianceId == nil, "all guilds leave dissolved alliance")
print("PASS alliance peer write failure: no false success, compensation and safe retry")
