--!strict
-- 11/6 ユーザー決定：テストC（3人目の実アカウント）は使わない。#363 の「3アカウント」の実機テストのうち、
-- 3人目が要る部分（権限のない人ができないこと・役職ごとの違い）を、サーバーの本物の処理に3人の模擬プレイヤーを通して確かめる。
-- A＝マスター、B＝メンバー→サブマスター、C＝3人目（部外者→申請者→メンバー→追放）。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local a, b, c = rt:addPlayer("MasterA"), rt:addPlayer("MemberB"), rt:addPlayer("ThirdC")
rt:run(1)
for _, p in { a, b, c } do
	p:LoadCharacterAsync()
	p.Character.HumanoidRootPart.CFrame = roblox.CFrame.new(0, 3, 0)
end
local function req(player, action, payload)
	rt:run(2.1) -- 連打制限の間隔をあける
	-- #370: explicit queue membership below is a server fixture, not a public selector.
	if action == "joinFlag" then
		local maker = rt.requireInstance(rt.game.ServerScriptService.Lobby.Matchmaker)
		local gid = if type(payload) == "table" then payload.guildId else payload
		local allowed, reason = maker.joinFlag(player, gid)
		return { ok = allowed, message = if reason then { key = reason } else nil }
	end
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
-- マスターAによるギルドマーク（デカール画像つき）変更と、運営用の画像リセット（/resetmark 相当）
ok(a, "setGuildMark", { guildId = gid, symbol = 1, bg = 2, color = 2, image = 123456 }, "マスターAはデカール画像つきマークを設定できる")
assert(guilds.get(gid).mark.image == 123456, "マークに画像IDが保存される")
local clearedOk = guilds.clearMarkImage(gid)
assert(
	clearedOk and guilds.get(gid).mark.image == nil and guilds.get(gid).mark.bg == 2,
	"不適切画像リセットで図柄・背景・枠色は残し画像だけ消える"
)
-- マスターAによる改名・同名拒否・7日クールダウン
local dupe = refused(c, "createGuild", { name = "Three Accounts", color = 1 }, "既に使われているギルド名は別人が作れない")
assert(dupe.message.key == "guild.nameTaken", "同名ギルド作成は guild.nameTaken")
ok(a, "renameGuild", { guildId = gid, name = "Three Renamed" }, "マスターAは改名できる")
assert(guilds.get(gid).name == "Three Renamed", "ギルド名が更新される")
local cd = refused(a, "renameGuild", { guildId = gid, name = "Three Again" }, "改名直後の再改名はクールダウンで断られる")
assert(cd.message.key == "guild.renameCooldown", "7日以内の再改名は guild.renameCooldown")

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
ok(b, "setGuildRecruitment", { guildId = gid, text = "Sub recruitment", published = true }, "サブマスターBは募集要項を公開できる")
ok(b, "setGuildScope", { guildId = gid, scope = "members" }, "サブマスターBは部屋の参加範囲を変えられる")
ok(b, "setGuildColor", { guildId = gid, color = 4 }, "サブマスターBはギルドの色を変えられる")
refused(
	b,
	"setGuildMark",
	{ guildId = gid, symbol = 3, bg = 1, color = 1 },
	"サブマスターBはギルドマークを変えられない（マスター専用）"
)
refused(b, "renameGuild", { guildId = gid, name = "Sub Renamed" }, "サブマスターBは改名できない（マスター専用）")
refused(b, "dissolveGuild", gid, "サブマスターBは解散できない（マスター専用）")
refused(c, "setGuildNotice", { guildId = gid, text = "forged" }, "メンバーCはお知らせを書けない")
refused(c, "setGuildRecruitment", { guildId = gid, text = "forged", published = false }, "メンバーCは募集要項を変えられない")
refused(c, "setGuildScope", { guildId = gid, scope = "open" }, "メンバーCは部屋の参加範囲を変えられない")
refused(c, "setGuildColor", { guildId = gid, color = 2 }, "メンバーCはギルドの色を変えられない")
refused(b, "manageMember", { guildId = gid, action = "kick", userId = a.UserId }, "サブマスターBはマスターを追放できない")
refused(b, "manageMember", { guildId = gid, action = "transfer", userId = b.UserId }, "サブマスターBはマスターを譲り受けられない")
refused(b, "manageMember", { guildId = gid, action = "sub", userId = c.UserId }, "サブマスターBは任命できない")
refused(c, "manageMember", { guildId = gid, action = "kick", userId = b.UserId }, "メンバーCはサブマスターを追放できない")
refused(
	b,
	"manageMember",
	{ guildId = gid, action = "promote", userId = a.UserId },
	"マスターが活動中の間はサブマスターBは昇格できない"
)

