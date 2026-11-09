--!strict
-- 加入担当は加入だけを管理し、既存保存形式と最後の役職者の保護を維持する。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local a, b, c, d = rt:addPlayer("Master"), rt:addPlayer("Recruiter"), rt:addPlayer("Applicant"), rt:addPlayer("Sub")
rt:run(1)
for _, player in { a, b, c, d } do
	player:LoadCharacterAsync()
end
local guilds = rt.requireInstance(rt.game.ServerScriptService.Common.GuildStore)
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
local function req(player, action, payload)
	rt:run(2.1)
	return rt:invokeServer("LobbyRequest", player, action, payload)
end
local function allow(player, action, payload)
	local r = req(player, action, payload)
	assert(r.ok, action .. ": " .. tostring(r.message and r.message.key))
end
local function deny(player, action, payload)
	local r = req(player, action, payload)
	assert(not r.ok and r.message.key == "guild.noPermission", action .. " must reject by permission")
end
for _, player in { a, b, c, d } do
	allow(player, "chooseStarter", "warrior")
end
allow(a, "createGuild", { name = "Recruiter Guild" })
local gid = req(a, "getState").profile.guildId
for _, player in { b, d } do
	allow(player, "joinGuild", { code = gid })
	allow(a, "decideRequest", { guildId = gid, userId = player.UserId, accept = true })
end
allow(a, "manageMember", { guildId = gid, userId = d.UserId, action = "sub" })
allow(d, "manageMember", { guildId = gid, userId = b.UserId, action = "perm", perm = "approve", value = true })
assert(req(b, "getState").profile.guild.myRole == "recruiter", "加入担当の名前を配信")
assert(guilds.get(gid).perms[tostring(b.UserId)].approve == true, "旧版互換の保存形式")
allow(c, "joinGuild", { code = gid, message = "Please join" })
allow(b, "decideRequest", { guildId = gid, userId = c.UserId, accept = false })
allow(c, "joinGuild", { code = gid })
allow(b, "decideRequest", { guildId = gid, userId = c.UserId, accept = true })
deny(b, "setGuildNotice", { guildId = gid, text = "forbidden" })
deny(b, "setGuildScope", { guildId = gid, scope = "members" })
deny(b, "setGuildColor", { guildId = gid, color = 2 })
deny(b, "setGuildMark", { guildId = gid, symbol = 1, bg = 1, color = 1 })
deny(b, "manageMember", { guildId = gid, userId = c.UserId, action = "kick" })
deny(b, "manageMember", { guildId = gid, userId = c.UserId, action = "sub" })
deny(b, "manageMember", { guildId = gid, userId = c.UserId, action = "transfer" })
deny(b, "manageMember", { guildId = gid, userId = c.UserId, action = "perm", perm = "approve", value = true })
allow(c, "leaveGuild", gid)
-- 頭上勧誘は本人が同意したときだけ即加入する。
local offer = rt:invokeServer("GuildInvite", b, "send", c.UserId)
assert(offer.ok, "加入担当から頭上勧誘")
local messages = rt.remotes.GuildInviteOffer.fired
local token = messages[#messages].args[1].token
rt:run(2.1)
assert(rt:invokeServer("GuildInvite", c, "answer", { token = token, accept = true }).ok, "勧誘先本人が同意")
assert(guilds.get(gid).members[tostring(c.UserId)] and table.find(store.get(c).guildIds, gid), "承認待ちでなく即加入")
allow(d, "manageMember", { guildId = gid, userId = b.UserId, action = "perm", perm = "approve", value = false })
assert(guilds.role(guilds.get(gid), b.UserId) == "member", "サブマスターが解任")
allow(a, "manageMember", { guildId = gid, userId = b.UserId, action = "perm", perm = "approve", value = true })
-- 11/10 Claude：加入担当をサブマスターにして外したら一般メンバー（加入担当へ静かに戻さない）
allow(a, "manageMember", { guildId = gid, userId = b.UserId, action = "sub" })
assert(guilds.role(guilds.get(gid), b.UserId) == "sub", "加入担当をサブマスターに任命")
allow(a, "manageMember", { guildId = gid, userId = b.UserId, action = "unsub" })
assert(guilds.role(guilds.get(gid), b.UserId) == "member", "サブマスターを外したら一般メンバー")
assert(not guilds.can(guilds.get(gid), b.UserId, "approve"), "外したあとは加入の承認もできない")
allow(a, "manageMember", { guildId = gid, userId = b.UserId, action = "perm", perm = "approve", value = true })
allow(d, "leaveGuild", gid)
local last = req(a, "leaveGuild", gid)
assert(not last.ok and last.message.key == "guild.cannotLeaveLastLeader", "加入担当は最後の役職者を代行できない")
allow(b, "leaveGuild", gid)
assert(not guilds.get(gid).perms[tostring(b.UserId)], "脱退で加入権限も消える")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 加入担当の任免・承認/却下・即時勧誘・権限境界・旧形式互換・脱退")
