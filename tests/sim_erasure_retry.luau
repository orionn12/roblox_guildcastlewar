--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "erasure-test" })
rt:mountProject("lobby.project.json")
local common = rt.game.ServerScriptService.Common
local store = rt.requireInstance(common.PlayerStore)
local guilds = rt.requireInstance(common.GuildStore)
rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
local owner = rt:addPlayer("Administrator", function(player)
	player.UserId = 9704392268
end)
local target = rt:addPlayer("ErasureTarget")
local uid, key = target.UserId, "u_" .. target.UserId
assert(store.load(target))
local ok, guild = guilds.create(owner.UserId, owner.Name, "ErasureTest", 1)
assert(ok, "現在の所属ギルドを準備")
local formerOk, former = guilds.create(owner.UserId, owner.Name, "FormerGuild", 1)
assert(formerOk, "脱退済みギルドを準備")
rt.stores.data.Guilds_v1["g_" .. former.id].discussion = {
	{ userId = uid, name = target.Name, text = "left long ago", at = 0 },
}
assert(guilds.join(guild.id, uid, target.Name))
local raw = rt.stores.data.Guilds_v1["g_" .. guild.id]
raw.discussion = {
	{ userId = uid, name = target.Name, text = "remove", at = 1 },
	{ userId = owner.UserId, name = owner.Name, text = "retain", at = 2 },
}
raw.roles = { [tostring(uid)] = "sub" }
raw.perms = { [tostring(uid)] = { approve = true } }
store.update(target, function(data)
	data.guildId, data.guildIds = guild.id, { guild.id }
end)
assert(store.release(target))
rt:removePlayer(target)
local data = rt.stores.data.PlayerData_v1
local allowed = false
assert(not store.erase(uid, function(ids)
	assert(ids[1] == guild.id, "削除の前処理へ所属先が渡る")
	return allowed
end), "関連データの前処理失敗ではプロフィール削除を中止")
assert(data[key] and data[key].guildIds[1] == guild.id, "関連処理が失敗したら削除先の一覧を失わない")
data[key].lock = { jobId = "other-server", at = rt.baseTime }
local called = false
assert(not store.erase(uid, function()
	called = true
	return true
end), "別サーバーの有効な保存ロックがあれば削除を中止")
assert(not called and data[key], "有効な別サーバーロックがあれば関連データも削除しない")
data[key].lock = nil
local admin = rt.requireInstance(rt.game.ServerScriptService.Lobby.AdminCommands)
local bridge = rt.requireInstance(common.MatchBridge)
bridge.setTicket(uid, {
	privateServerId = "ps-erase-test",
	guildId = guild.id,
	guildName = guild.name,
	color = { 255, 0, 0 },
	mercenary = false,
})
bridge.setFriendPresence(uid, { serverId = "lobby-1", at = rt.baseTime })
bridge.updateFlag(guild.id, function()
	return {
		guildId = guild.id,
		name = guild.name,
		color = { 255, 0, 0 },
		members = {
			[tostring(uid)] = { lobby = "lobby-1", name = target.Name, at = rt.baseTime },
			[tostring(owner.UserId)] = { lobby = "lobby-1", name = owner.Name, at = rt.baseTime },
		},
		recruitQueue = { [tostring(uid)] = rt.baseTime + 30 },
		createdAt = rt.baseTime,
		boost = 0,
		boostUntil = 0,
		status = "recruiting",
		updatedAt = rt.baseTime,
	} :: any
end)
bridge.updateFlag("t_" .. tostring(uid), function()
	return {
		guildId = "t_" .. tostring(uid),
		name = target.Name,
		color = { 0, 255, 0 },
		members = { [tostring(uid)] = { lobby = "lobby-1", name = target.Name, at = rt.baseTime } },
		createdAt = rt.baseTime,
		boost = 0,
		boostUntil = 0,
		temporary = true,
		status = "recruiting",
		updatedAt = rt.baseTime,
	} :: any
end)
rt.stores.data.Operations_v1 = {
	reviews = {
		mine = { userId = uid, comment = "remove" },
		other = { userId = owner.UserId, comment = "retain" },
	},
}
for i = 1, 55 do
	rt.stores.data.Operations_v1["feedback:old-day-" .. i] = {
		counts = { [tostring(uid)] = 1, [tostring(owner.UserId)] = 1 },
		entries = {
			{ userId = uid, text = "remove" },
			{ userId = owner.UserId, text = "retain" },
		},
	}
end
for i = 1, 20 do
	rt.stores.data.Operations_v1["feedback:untouched-day-" .. i] = {
		counts = { [tostring(owner.UserId)] = 1 },
		entries = {
			{ userId = owner.UserId, text = "unrelated" },
		},
	}
