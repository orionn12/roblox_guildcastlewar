-- 同盟（設計書 4.7・#92）：依頼 → 承認で同盟、最大3ギルド、役職者だけ、抜ける・解消する、解散したギルドは同盟から外れる
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
-- Studio の戦場プレビュー（部屋を開くとすぐ戦場へ移る）は、このテストでは使わない
rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config")).Lobby.StudioBattlePreview = false
rt:runServerScript("Lobby")
rt:run(1)
local a, b, c, d, e = rt:addPlayer("A"), rt:addPlayer("B"), rt:addPlayer("C"), rt:addPlayer("D"), rt:addPlayer("E")
rt:run(2)
local function req(p, action, payload)
	rt:run(2.1) -- DataStore を使う操作の回数制限（2秒に1回）に合わせる
	return rt:invokeServer("LobbyRequest", p, action, payload) or { ok = false }
end
local function keyOf(r)
	local m = r and r.message
	return if type(m) == "table" then m.key else m
end
local function guildOf(p)
	return req(p, "getState").profile.guild
end
for i, p in { a, b, c, d, e } do
	assert(req(p, "chooseStarter", "warrior").ok, "starter " .. i)
end
local codes = {}
for i, p in { a, b, c, d } do
	assert(req(p, "createGuild", { name = "同盟検証" .. i, color = i }).ok, "guild " .. i)
	codes[i] = guildOf(p).id
end
-- E は A のギルドのメンバー（役職なし）
assert(req(e, "joinGuild", codes[1]).ok, "E applies to A")
assert(req(a, "decideRequest", { userId = e.UserId, accept = true, guildId = codes[1] }).ok, "A approves E")
assert(keyOf(req(e, "allianceInvite", { guildId = codes[1], target = codes[2] })) == "guild.noPermission", "a member cannot send alliance requests")

-- A → B：依頼 → B が承認
assert(req(a, "allianceInvite", { guildId = codes[1], target = codes[2] }).ok, "A invites B")
local gb = guildOf(b)
assert(#gb.allianceInvites == 1 and gb.allianceInvites[1].id == codes[1], "B sees the request from A")
assert(req(b, "allianceAccept", { guildId = codes[2], from = codes[1] }).ok, "B accepts")
local ga = guildOf(a)
assert(ga.allianceId ~= nil and #ga.allies == 1 and ga.allies[1].id == codes[2], "A is allied with B")
gb = guildOf(b)
assert(gb.allianceId == ga.allianceId and #gb.allianceInvites == 0, "B is in the same alliance and the request is consumed")

-- 同盟は1つのチーム：A と B が出撃すると、同盟の部屋（チームID は同盟のID）にそろう
assert(req(a, "sortie").ok, "A sorties")
assert(req(b, "sortie").ok, "B sorties")
assert(req(e, "sortie").ok, "E joins the allied guild flag")
local boardA, boardB, boardE = req(a, "getState").board, req(b, "getState").board, req(e, "getState").board
assert(
	boardA.myFlag == ga.allianceId and boardB.myFlag == ga.allianceId and boardE.myFlag == ga.allianceId,
	`allied guilds share one room ({boardA.myFlag}, {boardB.myFlag})`
)
-- 同盟の部屋（al_*）に入っているメンバーEがギルドを脱退すると、同盟の部屋からも自動で外れる
assert(req(e, "leaveGuild", codes[1]).ok, "E leaves guild A while in alliance flag")
assert(req(e, "getState").board.myFlag == nil, "leaving an allied guild also removes the player from the alliance flag")
assert(req(e, "joinGuild", codes[1]).ok, "E re-applies to A")
assert(req(a, "decideRequest", { userId = e.UserId, accept = true, guildId = codes[1] }).ok, "A re-approves E")
req(a, "leaveFlag")
req(b, "leaveFlag")

-- 創設側以外の B → C：3つ目。D の誘いも上限に達する前に送る。
assert(req(b, "allianceInvite", { guildId = codes[2], target = codes[4] }).ok, "B invites D before capacity")
assert(req(b, "allianceInvite", { guildId = codes[2], target = codes[3] }).ok, "B invites C")
assert(req(c, "allianceAccept", { guildId = codes[3], from = codes[2] }).ok, "C accepts B")
assert(keyOf(req(d, "allianceAccept", { guildId = codes[4], from = codes[2] })) == "alliance.full", "capacity is checked at acceptance")
for i, p in { a, b, c } do
	local g = guildOf(p)
	assert(g.allianceId == ga.allianceId and #g.allies == 2, `guild {i} has two allies ({#g.allies})`)
end
-- 4つ目は断られる
assert(keyOf(req(a, "allianceInvite", { guildId = codes[1], target = codes[4] })) == "alliance.full", "an alliance holds at most three guilds")
-- 同盟に入っているギルドへの依頼も断られる
assert(
	keyOf(req(d, "allianceInvite", { guildId = codes[4], target = codes[2] })) == "alliance.targetHasAlliance",
	"cannot invite a guild that already has an alliance"
)

-- 権限なし・無関係な相手は追放できない。B が C を追放：A・B は残る。
assert(keyOf(req(e, "allianceKick", { guildId = codes[1], target = codes[3] })) == "guild.noPermission", "member cannot kick")
assert(not req(b, "allianceKick", { guildId = codes[2], target = codes[4] }).ok, "cannot kick unrelated guild")
assert(req(b, "allianceKick", { guildId = codes[2], target = codes[3] }).ok, "B kicks C")
assert(guildOf(c).allianceId == nil, "C has no alliance")
ga = guildOf(a)
assert(#ga.allies == 1 and ga.allies[1].id == codes[2], "A and B stay allied")

-- B が脱退する：1ギルドだけになった同盟はなくなる
assert(req(b, "allianceLeave", { guildId = codes[2] }).ok, "B leaves")
assert(guildOf(a).allianceId == nil and guildOf(b).allianceId == nil, "everyone leaves when the alliance is dissolved")

-- 解散したギルドは同盟から外れる：A と D が組み、D（1人）がギルドを解散する
assert(req(a, "allianceInvite", { guildId = codes[1], target = codes[4] }).ok, "A invites D")
assert(req(d, "allianceAccept", { guildId = codes[4], from = codes[1] }).ok, "D accepts")
assert(#guildOf(a).allies == 1, "A is allied with D")
assert(req(d, "dissolveGuild", codes[4]).ok, "D disbands its guild")
local after = guildOf(a)
assert(after.allianceId == nil and #after.allies == 0, "a disbanded guild leaves the alliance (A is alone again)")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 同盟のテスト OK")
