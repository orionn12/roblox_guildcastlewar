--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
local function check(value: any, message: string?)
	assert(value, message or "guild revision operation must succeed")
end
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local master, member, applicant = rt:addPlayer("Master"), rt:addPlayer("Member"), rt:addPlayer("Applicant")
rt:run(1)
local function req(player, action, payload)
	rt:run(2.1)
	local result = rt:invokeServer("LobbyRequest", player, action, payload)
	check(result, action)
	return result
end
for _, p in { master, member, applicant } do
	check(req(p, "chooseStarter", "warrior").ok)
end
check(req(master, "createGuild", { name = "Guild Revision", color = 9 }).ok)
local gid = req(master, "getState").profile.guildId
local guilds = rt.requireInstance(rt.game.ServerScriptService.Common.GuildStore)
check(guilds.get(gid).colorIndex == 1, "creation uses default color; color is edited later")
check(#guilds.recruiting(100) == 0, "new guild is private until leaders publish recruitment")
check(req(master, "setGuildNotice", { guildId = gid, text = "Members only notice" }).ok)
check(req(master, "setGuildRecruitment", { guildId = gid, text = "Join our guild", published = true }).ok)
local listing = guilds.recruiting(100)
check(#listing == 1 and listing[1].notice == "Join our guild", "private announcements are never recruitment copy")
check(req(member, "joinGuild", { code = gid, message = "Please accept me" }).ok)
local pending = req(master, "getState").profile.guild.pending
check(pending[1].message == "Please accept me", "application message is retained")
check(req(master, "decideRequest", { guildId = gid, userId = member.UserId, accept = true }).ok)
check(req(member, "getState").profile.guildId == gid)
check(not req(member, "setGuildNotice", { guildId = gid, text = "forged" }).ok)
check(not req(member, "setGuildRecruitment", { guildId = gid, text = "forged", published = false }).ok)
check(not req(applicant, "postGuildDiscussion", { guildId = gid, text = "forged" }).ok)
check(req(member, "postGuildDiscussion", { guildId = gid, text = "Hello guild" }).ok)
local summary = req(master, "getState").profile.guild
check(#summary.discussion == 1 and summary.discussion[1].userId == member.UserId)
check(summary.notice == "Members only notice", "discussion never overwrites announcement")
check(req(master, "manageMember", { guildId = gid, action = "perm", perm = "approve", value = true, userId = member.UserId }).ok)
check(req(applicant, "joinGuild", { code = gid, message = "Application two" }).ok)
check(req(member, "decideRequest", { guildId = gid, userId = applicant.UserId, accept = true }).ok, "delegated member can approve")
check(req(master, "setGuildRecruitment", { guildId = gid, text = "", published = false }).ok)
check(#guilds.recruiting(100) == 0, "hidden guild leaves recruitment list immediately")
check(req(master, "setGuildMark", { guildId = gid, symbol = 120, bg = 1, color = 1, image = 123 }).ok)
check(not req(master, "setGuildColor", { guildId = gid, color = 2 }).ok, "custom image blocks preset color changes")
check(req(master, "setGuildMark", { guildId = gid, symbol = 120, bg = 1, color = 1 }).ok)
check(req(master, "setGuildColor", { guildId = gid, color = 10 }).ok)
for i = 1, 47 do
	check(guilds.join(gid, 10000 + i, "Member" .. i))
end
check(guilds.get(gid).memberCount == 50, "guild holds fifty members")
check(guilds.requestJoin(gid, 99999, "Over capacity"))
check(not guilds.decide(gid, master.UserId, 99999, true), "fifty-first member is rejected")
local progression = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Progression)
check(progression.memberCap(1) == 50 and progression.memberCap(10) == 50)
local seen = {}
check(#progression.MarkSymbols == 240)
for id, definition in progression.MarkSymbols do
	if id <= 120 then
		check(not seen[definition.icon], "選べる120個のマークは重複しない")
	else
		check(definition.icon == progression.MarkSymbols[id - 120].icon, "旧番号は同じ絵の飾りなしへ表示")
	end
	-- 11/10 実機A/B：Robloxの文字にない絵文字は「□」になる。見つかったものを使わない
	for _, missing in { "🪶", "♜", "♞", "🦬", "🦫", "🦤", "🦭", "🪼", "🪸", "🪷", "✦" } do
		check(not string.find(definition.icon, missing, 1, true), "emblem uses a glyph Roblox can render")
	end
	seen[definition.icon] = true
	check(definition.level == 1)
end
-- 11/12 Claude（A/B実機v160）：メンバー操作の開閉「▾」が「□」になった（11/3の招待と同じ）。画面の文言に字体にない記号を使わない
local strings = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Strings)
for key, entry in strings do
	for _, text in { entry.ja or "", entry.en or "" } do
		for _, missing in { "▾", "▴", "✦" } do
			check(not string.find(text, missing, 1, true), "文言 " .. key .. " に字体にない記号 " .. missing)
		end
	end
end
check(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS guild revision: fifty members, recruitment privacy, discussion, application messages, delegated approval, custom image, 120 emblems")