end
local function eraseCommand()
	local done = false
	rt:spawn(function()
		admin.erase(owner.UserId, tostring(uid) .. " confirm")
		done = true
	end)
	rt:run(15)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	assert(done, "削除コマンドが完了していること")
end
local eraseUser = guilds.eraseUser
guilds.eraseUser = function()
	return false, "common.network"
end
eraseCommand()
assert(data[key] and data[key].guildIds[1] == guild.id, "運営コマンドも部分失敗でプロフィールを残す")
guilds.eraseUser = eraseUser
eraseCommand()
assert(data[key] == nil, "同じ依頼を再試行して最後にプロフィールを削除")
assert(#guilds.get(former.id, true).discussion == 0, "現在の所属一覧にない過去ギルドの投稿も除去")
for i = 1, 55 do
	local day = rt.stores.data.Operations_v1["feedback:old-day-" .. i]
	assert(
		day.counts[tostring(uid)] == nil and #day.entries == 1 and day.entries[1].userId == owner.UserId,
		"2ページ以上の古い投稿も対象者の分だけ除去"
	)
end
assert(rt.stores.data.Operations_v1.reviews.mine == nil and rt.stores.data.Operations_v1.reviews.other, "素材評価も対象者の分だけ除去")
assert(bridge.takeTicket(uid) == nil, "MemoryStoreの途中参加券も即時消去")
assert(bridge.getFriendPresence(uid) == nil, "MemoryStoreのフレンド在席情報も即時消去")
assert(bridge.getFlag("t_" .. tostring(uid)) == nil, "MemoryStoreの臨時フラッグも即時消去")
local remainingFlag = bridge.getFlag(guild.id)
assert(
	remainingFlag
		and remainingFlag.members[tostring(uid)] == nil
		and remainingFlag.members[tostring(owner.UserId)] ~= nil
		and (remainingFlag.recruitQueue == nil or remainingFlag.recruitQueue[tostring(uid)] == nil),
	"MemoryStoreの出陣フラッグ名簿と募集キューから対象者だけ即時消去し他メンバーは維持"
)
local writesBeforeNoopOps = rt.stores.writes
assert(rt.requireInstance(common.OperationsStore).eraseUser(uid), "対象者の記録がない状態での再実行も成功する")
assert(
	rt.stores.writes == writesBeforeNoopOps,
	"対象者の記録が含まれない日次キーや評価には不要なUpdateAsync書き込みを行わない"
)
local cleaned = guilds.get(guild.id, true)
assert(cleaned.members[tostring(uid)] == nil and cleaned.memberCount == 1, "対象者だけがメンバーから外れる")
assert(cleaned.roles[tostring(uid)] == nil and cleaned.perms[tostring(uid)] == nil, "役職と旧権限を除去")
assert(#cleaned.discussion == 1 and cleaned.discussion[1].userId == owner.UserId, "対象者の交流板投稿だけを除去")
local created, solo = guilds.create(uid, target.Name, "ErasureSolo", 1)
assert(created, "最後の1人の削除用ギルドを準備")
assert(guilds.setNotice(solo.id, uid, "Solo personal notice", rt.baseTime))
assert(guilds.setRecruitment(solo.id, uid, true, "Solo personal recruitment"))
assert(guilds.postDiscussion(solo.id, uid, "Solo post", rt.baseTime))
assert(guilds.allianceInvite(guild.id, owner.UserId, solo.id))
assert(guilds.allianceAccept(solo.id, uid, guild.id))
assert(guilds.get(guild.id, true).allianceId ~= nil, "解散前は相手ギルドと同盟関係にある")
assert(guilds.allianceInvite(solo.id, uid, former.id), "解散予定ギルドから別ギルドへ同盟招待を送信")
assert(guilds.get(former.id, true).allianceInvites[solo.id] ~= nil, "解散前は相手ギルドに同盟招待が届いている")
assert(guilds.allianceInvite(guild.id, owner.UserId, former.id))
local originalRead = guilds.read
guilds.read = function(id, fresh)
	if id == former.id and rt.stores.data.Guilds_v1["g_" .. solo.id].dissolved then
		return nil, false
	end
	return originalRead(id, fresh)
end
assert(not guilds.eraseUserEverywhere(uid), "report interrupted cleanup after the last member was erased")
guilds.read = originalRead
assert(guilds.eraseUserEverywhere(uid))
local dissolved = guilds.get(solo.id, true)
assert(dissolved.dissolved and dissolved.ownerId == 0, "最終メンバーの削除では元マスターIDも消す")
assert(
	dissolved.notice == nil
		and dissolved.recruitMessage == nil
		and dissolved.recruitPublished == nil
		and dissolved.discussion == nil
		and dissolved.allianceId == nil
		and dissolved.allies == nil
		and dissolved.allianceInvites == nil,
	"最終メンバー削除による解散時はお知らせ・募集文・交流板・同盟情報も完全消去"
)
assert(
	guilds.get(guild.id, true).allianceId == nil and guilds.get(guild.id, true).allies == nil,
	"解散したギルドの同盟相手からも同盟関係を自動解除"
)
assert(
	guilds.get(former.id, true).allianceInvites == nil or guilds.get(former.id, true).allianceInvites[solo.id] == nil,
	"解散したギルドが送信していた未承認の同盟招待も相手ギルドから自動消去"
)
assert(guilds.eraseUser(solo.id, uid), "解散後も再試行できる")
assert(guilds.get(former.id, true).allianceInvites[guild.id] ~= nil, "retain invitations from an active guild")
local concurrentOk, concurrent = guilds.create(uid, target.Name, "ConcurrentErase", 1)
assert(concurrentOk, "prepare concurrent-membership fixture")
assert(guilds.allianceInvite(concurrent.id, uid, former.id))
local originalEraseUser = guilds.eraseUser
guilds.eraseUser = function(id, userId)
	if id == concurrent.id then
		assert(guilds.join(id, uid + 100000, "ConcurrentMember"))
	end
	return originalEraseUser(id, userId)
end
assert(guilds.eraseUserEverywhere(uid))
guilds.eraseUser = originalEraseUser
assert(not guilds.get(concurrent.id, true).dissolved, "a new member keeps the guild active")
assert(guilds.get(former.id, true).allianceInvites[concurrent.id] ~= nil, "do not use a stale last-member count to remove invitations")
assert(guilds.eraseUser("MISSING", uid), "既にないギルドも再試行の妨げにしない")
-- A stopped server's unfinished claim is resumed through the full administrator
-- workflow, so related cleanup is not accidentally bypassed.
local interrupted = store.prepareRecovery({ version = 9, gold = { free = 0, paid = 0 } })
assert(interrupted, "prepare an interrupted-deletion fixture")
interrupted.guildId, interrupted.guildIds = former.id, { former.id }
interrupted.erasing = "offline-reviewed-token"
interrupted.lock = { jobId = "erase:offline-reviewed-token", at = rt.baseTime - 200 }
data[key] = interrupted
local formerRaw = rt.stores.data.Guilds_v1["g_" .. former.id]
table.insert(formerRaw.discussion, { userId = uid, name = target.Name, text = "pending cleanup", at = 0 })
local function resume(token)
	local done = false
	rt:spawn(function()
		admin.erase(owner.UserId, tostring(uid) .. " confirm", token)
		done = true
	end)
	rt:run(15)
	assert(done and #rt.errors == 0, "offline administrator resume finishes without runtime errors")
end
resume("incorrect-token")
assert(data[key] and #formerRaw.discussion == 1, "incorrect resume token cannot delete profile or related posts")
-- 11/8 ユーザー決定（7.2）：削除は今の保存データだけを消し、過去版には触れない（Robloxが30日で自動で消す）。
-- 過去版の一覧・削除の命令が呼ばれないこと、今のデータを消す呼び出しが失敗したら削除権を残して再試行できることを確かめる。
local versionCalls = 0
local failRemove = true
local getStore = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getStore(service, name)
	if name == "PlayerData_v1" then
		function handle.ListVersionsAsync()
			versionCalls += 1
			error("past versions must not be listed during erasure")
		end
		function handle.RemoveVersionAsync()
			versionCalls += 1
			error("past versions must not be removed during erasure")
		end
		local rawRemove = handle.RemoveAsync
		function handle.RemoveAsync(self, requestedKey)
			assert(requestedKey == key, "remove only the target user key")
			if failRemove then
				failRemove = false
				error("simulated RemoveAsync transport failure")
			end
			return rawRemove(self, requestedKey)
		end
	end
	return handle
end
local versionedStore = rt:require({ modules = {}, values = rt.server.values }, common.PlayerStore)
assert(not versionedStore.erase(uid, function()
	assert(guilds.eraseUserEverywhere(uid), "related cleanup")
	return true
end, "offline-reviewed-token"), "RemoveAsync failure reports incomplete erasure")
assert(data[key] ~= nil and data[key].erasing == "offline-reviewed-token", "failed removal retains the claim for retry")
assert(
	versionedStore.erase(uid, function()
		assert(guilds.eraseUserEverywhere(uid), "retry related cleanup")
		return true
	end, "offline-reviewed-token"),
	"retry finishes erasure"
)
assert(data[key] == nil and #guilds.get(former.id, true).discussion == 0, "resumed erasure reruns related cleanup before erasing profile")
assert(versionCalls == 0, "erasure never lists or removes past versions")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(
	"PASS 削除の部分失敗から再試行・別サーバーロック拒否・過去版に触れない・交流板/役職/解散ギルドの対象ID除去"
)
