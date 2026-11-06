--!strict
-- 11/6 ユーザー決定：テストC（3人目の実アカウント）は使わない。#363 の「3アカウント」の実機テストのうち、
-- 3人目が要る部分（権限のない人ができないこと・役職ごとの違い）を、サーバーの本物の処理に3人の模擬プレイヤーを通して確かめる。
-- A＝マスター、B＝メンバー→サブマスター、C＝3人目（部外者→申請者→メンバー→追放）。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local a, b, c = rt:addPlayer("MasterA"), rt:addPlayer("MemberB"), rt:addPlayer("ThirdC")
rt:run(1)
local function req(player, action, payload)
	rt:run(2.1) -- 連打制限の間隔をあける
	local result = rt:invokeServer("LobbyRequest", player, action, payload)
	assert(result, action .. " returned nothing")
	return result
end
local function ok(player, action, payload, message)
	local r = req(player, action, payload)
	assert(r.ok, message .. "（" .. action .. "）")
	return r
end
local function refused(player, action, payload, message)
	local r = req(player, action, payload)
	assert(not r.ok, message .. "（" .. action .. " が通ってしまった）")
	-- 連打制限・通信失敗で断られたのでは、権限の確認にならない
	local key = r.message and r.message.key
	assert(key ~= "common.tooFast" and key ~= "common.network" and key ~= "common.failed", message .. "：理由が権限でない " .. tostring(key))
	return r
end
for _, p in { a, b, c } do
	ok(p, "chooseStarter", "warrior", "職業を選ぶ")
end
local guilds = rt.requireInstance(rt.game.ServerScriptService.Common.GuildStore)

-- ① ギルドを作る・設定する。部外者とメンバーは設定を変えられない
ok(a, "createGuild", { name = "Three Accounts", color = 3 }, "Aがギルドを作る")
local gid = req(a, "getState").profile.guildId
assert(type(gid) == "string" and gid ~= "", "Aの所属がギルドになる")
ok(a, "setGuildNotice", { guildId = gid, text = "A notice" }, "マスターはお知らせを書ける")
refused(c, "setGuildNotice", { guildId = gid, text = "forged" }, "部外者Cはお知らせを書けない")
refused(c, "setGuildMark", { guildId = gid, symbol = 2, bg = 1, color = 1 }, "部外者Cはマークを変えられない")

-- ③ 加入：申請・拒否・承認。権限のない人は決められない
ok(b, "joinGuild", { code = gid, message = "B wants in" }, "Bが申請する")
ok(a, "decideRequest", { guildId = gid, userId = b.UserId, accept = true }, "Aが承認する")
assert(req(b, "getState").profile.guildId == gid, "Bがメンバーになる")
ok(c, "joinGuild", { code = gid, message = "C wants in" }, "Cが申請する")
refused(b, "decideRequest", { guildId = gid, userId = c.UserId, accept = true }, "権限のないメンバーBは承認できない")
refused(c, "decideRequest", { guildId = gid, userId = c.UserId, accept = true }, "申請者Cは自分を承認できない")
ok(a, "decideRequest", { guildId = gid, userId = c.UserId, accept = false }, "Aが拒否する")
assert(req(c, "getState").profile.guildId ~= gid, "拒否されたCはメンバーにならない")
refused(c, "postGuildDiscussion", { guildId = gid, text = "outsider" }, "部外者Cは掲示板に書けない")

-- ② サブマスター：任命・できること・できないこと・解任
refused(b, "manageMember", { guildId = gid, action = "sub", userId = b.UserId }, "メンバーBは自分をサブマスターにできない")
ok(a, "manageMember", { guildId = gid, action = "sub", userId = b.UserId }, "AがBをサブマスターにする")
assert(guilds.role(guilds.get(gid), b.UserId) == "sub", "Bの役職がサブマスター")
ok(c, "joinGuild", { code = gid, message = "C again" }, "Cがもう一度申請する")
ok(b, "decideRequest", { guildId = gid, userId = c.UserId, accept = true }, "サブマスターBは承認できる")
assert(req(c, "getState").profile.guildId == gid, "Cがメンバーになる")
ok(b, "setGuildNotice", { guildId = gid, text = "B notice" }, "サブマスターBはお知らせを書ける")
refused(c, "setGuildNotice", { guildId = gid, text = "forged" }, "メンバーCはお知らせを書けない")
refused(b, "manageMember", { guildId = gid, action = "kick", userId = a.UserId }, "サブマスターBはマスターを追放できない")
refused(b, "manageMember", { guildId = gid, action = "transfer", userId = b.UserId }, "サブマスターBはマスターを譲り受けられない")
refused(b, "manageMember", { guildId = gid, action = "sub", userId = c.UserId }, "サブマスターBは任命できない")
refused(c, "manageMember", { guildId = gid, action = "kick", userId = b.UserId }, "メンバーCはサブマスターを追放できない")

-- ⑤ 掲示板：メンバーが書き、ほかのメンバーに見える
ok(c, "postGuildDiscussion", { guildId = gid, text = "Hello from C" }, "メンバーCが掲示板に書く")
local seen = req(b, "getState").profile.guild.discussion
assert(seen and #seen >= 1 and seen[#seen].userId == c.UserId, "Cの書き込みがBに見える")

-- 追放：サブマスターはメンバーを追放でき、追放された人は書けない
ok(b, "manageMember", { guildId = gid, action = "kick", userId = c.UserId }, "サブマスターBはメンバーCを追放できる")
assert(req(c, "getState").profile.guildId ~= gid, "追放されたCはメンバーでない")
refused(c, "postGuildDiscussion", { guildId = gid, text = "after kick" }, "追放されたCは掲示板に書けない")

-- ④ 脱退：役職ごと
ok(a, "manageMember", { guildId = gid, action = "unsub", userId = b.UserId }, "AがBのサブマスターを外す")
ok(c, "joinGuild", { code = gid, message = "C third time" }, "Cがまた申請する")
ok(a, "decideRequest", { guildId = gid, userId = c.UserId, accept = true }, "Aが承認する")
refused(a, "leaveGuild", { guildId = gid }, "ほかに役職者がいないマスターは抜けられない")
ok(c, "leaveGuild", { guildId = gid }, "メンバーCは抜けられる")
ok(a, "manageMember", { guildId = gid, action = "sub", userId = b.UserId }, "AがBをサブマスターに戻す")
ok(a, "leaveGuild", { guildId = gid }, "後継のいるマスターAは抜けられる")
assert(guilds.get(gid).ownerId == b.UserId, "サブマスターBがマスターを継ぐ")
refused(b, "leaveGuild", { guildId = gid }, "最後の1人のマスターは抜けずに解散する")
ok(b, "dissolveGuild", { guildId = gid }, "最後のマスターBは解散できる")

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(
	"PASS 3人（マスター・サブマスター・3人目）でギルドの作成・加入の承認と拒否・役職の権限・掲示板・追放・役職ごとの脱退"
)
