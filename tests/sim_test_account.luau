--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "owner-account-tools" })
rt:mountProject("lobby.project.json")
local owner = rt:addPlayer("Owner", function(p)
	p.UserId = 9704392268
end)
local other = rt:addPlayer("Other")
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
local data = assert(store.load(owner))
assert(store.load(other))
data.gold = { free = 800, paid = 20 }
data.points = 123
data.receipts = { "paid-once" }
data.guildId, data.guildIds = "guild-safe", { "guild-safe" }
data.stats.wins = 12
assert(not store.testAccount(other, "grant"), "Other accounts cannot grant themselves items")
-- 12/4ユーザー：管理者3名はすべての管理者機能を共有する（テストB・Cの管理者も自分のデータに使える）
for _, adminId in { 3898935579, 3844597244 } do
	local admin = rt:addPlayer("Admin" .. adminId, function(p)
		p.UserId = adminId
	end)
	assert(store.load(admin) and store.testAccount(admin, "grant"), "every administrator can use test-account tools on their own data")
end
assert(not store.testAccount(owner, "erase"), "Unknown actions are rejected")
assert(store.testAccount(owner, "grant"))
local granted = assert(store.get(owner))
local catalog = rt.requireInstance(rt.game.ReplicatedStorage.Shared.SystemCatalog)
local count = 0
for id in catalog do
	assert(granted.items[id], id)
	count += 1
end
assert(count == 91 and granted.starterChosen, "All current skills and passives are usable")
assert(granted.gold.free == 800 and granted.gold.paid == 20 and granted.points == 123, "Grant retains currency")
assert(rt.stores.data.PlayerData_v1.u_9704392268.items.sword_flash, "Grant is persisted before success")
local ds = rt.stores.data.PlayerData_v1
ds.u_9704392268.lock.jobId = "other-server"
assert(not store.testAccount(owner, "reset"), "Lost session lock refuses reset")
assert(store.get(owner) == granted and granted.items.sword_flash and granted.stats.wins == 12, "Failed save retains live profile")
ds.u_9704392268.lock.jobId = "owner-account-tools"
assert(store.testAccount(owner, "reset"))
local reset = assert(store.get(owner))
assert(not reset.starterChosen and next(reset.items) == nil and next(reset.specialJobs) == nil, "Reset clears all equipment ownership")
assert(reset.points == 0 and reset.stats.wins == 0 and reset.gold.paid == 0 and not reset.tutorialDone, "Reset restores initial progression")
assert(reset.receipts[1] == "paid-once" and reset.guildId == "guild-safe" and reset.guildIds[1] == "guild-safe", "Reset preserves shared and financial records")
assert(not store.chooseStarter(reset, "healer"), "Reset does not bypass special-class unlocking")
assert(store.chooseStarter(reset, "archer"), "Reset permits basic first job choice again")
local net = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net)
net.setup()
rt.requireInstance(rt.game.ServerScriptService.Lobby.PrivateDebug).start()
assert(not rt:invokeServer("TestAccount", other, "grant", "grant:self"), "Remote refuses another account")
assert(not rt:invokeServer("TestAccount", owner, "grant", "grant:self"), "Missing/far character is rejected")
rt:run(11)
owner:LoadCharacterAsync()
local character = owner.Character
character.HumanoidRootPart.CFrame =
	require("@lune/roblox").CFrame.new(rt.requireInstance(rt.game.ReplicatedStorage.Shared.AdminLayout).Account + require("@lune/roblox").Vector3.new(0, 2, 0))
assert(not rt:invokeServer("TestAccount", owner, "reset", "wrong"), "Explicit action confirmation required")
rt:run(11)
assert(rt:invokeServer("TestAccount", owner, "grant", "grant:self"))
assert(not rt:invokeServer("TestAccount", owner, "reset", "reset:self"), "Repeated actions rate limited")
rt:run(2)
assert(owner.Parent ~= nil, "保存後もその場で継続できる")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS owner test account: 91 items, reset, receipts/guild preservation, persistence failure, authority, proximity, confirmation, rate limit")
