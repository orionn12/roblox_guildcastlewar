-- データ消去（設計書 7・#97：Roblox の Right to Erasure の依頼に応じる運営用コマンド /erase UserId confirm）
--  ・confirm がないと消さない。運営でない人には何もしない
--  ・その人の保存データを消し、ギルドの記録（メンバー・申請）からも名前を消す。サーバーにいる人は先に退出させる
--  ・最後の1人だったギルドは解散する
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "lobby-erase" })
rt:mountProject("lobby.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local Config = rt.requireInstance(shared:FindFirstChild("Config"))
Config.AdminUserIds = { 9999 }
rt:runServerScript("Lobby")
rt:run(1)
local a, b, c = rt:addPlayer("A"), rt:addPlayer("B"), rt:addPlayer("C")
rt:run(2)
local function req(p, action, payload)
	rt:run(2.1)
	return rt:invokeServer("LobbyRequest", p, action, payload) or { ok = false }
end
for _, p in { a, b, c } do
	assert(req(p, "chooseStarter", "warrior").ok, "職業を選ぶ")
end
assert(req(a, "createGuild", { name = "消去検証団", color = 3 }).ok, "ギルドを作る")
local gid = req(a, "getState").profile.guildId
assert(req(b, "joinGuild", gid).ok, "B が申請")
assert(req(a, "decideRequest", { userId = b.UserId, accept = true, guildId = gid }).ok, "B を承認")
assert(req(c, "joinGuild", gid).ok, "C が申請（承認待ち）")
rt:run(70) -- 自動保存を待つ

local admin = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Lobby"):FindFirstChild("AdminCommands"))
local GuildStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("GuildStore"))
local function stored(userId)
	return (rt.stores.data["PlayerData_v1"] or {})["u_" .. userId]
end
assert(stored(b.UserId) ~= nil, "B のデータが保存されている")

-- 運営でない人・confirm なしは何もしない
rt:spawn(admin.erase, a.UserId, `{b.UserId} confirm`)
rt:spawn(admin.erase, 9999, tostring(b.UserId))
rt:run(3)
assert(stored(b.UserId) ~= nil, "運営でない人・confirm なしでは消さない")

-- B を消す（サーバーにいるので先に退出させる）
rt:spawn(admin.erase, 9999, `{b.UserId} confirm`)
rt:run(15)
assert(stored(b.UserId) == nil, "B の保存データが消える")
local g = GuildStore.get(gid, true)
assert(g and g.members[tostring(b.UserId)] == nil, "ギルドのメンバーから B の名前が消える")
assert(g.memberCount == 1, `メンバー数が減る（{g and g.memberCount}）`)

-- C（申請中）を消す：申請の記録からも消える
rt:spawn(admin.erase, 9999, `{c.UserId} confirm`)
rt:run(15)
g = GuildStore.get(gid, true)
assert(g and (g.pending == nil or g.pending[tostring(c.UserId)] == nil), "申請の記録から C の名前が消える")

-- A（最後の1人・マスター）を消す：ギルドは解散する
rt:spawn(admin.erase, 9999, `{a.UserId} confirm`)
rt:run(15)
assert(stored(a.UserId) == nil, "A の保存データが消える")
g = GuildStore.get(gid, true)
assert(g == nil or g.dissolved == true, "最後の1人だったギルドは解散する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ データ消去（/erase）のテスト OK")
