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
assert(not request(user, "submit", { kind = "inquiry", text = "unsafe" }).ok, "the inquiry category was removed (8.6, 11/8)")
for _, kind in { "bug", "other", "request" } do
	assert(request(user, "submit", { kind = kind, text = "unsafe" }).ok, "feedback kinds share the saved daily quota")
end
local exceeded = request(user, "submit", { kind = "other", text = "fourth" })
assert(not exceeded.ok and exceeded.message == "ops.dailyLimit", "daily quota is enforced in saved data")
local snapshot = request(owner, "snapshot")
assert(snapshot.ok and not snapshot.temporary and #snapshot.feedback == 3, "admin reads persistent feedback")
assert(snapshot.feedback[1].text == "###", "only filtered text was persisted")
for _, id in { 3844597244, 3898935579 } do
	local admin = rt:addPlayer("AdditionalAdmin", function(p)
		p.UserId = id
	end)
	assert(request(admin, "snapshot").ok, "all three configured administrators can read the inbox")
end
rt:run(86400, 86400)
assert(request(user, "submit", { kind = "other", text = "new day" }).ok, "saved quota resets on the next UTC day")
-- 8.6（11/8）：意見は消さずに残し、受信箱は7日ずつ過去へ制限なくさかのぼれる
rt:run(20 * 86400, 86400)
local function texts(offset)
	local got = request(owner, "snapshot", offset)
	assert(got.ok and got.days == 7 and got.offset == offset, "snapshot window " .. tostring(offset))
	local found = {}
	for _, row in got.feedback do
		found[row.text] = (found[row.text] or 0) + 1
	end
	return found, got
end
local recent = texts(0)
assert(recent["new day"] == nil and recent["###"] == nil, "the newest week does not include 20-day-old feedback")
local twoWeeks, window = texts(14)
assert(twoWeeks["new day"] == 1 and twoWeeks["###"] == nil, "14-20 days ago contains the second-day message")
assert(type(window.from) == "string" and type(window.to) == "string" and window.from < window.to, "window reports its UTC dates")
local threeWeeks = texts(21)
assert(threeWeeks["###"] == 3 and threeWeeks["new day"] == nil, "older feedback is still stored and readable")
-- 11/8：エージェントは、保存されているすべての日の意見を一度に読める
local all = request(owner, "snapshot", "all")
assert(all.ok and all.all and all.days == 2 and #all.feedback == 4, "all stored days are read at once")
assert(all.feedback[1].text == "new day", "newest first")
assert(not request(user, "snapshot", "all").ok, "ordinary users cannot read all feedback")
local before = #rt.prints
local store = rt.requireInstance(common.OperationsStore)
assert(store.printAll() == 4, "console export returns the message count")
local printed = table.concat(rt.prints, "\n", before + 1)
assert(
	printed:find("[GCW_FEEDBACK] 4件", 1, true) and select(2, printed:gsub("UserId " .. user.UserId, "")) == 4,
	"console export prints one line per message"
)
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
