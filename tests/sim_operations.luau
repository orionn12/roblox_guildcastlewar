--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "operations" })
rt:mountProject("lobby.project.json")
local common, shared = rt.game.ServerScriptService.Common, rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
rt.requireInstance(common.OperationsService).start()
local user = rt:addPlayer("Visitor")
local owner = rt:addPlayer("Owner", function(p)
	p.UserId = 9704392268
end)
local function request(player, action, payload)
	rt:run(11)
	return rt:invokeServer("Operations", player, action, payload)
end
assert(not request(user, "snapshot").ok, "private feedback cannot be read by ordinary users")
assert(not request(user, "review", { id = "pack_medieval_village", status = "adopt", comment = "x" }).ok, "review writes require admin UserId")
local filter = rt.services.TextService.FilterStringAsync
rt.services.TextService.FilterStringAsync = function()
	error("filter unavailable")
end
assert(not request(user, "submit", { kind = "bug", text = "not filtered" }).ok, "filter failure never stores original text")
rt.services.TextService.FilterStringAsync = function(service, text, ...)
	return filter(service, string.gsub(text, "unsafe", "###"), ...)
end
for _ = 1, 3 do
	assert(request(user, "submit", { kind = "bug", text = "unsafe" }).ok, "three feedback submissions can be saved")
end
local exceeded = request(user, "submit", { kind = "other", text = "fourth" })
assert(not exceeded.ok and exceeded.message == "ops.dailyLimit", "daily quota is enforced in saved data")
local snapshot = request(owner, "snapshot")
assert(snapshot.ok and not snapshot.temporary and #snapshot.feedback == 3, "admin reads persistent feedback")
assert(snapshot.feedback[1].text == "###", "only filtered text was persisted")
rt:run(86400, 86400)
assert(request(user, "submit", { kind = "other", text = "new day" }).ok, "saved quota resets on the next UTC day")
assert(not request(owner, "review", { id = "unknown", status = "adopt", comment = "" }).ok, "only registered candidates can be reviewed")
assert(request(owner, "review", { id = "pack_medieval_village", status = "adopt", comment = "unsafe" }).ok, "admin review is saved")
local reviews = request(owner, "reviews")
assert(
	reviews.reviews.pack_medieval_village.status == "adopt" and reviews.reviews.pack_medieval_village.comment == "###",
	"review decision and filtered comment survive reload"
)
local original = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function()
	error("storage unavailable")
end
assert(not request(owner, "review", { id = "style_2", status = "reject", comment = "" }).ok, "live storage errors are never acknowledged as saved")
rt.services.DataStoreService.GetDataStore = original
assert(request(owner, "reviews").reviews.style_2 == nil, "failed save leaves prior decisions intact")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS operations: filtering, saved daily quota, admin-only review/inbox, provenance IDs and storage failure")
