--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new({ live = true, jobId = "invite-test" })
rt:mountProject("lobby.project.json")
local common = rt.game:GetService("ServerScriptService").Common
local net = rt.requireInstance(rt.game:GetService("ReplicatedStorage").Shared.Net)
net.setup()
local store = rt.requireInstance(common.PlayerStore)
local guilds = rt.requireInstance(common.GuildStore)
store.start()
rt.requireInstance(common.GuildInvite).start()
local lobby = roblox.Instance.new("Folder")
lobby.Name, lobby.Parent = "Lobby", rt.workspace
local actor, target, thief = rt:addPlayer("Master"), rt:addPlayer("Applicant"), rt:addPlayer("Thief")
rt:run(2)
for _, p in { actor, target, thief } do
	store.load(p)
	p:LoadCharacterAsync()
end
local made, g = guilds.create(actor.UserId, actor.DisplayName, "勧誘試験団", 1)
assert(made, "団を作成")
store.update(actor, function(d)
	d.guildId = g.id
	d.guildIds = { g.id }
end)
local function req(p, action, payload)
	rt:run(2.1)
	return rt:invokeServer("GuildInvite", p, action, payload)
end
local function token()
	local list = rt.remotes.GuildInviteOffer.fired
	return list[#list].args[1].token
end
assert(not req(actor, "send", {}).ok, "不正対象を拒否")
assert(not req(actor, "send", actor.UserId).ok, "自分を誘わない")
target.Character.HumanoidRootPart.CFrame = roblox.CFrame.new(1000, 3, 0)
assert(not req(actor, "send", target.UserId).ok, "遠すぎる対象を拒否")
target.Character.HumanoidRootPart.CFrame = actor.Character.HumanoidRootPart.CFrame
local sent = req(actor, "send", target.UserId)
assert(sent.ok, "近くの相手へ勧誘: " .. sent.message.key .. " " .. table.concat(rt.warnings, "\n"))
local first = token()
assert(#store.get(target).guildIds == 0 and not guilds.get(g.id).members[tostring(target.UserId)], "同意前は加入しない")
assert(not req(thief, "answer", { token = first, accept = true }).ok, "別人による同意を拒否")
assert(req(target, "answer", { token = first, accept = true }).ok, "本人の同意で加入")
assert(store.get(target).guildId == g.id and guilds.get(g.id).members[tostring(target.UserId)], "所属の両保存先を更新")
assert(not req(target, "answer", { token = first, accept = true }).ok, "トークン再利用を拒否")
-- 普通のメンバーによる勧誘は、既存の加入承認を迂回しない。
store.update(target, function(d)
	d.guildId = g.id
end)
assert(req(target, "send", thief.UserId).ok, "メンバーも誘える")
local pending = token()
assert(req(thief, "answer", { token = pending, accept = true }).ok, "本人は申請に同意")
assert(#store.get(thief).guildIds == 0 and store.get(thief).pendingGuilds[1] == g.id, "メンバーの勧誘は承認待ち")
assert(guilds.get(g.id).pending[tostring(thief.UserId)] and not guilds.get(g.id).members[tostring(thief.UserId)], "権限を越えて直接加入させない")
-- 期限、場所、勧誘者の所属変更。
local newcomer = rt:addPlayer("Newcomer")
rt:run(2)
newcomer:LoadCharacterAsync()
store.load(newcomer)
assert(req(actor, "send", newcomer.UserId).ok, "期限テスト用に勧誘")
local expired = token()
rt:run(61)
assert(not req(newcomer, "answer", { token = expired, accept = true }).ok, "期限切れ同意を拒否")
lobby:Destroy()
assert(not req(actor, "send", newcomer.UserId).ok, "戦闘中は勧誘不可")
actor:SetAttribute("SocialRoom", true)
newcomer:SetAttribute("SocialRoom", true)
assert(req(actor, "send", newcomer.UserId).ok, "雑談ルームで勧誘")
local revoked = token()
assert(guilds.setSub(g.id, actor.UserId, target.UserId, true), "leave a successor before the inviter departs")
assert(guilds.leave(g.id, actor.UserId), "勧誘者が退団")
assert(not req(newcomer, "answer", { token = revoked, accept = true }).ok, "同意時にも勧誘者の所属を確認")
assert(#store.get(newcomer).pendingGuilds == 0, "加入失敗時は今回確保した枠を戻す")
-- A disconnect after reservation must leave enough durable information to recover membership.
local madeAgain, recovery = guilds.create(actor.UserId, actor.DisplayName, "再接続試験団", 1)
assert(madeAgain, "復旧検査用の団")
store.update(actor, function(d)
	d.guildId = recovery.id
	d.guildIds = { recovery.id }
end)
assert(req(actor, "send", newcomer.UserId).ok, "保存中切断の検査用勧誘")
local recoveringToken = token()
local originalAccept = guilds.acceptInvite
guilds.acceptInvite = function(...)
	assert(table.find(store.get(newcomer).pendingGuilds, recovery.id), "団の保存前に本人の申請枠を確保")
	assert(store.release(newcomer), "待機中に本人データを保存して解放")
	return originalAccept(...)
end
assert(req(newcomer, "answer", { token = recoveringToken, accept = true }).ok, "切断と加入保存の重なり")
guilds.acceptInvite = originalAccept
assert(store.get(newcomer) == nil, "退出したプロフィールを復活させない")
assert(guilds.get(recovery.id).members[tostring(newcomer.UserId)], "団側の承認は保存済み")
local restored = store.load(newcomer)
assert(restored and table.find(restored.pendingGuilds, recovery.id), "再接続時に承認を回収できる予約が残る")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 勧誘の本人同意・なりすまし/再利用/期限/距離/場所拒否・直接加入/承認待ち・退団後拒否 OK")
