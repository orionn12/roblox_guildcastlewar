--!strict
-- TextChannelの参加者を模擬し、脱退後の送受信を検査する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local channels = roblox.Instance.new("Folder")
channels.Name = "TextChannels"
channels.Parent = rt.game:GetService("TextChatService")
local callbacks = rt.chatCallbacks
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
assert(channel.Name == "ギルド", "タブはギルドと表示し、内部IDを出さない")
assert(channel:FindFirstChild(tostring(member.UserId)), "加入者の送受信元が作られる")
-- 11/9（D-14）：全体へは1回だけ入れる。途中でギルドに入っても全体から外して入れ直さない
-- （入れ直すとそのクライアントが全体へ送れなくなった・実機A）。この場合、次に場所を移るまでタブはギルドが前になる
local publicChannel = nil
local publicJoins = 0
for _, join in rt.chatJoins do
	if join.id == member.UserId and join.channel:GetAttribute("ChatDestination") == "public" then
		publicChannel = join.channel
		publicJoins += 1
	end
end
assert(publicChannel and publicJoins == 1, "全体へは1回だけ入る（入れ直さない）")
local copies = 0
for _, source in (publicChannel :: any):GetChildren() do
	if source:IsA("TextSource") and source.UserId == member.UserId then
		copies += 1
	end
end
assert(copies == 1, "全体の送受信元は1つだけ")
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
rt.onChatAdd = function()
	assert(guilds.leave(gid, member.UserId), "チャンネル追加待ちの間に脱退する")
	players.update(member, function(d)
		d.guildIds, d.guildId = {}, ""
	end)
end
req(member, "getState")
assert(channel:FindFirstChild(tostring(member.UserId)) == nil, "遅れて完了した追加で脱退者を戻さない")
assert(not deliver(fromMaster, { UserId = member.UserId }), "追加待ち中に脱退した人にも配信しない")
-- 最後の1人（マスター）が抜けると、誰もいないチャンネルは消える（長く動くロビーで増え続けない）
rt.onChatAdd = nil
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
assert(third:GetAttribute("VoiceGuildId") == secondId, "作成直後にVoiceGuildIdも2つ目の団に更新される")
assert(req(third, "switchGuild", firstId).ok, "1つ目の団へ主ギルドを切り替える")
first, second = guildChannel(firstId), guildChannel(secondId)
assert(
	first ~= nil and first:FindFirstChild(tostring(third.UserId)) ~= nil and (second == nil or second:FindFirstChild(tostring(third.UserId)) == nil),
	"switchGuild直後にgetStateを待たず主ギルドのチャットチャンネルが切り替わる"
)
assert(third:GetAttribute("VoiceGuildId") == firstId, "switchGuild直後にVoiceGuildIdも切り替わる")
-- Alliance metadata must no longer create a fourth text channel.
local chatService = rt.requireInstance(rt.game.ServerScriptService.Common.GuildChat)
chatService.syncAlliance(third, "alliance-test")
for _, channel in channels:GetChildren() do
	assert(not channel:GetAttribute("AllianceId"), "no fourth alliance chat tab")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS guild membership, cross-server relay, leave and add-race revocation; no fourth channel")
