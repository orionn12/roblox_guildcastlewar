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
assert(guilds.eraseUser(solo.id, uid))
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
assert(guilds.eraseUser(solo.id, uid), "解散後も再試行できる")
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
local pastVersions = { "v1-old", "v2-old", "v3-old" }
local failVersionDelete = true
local failClaimVersionDelete = true
local omitClaimInfo = false
local claimSeq = 3
local activeClaimVersion = "v4-claim"
local claimVersionsInHistory: { [string]: boolean } = {}
local getStore = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getStore(service, name)
	if name == "PlayerData_v1" then
		local rawUpdate = handle.UpdateAsync
		function handle.UpdateAsync(self, requestedKey, fn)
			local updated = rawUpdate(self, requestedKey, fn)
			if updated and not omitClaimInfo then
				claimSeq += 1
				activeClaimVersion = "v" .. tostring(claimSeq) .. "-claim"
				claimVersionsInHistory[activeClaimVersion] = true
			end
			-- 実際のDataStoreKeyInfoはtableでなく情報オブジェクト。
			local info = newproxy(true)
			getmetatable(info).__index = { Version = activeClaimVersion }
			return updated, if updated and not omitClaimInfo then info else nil
		end
		function handle.ListVersionsAsync(_, requestedKey, _, _, _, pageSize)
			assert(requestedKey == key, "list versions for target user key")
			local list = {}
			for _, v in pastVersions do
				table.insert(list, { Version = v, IsDeleted = false })
			end
			for v in claimVersionsInHistory do
				table.insert(list, { Version = v, IsDeleted = false })
			end
			local size, offset = pageSize or 50, 1
			local pages = { IsFinished = #list <= size }
			function pages:GetCurrentPage()
				local rows = {}
				for i = offset, math.min(offset + size - 1, #list) do
					table.insert(rows, list[i])
				end
				return rows
			end
			function pages:AdvanceToNextPageAsync()
				offset += size
				self.IsFinished = offset + size > #list
			end
			return pages
		end
		function handle.RemoveVersionAsync(_, requestedKey, version)
			assert(requestedKey == key, "remove versions only for target user key")
			if data[key] ~= nil then
				assert(version ~= activeClaimVersion, "remove only historical versions before final RemoveAsync")
			end
			if failVersionDelete and version == "v2-old" then
				failVersionDelete = false
				error("simulated version removal transport failure")
			end
			if failClaimVersionDelete and data[key] == nil and version == activeClaimVersion then
				failClaimVersionDelete = false
				error("simulated post-RemoveAsync claim version removal failure")
			end
			local idx = table.find(pastVersions, version)
			if idx then
				table.remove(pastVersions, idx)
			end
			claimVersionsInHistory[version] = nil
		end
	end
	return handle
end
local versionedStore = rt:require({ modules = {}, values = rt.server.values }, common.PlayerStore)
assert(not versionedStore.erase(uid, function()
	return true
end, "offline-reviewed-token"), "version removal transport failure aborts erasure before final RemoveAsync")
assert(data[key] ~= nil and data[key].erasing == "offline-reviewed-token", "failed version deletion retains claim for retry")
assert(#pastVersions == 2, "first version removed before simulated failure on second version")
omitClaimInfo = true
assert(not versionedStore.erase(uid, function()
	return true
end, "offline-reviewed-token"), "版情報が欠けたときは削除権の版を推測せず中断する")
assert(data[key] and #pastVersions == 2, "版不明では現在のプロフィールも過去版も消さない")
omitClaimInfo = false
assert(not versionedStore.erase(uid, function()
	assert(guilds.eraseUserEverywhere(uid), "retry related cleanup")
	return true
end, "offline-reviewed-token"), "post-RemoveAsync claimVersion removal failure reports incomplete erasure so claimVersion can be retried")
assert(data[key] == nil and #pastVersions == 0, "historical versions and current key were removed before post-RemoveAsync failure")
assert(next(claimVersionsInHistory) ~= nil, "unremoved claimVersion still remains in version history until retry")
assert(
	versionedStore.erase(uid, function()
		assert(guilds.eraseUserEverywhere(uid), "retry related cleanup")
		return true
	end, "offline-reviewed-token"),
	"retry after post-RemoveAsync failure purges lingering claimVersion and temporary claimVersion"
)
assert(data[key] == nil and #guilds.get(former.id, true).discussion == 0, "resumed erasure reruns related cleanup before erasing profile")
assert(#pastVersions == 0 and next(claimVersionsInHistory) == nil, "all historical and claim versions are purged on retry")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 削除の部分失敗から再試行・別サーバーロック拒否・過去版消去・交流板/役職/解散ギルドの対象ID除去")
