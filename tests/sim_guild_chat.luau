--!strict
-- TextChannelの参加者を模擬し、脱退後の送受信を検査する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local channels = roblox.Instance.new("Folder")
channels.Name = "TextChannels"
channels.Parent = rt.game:GetService("TextChatService")
local callbacks = {}
local onAdd = nil
roblox.implementProperty("TextChannel", "ShouldDeliverCallback", function(self)
	return callbacks[Runtime.keyOf(self)]
end, function(self, fn)
	callbacks[Runtime.keyOf(self)] = fn
end)
roblox.implementMethod("TextChannel", "AddUserAsync", function(self, id)
	local name = tostring(id)
	local existing = self:FindFirstChild(name)
	if existing then
		return existing, false
	end
	if onAdd then
		local fn = onAdd
		onAdd = nil
		fn()
	end
	local source = roblox.Instance.new("TextSource")
	source.Name = name
	source.UserId = id
	source.Parent = self
	return source, true
end)
rt:runServerScript("Lobby")
local master, member = rt:addPlayer("Master"), rt:addPlayer("Member")
rt:run(2)
local function req(player, action, payload)
	rt:run(0.3)
	return rt:invokeServer("LobbyRequest", player, action, payload)
end
assert(req(master, "chooseStarter", "warrior").ok, "職業を選べる")
assert(req(member, "chooseStarter", "warrior").ok, "職業を選べる")
assert(req(master, "createGuild", { name = "チャット検証団", color = 1 }).ok, "団を作成する")
local state = req(master, "getState")
local gid = state.profile.guildId
assert(req(member, "joinGuild", gid).ok, "加入申請を送る")
local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local guilds = rt.requireInstance(common:FindFirstChild("GuildStore"))
local players = rt.requireInstance(common:FindFirstChild("PlayerStore"))
assert(guilds.decide(gid, master.UserId, member.UserId, true), "加入を承認する")
req(member, "getState")
local function guildChannel(id)
	for _, c in channels:GetChildren() do
		if c:GetAttribute("GuildId") == id then
			return c
		end
	end
	return nil
end
local channel = guildChannel(gid)
assert(channel ~= nil, "ギルドチャンネルが作られる")
assert(channel.Name == "Guild", "チャットのタブには「Guild」と出る（ギルドの番号は出さない）")
assert(channel:FindFirstChild(tostring(member.UserId)), "加入者の送受信元が作られる")
local deliver = callbacks[Runtime.keyOf(channel)]
local fromMaster = { TextSource = { UserId = master.UserId } }
assert(deliver(fromMaster, { UserId = member.UserId }), "確認済みの同じ団のメンバーには配信する")
assert(not deliver(fromMaster, { UserId = 999999 }), "団外の受信者には配信しない")
-- サーバーを越える（#123）：送られた文はフィルタを通して1回だけ MessagingService へ流れる
local msg = { TextSource = { UserId = master.UserId }, MessageId = "m-1", Text = "集合！" }
deliver(msg, { UserId = member.UserId })
deliver(msg, { UserId = master.UserId })
rt:run(0.5)
local sent = 0
for _, p in rt.published do
	if p.topic == "GuildChat_v1" then
		sent += 1
		assert(p.data.k == "g" and p.data.id == gid and p.data.t == "集合！" and p.data.n == master.DisplayName, "ギルドの文が流れる")
	end
end
assert(sent == 1, `同じ文は1回だけ流す（{sent}）`)
-- 自分のサーバーから流した文は、自分のサーバーでは出さない（チャット欄にもう出ている）
local before = #rt:remoteFired("CrossChat")
assert(before == 0, `自分のサーバーの文は CrossChat で重ねて出さない（{before}）`)
-- 別のサーバーから届いた文は、このサーバーの同じギルドの人だけに出す
rt:deliverMessage("GuildChat_v1", { k = "g", id = gid, n = "遠くの団員", u = 424242, t = "北門に集合", j = "other-server" })
rt:deliverMessage("GuildChat_v1", { k = "g", id = "OTHER1", n = "よその人", u = 434343, t = "関係ない", j = "other-server" })
rt:run(0.5)
local got = rt:remoteFired("CrossChat")
local toMember, toOther = 0, 0
for _, f in got do
	if f.args[1].t == "北門に集合" then
		toMember += 1
	elseif f.args[1].t == "関係ない" then
		toOther += 1
	end