-- サブマスターどうしは互いに追放できない（マスターだけがサブマスターを追放・解任できる）
ok(a, "manageMember", { guildId = gid, action = "sub", userId = c.UserId }, "AがCもサブマスターにする")
refused(b, "manageMember", { guildId = gid, action = "kick", userId = c.UserId }, "サブマスターBは別のサブマスターCを追放できない")
refused(b, "manageMember", { guildId = gid, action = "unsub", userId = c.UserId }, "サブマスターBは別のサブマスターCを解任できない")
ok(a, "manageMember", { guildId = gid, action = "unsub", userId = c.UserId }, "マスターAはCのサブマスターを外せる")

-- マスターの譲渡と、マスター長期不在（30日）時のサブマスター昇格
ok(a, "manageMember", { guildId = gid, action = "transfer", userId = b.UserId }, "マスターAがBにマスターを譲る")
assert(guilds.get(gid).ownerId == b.UserId and guilds.role(guilds.get(gid), a.UserId) == "sub", "Bがマスター、Aがサブマスターになる")
assert(guilds.setOwnerActiveAtForTest(gid, rt.baseTime - 31 * 86400), "マスターBが31日間不在になった状態にする")
refused(c, "manageMember", { guildId = gid, action = "promote", userId = b.UserId }, "メンバーCは不在のマスターに代わって昇格できない")
ok(
	a,
	"manageMember",
	{ guildId = gid, action = "promote", userId = b.UserId },
	"サブマスターAは30日以上不在のマスターBに代わって昇格できる"
)
assert(guilds.get(gid).ownerId == a.UserId and guilds.role(guilds.get(gid), b.UserId) == "sub", "Aがマスターに戻り、Bがサブマスターになる")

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
refused(a, "dissolveGuild", gid, "ほかにメンバーがいる間はマスターでも解散できない")
refused(a, "leaveGuild", { guildId = gid }, "ほかに役職者がいないマスターは抜けられない")
ok(c, "leaveGuild", { guildId = gid }, "メンバーCは抜けられる")
ok(a, "manageMember", { guildId = gid, action = "sub", userId = b.UserId }, "AがBをサブマスターに戻す")
ok(b, "leaveGuild", { guildId = gid }, "ほかにマスターAがいるサブマスターBは抜けられる")
ok(b, "joinGuild", { code = gid, message = "B rejoins" }, "抜けたBが再申請する")
ok(a, "decideRequest", { guildId = gid, userId = b.UserId, accept = true }, "AがBを再承認する")
ok(a, "manageMember", { guildId = gid, action = "sub", userId = b.UserId }, "AがBをサブマスターに戻す")
ok(a, "leaveGuild", { guildId = gid }, "後継のいるマスターAは抜けられる")
assert(guilds.get(gid).ownerId == b.UserId and guilds.role(guilds.get(gid), b.UserId) == "master", "サブマスターBがマスターを継ぐ")
-- 元マスターAが再加入→一般メンバーとして加入→BからAへマスター譲渡→サブマスターB脱退（#363④）
ok(a, "joinGuild", { code = gid, message = "A rejoins" }, "抜けた元マスターAが再申請する")
ok(b, "decideRequest", { guildId = gid, userId = a.UserId, accept = true }, "新マスターBがAの再加入を承認する")
assert(guilds.role(guilds.get(gid), a.UserId) == "member", "再加入した元マスターAは一般メンバーになる")
refused(b, "leaveGuild", { guildId = gid }, "一般メンバーAがいる間は最後の役職者であるマスターBは抜けられない")
ok(b, "manageMember", { guildId = gid, action = "transfer", userId = a.UserId }, "マスターBがAへマスターを譲渡する")
assert(guilds.get(gid).ownerId == a.UserId and guilds.role(guilds.get(gid), b.UserId) == "sub", "Aがマスターに戻りBがサブマスターになる")
ok(b, "leaveGuild", { guildId = gid }, "サブマスターBが脱退する")
refused(a, "leaveGuild", { guildId = gid }, "最後の1人のマスターAは抜けずに解散する")
ok(a, "dissolveGuild", { guildId = gid }, "最後のマスターAは解散できる")

-- ③(続き) 勧誘（GuildInvite）：役職者による勧誘＝即時加入、一般メンバーによる勧誘＝申請（承認待ち）＋マスターへ即時通知
local function inviteReq(player, action, payload)
	rt:run(2.1)
	local result = rt:invokeServer("GuildInvite", player, action, payload)
	assert(result, "GuildInvite " .. action .. " returned nothing")
	return result