end
assert(toMember == 2, `別のサーバーの文が団員2人に届く（{toMember}）`)
assert(toOther == 0, "よそのギルドの文は届かない")
assert(req(member, "leaveGuild").ok, "団を脱退する")
assert(not deliver(fromMaster, { UserId = member.UserId }), "脱退直後から配信を拒否する")
assert(not deliver({ TextSource = { UserId = member.UserId } }, { UserId = master.UserId }), "脱退者からの送信も配信しない")
req(member, "getState")
assert(channel:FindFirstChild(tostring(member.UserId)) == nil, "脱退者の送受信元を削除する")
assert(req(member, "joinGuild", gid).ok, "再加入申請できる")
assert(guilds.decide(gid, master.UserId, member.UserId, true), "再加入を承認する")
onAdd = function()
	assert(guilds.leave(gid, member.UserId), "チャンネル追加待ちの間に脱退する")
	players.update(member, function(d)
		d.guildIds, d.guildId = {}, ""
	end)
end
req(member, "getState")
assert(channel:FindFirstChild(tostring(member.UserId)) == nil, "遅れて完了した追加で脱退者を戻さない")
assert(not deliver(fromMaster, { UserId = member.UserId }), "追加待ち中に脱退した人にも配信しない")
-- 最後の1人（マスター）が抜けると、誰もいないチャンネルは消える（長く動くロビーで増え続けない）
onAdd = nil
rt:removePlayer(master)
rt:run(2)
assert(guildChannel(gid) == nil, "an empty guild channel is removed")
-- 2つ所属していても、チャットは主ギルドだけ（設計書 4.9）
local third = rt:addPlayer("Third")
rt:run(2)
assert(req(third, "chooseStarter", "warrior").ok, "職業を選べる")
assert(req(third, "createGuild", { name = "一つ目の団", color = 2 }).ok, "1つ目の団を作る")
local firstId = req(third, "getState").profile.guildId
assert(req(third, "createGuild", { name = "二つ目の団", color = 3 }).ok, "2つ目の団を作る（主ギルドになる）")
local secondId = req(third, "getState").profile.guildId
assert(firstId ~= secondId, "主ギルドが2つ目に替わる")
req(third, "getState")
local first, second = guildChannel(firstId), guildChannel(secondId)
assert(second ~= nil and second:FindFirstChild(tostring(third.UserId)) ~= nil, "主ギルドのチャットに入る")
assert(first == nil or first:FindFirstChild(tostring(third.UserId)) == nil, "主ギルドでない所属ギルドのチャットには入らない")
-- 同盟チャット（設計書 4.9・#92）：主ギルドが同じ同盟の人だけ
local x, y = rt:addPlayer("AllyX"), rt:addPlayer("AllyY")
rt:run(2)
local function sreq(p, action, payload)
	rt:run(2.1)
	return rt:invokeServer("LobbyRequest", p, action, payload)
end
assert(sreq(x, "chooseStarter", "warrior").ok and sreq(y, "chooseStarter", "warrior").ok, "starters")
assert(sreq(x, "createGuild", { name = "同盟チャット甲", color = 4 }).ok, "guild X")
assert(sreq(y, "createGuild", { name = "同盟チャット乙", color = 5 }).ok, "guild Y")
local gx, gy = sreq(x, "getState").profile.guildId, sreq(y, "getState").profile.guildId
assert(sreq(x, "allianceInvite", { guildId = gx, target = gy }).ok, "X invites Y")
assert(sreq(y, "allianceAccept", { guildId = gy, from = gx }).ok, "Y accepts")
sreq(x, "getState")
sreq(y, "getState")
rt:run(1)
local allianceId = sreq(x, "getState").profile.guild.allianceId
rt:run(1)
local ach = nil
for _, ch in channels:GetChildren() do
	if ch:GetAttribute("AllianceId") == allianceId then
		ach = ch
	end
end
assert(ach ~= nil and ach.Name == "Alliance", "an alliance channel exists (tab name Alliance)")
assert(ach:FindFirstChild(tostring(x.UserId)) and ach:FindFirstChild(tostring(y.UserId)), "both allied guild members are in the alliance chat")
assert(ach:FindFirstChild(tostring(third.UserId)) == nil, "a player outside the alliance is not in the alliance chat")
local adeliver = callbacks[Runtime.keyOf(ach)]
assert(adeliver({ TextSource = { UserId = x.UserId } }, { UserId = y.UserId }), "alliance chat delivers between allies")
assert(not adeliver({ TextSource = { UserId = x.UserId } }, { UserId = third.UserId }), "alliance chat does not deliver to outsiders")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS ギルドチャット：加入・脱退後の権限解除")