end
local function latestOfferToken()
	local list = rt.remotes.GuildInviteOffer.fired
	return list[#list].args[1].token
end
ok(a, "createGuild", { name = "Three Outing", color = 2 }, "Aが新しいギルドを作る")
local gid2 = req(a, "getState").profile.guildId
assert(inviteReq(a, "send", b.UserId).ok, "マスターAが近くのBを勧誘する")
local tokenB = latestOfferToken()
assert(inviteReq(b, "answer", { token = tokenB, accept = true }).ok, "BがマスターAの勧誘に同意して即時加入する")
assert(req(b, "getState").profile.guildId == gid2, "マスター勧誘でBが即座にメンバーになる")
-- 一般メンバーBがCを勧誘すると、即時加入ではなく申請（承認待ち）になり、マスターAへもLobbyStateが即時配信される
local stateBeforeC = #rt.remotes.LobbyState.fired
assert(inviteReq(b, "send", c.UserId).ok, "一般メンバーBが近くのCを勧誘する")
local tokenC = latestOfferToken()
local ansC = inviteReq(c, "answer", { token = tokenC, accept = true })
assert(ansC.ok and ansC.message.key == "invite.requested", "一般メンバーBの勧誘にCが同意すると承認待ちになる")
assert(req(c, "getState").profile.guildId == "" and req(c, "getState").profile.pendingGuild == gid2, "Cはまだ未所属で承認待ち")
local pushedToA = false
for i = stateBeforeC + 1, #rt.remotes.LobbyState.fired do
	local ev = rt.remotes.LobbyState.fired[i]
	if ev.to == a and ev.args[1].profile and ev.args[1].profile.guild and #ev.args[1].profile.guild.pending == 1 then
		pushedToA = true
	end
end
assert(pushedToA, "Cの勧誘同意による申請がマスターAの画面へ即時配信される")
-- サブマスターに任命されたBが別ルートで承認できることを確認し、その後Cは抜けて傭兵・臨時ギルドの検査へ進む
ok(a, "manageMember", { guildId = gid2, action = "sub", userId = b.UserId }, "AがBをサブマスターにする")
ok(b, "decideRequest", { guildId = gid2, userId = c.UserId, accept = true }, "サブマスターBがCの勧誘申請を承認する")
assert(req(c, "getState").profile.guildId == gid2, "Cが承認されてメンバーになる")
ok(c, "leaveGuild", { guildId = gid2 }, "Cがいったん脱退して無所属になる")

-- ⑦ 出陣のギルドへの参加・合流・臨時ギルドとの違い（3人：ギルドのA・Bと無所属のC）
ok(a, "setGuildScope", { guildId = gid2, scope = "members" }, "まず参加範囲をメンバー限定にする")
ok(a, "joinFlag", gid2, "マスターAがギルドの旗を立てる")
ok(b, "joinFlag", gid2, "サブマスターBも同じギルドの旗に合流する")
refused(c, "joinFlag", gid2, "参加範囲がmembersの間は無所属Cは傭兵として入れない")
ok(b, "setGuildScope", { guildId = gid2, scope = "open" }, "サブマスターBが参加範囲をopen（傭兵可）に切り替える")
ok(c, "joinFlag", gid2, "参加範囲がopenになると無所属Cも傭兵としてその旗に合流できる")
local boardC = req(c, "getState").board
assert(boardC.myFlag == gid2, "無所属CがA・Bのギルド旗に傭兵として参加中")
local flagEntry = nil
for _, f in boardC.flags do
	if f.guildId == gid2 then
		flagEntry = f
	end
end
assert(flagEntry and flagEntry.players == 3 and not flagEntry.temporary, "正規ギルド旗にA・B・傭兵Cの3人がそろう")
ok(c, "leaveFlag", nil, "Cがギルド旗から抜ける")
ok(c, "raiseFlag", nil, "無所属Cが自分の旗を立てると臨時ギルドになる")
local tempBoard = req(c, "getState").board
assert(tempBoard.myFlag == "tmp_" .. c.UserId, "無所属Cの旗は臨時ギルドID（tmp_UserId）になる")
refused(a, "joinFlag", tempBoard.myFlag, "ギルド選択中のAは無所属Cの臨時ギルド旗には入れない（自ギルドのみ）")

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(
	"PASS 3人（マスター・サブマスター・3人目）でギルドの作成・加入/勧誘・役職の権限・掲示板・追放・脱退・出陣旗/傭兵/臨時ギルド"
)
