--!strict
local Runtime = require("./sim/Runtime")
local nativeReferral = require("@lune/process").args[1] == "referral"
local rt = Runtime.new({ live = true, jobId = "invite-lobby", placeId = 111, gameId = 777 })
rt:mountProject("lobby.project.json")
local rep = rt.game.ReplicatedStorage
local config = rt.requireInstance(rep.Shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
rt.requireInstance(rep.Shared.Net).setup()
local common = rt.game.ServerScriptService.Common
local store = rt.requireInstance(common.PlayerStore)
store.start()
local host, member, merc, stranger = rt:addPlayer("Host"), rt:addPlayer("Member"), rt:addPlayer("Merc"), rt:addPlayer("Stranger")
rt:run(1)
for _, p in { host, member, merc, stranger } do
	store.load(p)
	store.get(p).starterChosen = true
end
local guilds = rt.requireInstance(common.GuildStore)
local ok, guild = guilds.create(host.UserId, host.DisplayName, "招待検査", 1)
assert(ok, "招待試験のギルド作成")
guild.members[tostring(member.UserId)] = { name = member.Name, role = "member" }
local bridge = rt.requireInstance(common.MatchBridge)
local friend = rt.requireInstance(common.FriendService)
local launch = assert(bridge.createInviteLaunch(host.UserId))
assert(#launch <= 200, "Official launch-data size limit")
for _, p in { member, merc, stranger } do
	p.GetJoinData = function()
		return if nativeReferral then { ReferredByPlayerId = host.UserId } else { LaunchData = launch }
	end
end
rt.friends[host.UserId .. ":" .. member.UserId] = true
rt.friends[host.UserId .. ":" .. merc.UserId] = true
assert(friend.inviter(stranger) == nil, "友達でない相手の申告は拒否")
assert(
	friend.inviter(member) == host.UserId,
	if nativeReferral then "Official referral and friendship are both verified" else "Server-issued launch reference and friendship are both verified"
)
if nativeReferral then
	local malformed = rt:addPlayer("MalformedReferral")
	local friendshipCalls = 0
	malformed.IsFriendsWithAsync = function()
		friendshipCalls += 1
		return true
	end
	for _, value in { 0, -1, math.huge, 0 / 0, 1.5, tostring(host.UserId), malformed.UserId } do
		malformed.GetJoinData = function()
			return { ReferredByPlayerId = value }
		end
		assert(friend.inviter(malformed) == nil, "invalid and self referrals are rejected")
	end
	assert(friendshipCalls == 0, "invalid IDs never reach the friendship API")
	malformed.GetJoinData = function()
		return nil
	end
	assert(friend.inviter(malformed) == nil, "unavailable join data is rejected safely")
	local precedence = rt:addPlayer("ReferralPrecedence")
	rt.friends[host.UserId .. ":" .. precedence.UserId] = true
	precedence.GetJoinData = function()
		return { LaunchData = launch, ReferredByPlayerId = precedence.UserId }
	end
	assert(friend.inviter(precedence) == host.UserId, "server-issued launch references keep priority")
end
bridge.setFriendPresence(
	host.UserId,
	{ name = host.DisplayName, place = 222, privateId = "battle", team = guild.id, guild = guild.id, lobbyJob = "invite-lobby" }
)
bridge.setMatch("battle", {
	matchId = "m",
	accessCode = "server-secret",
	seed = 1,
	createdAt = 0,
	flags = { [guild.id] = { name = guild.name, color = { 100, 120, 140 } } },
	members = {},
	mercenaries = {},
})
bridge.publishBattle({
	privateServerId = "battle",
	matchId = "m",
	accessCode = "server-secret",
	remainingSeconds = 900,
	totalPlayers = 1,
	flags = { [guild.id] = 1 },
	names = { [guild.id] = guild.name },
	updatedAt = 0,
})
assert(friend.join(member), "同じギルドの友達は合流可能")
assert(rt.stores.data.PlayerData_v1["u_" .. member.UserId].guildId == guild.id, "選択中のギルドを自動で切り替え")
local ticket = bridge.takeTicket(member.UserId)
assert(ticket and not ticket.mercenary and ticket.inviterId == host.UserId, "正規メンバーの参加券")
assert(rt.teleports[#rt.teleports].accessCode == "server-secret", "サーバーから取得した予約先だけ使用")
assert(friend.join(merc), "別ギルドの友達も傭兵として合流")
assert(bridge.takeTicket(merc.UserId).mercenary, "ギルドへの無断加入はしない")
store.load(merc)
bridge.publishBattle({
	privateServerId = "battle",
	matchId = "m",
	accessCode = "server-secret",
	remainingSeconds = 900,
	totalPlayers = 20,
	flags = { [guild.id] = 20 },
	names = { [guild.id] = guild.name },
	updatedAt = 0,
})
assert(not friend.join(merc), "20人の陣営には入れない")
-- A new invitee must choose a starter before joining a battle.
store.get(merc).starterChosen = false
assert(not friend.join(merc), "Starter selection cannot be bypassed")
store.get(merc).starterChosen = true
local forged = rt:addPlayer("ForgedHop")
rt.friends[host.UserId .. ":" .. forged.UserId] = true
forged.GetJoinData = function()
	return { SourceGameId = 999, TeleportData = { friendInviter = host.UserId } }
end
assert(friend.inviter(forged) == nil, "External teleport data cannot claim an internal inviter")
forged.GetJoinData = function()
	return { SourceGameId = 777, TeleportData = { friendInviter = host.UserId } }
end
assert(friend.inviter(forged) == host.UserId, "Verified internal hops retain the inviter")
local stats = rt.requireInstance(common.Statistics)
if nativeReferral then
	store.load(member)
	friend.start()
	for _, destination in { "invite-lobby", "other-lobby", "battle" } do
		bridge.setFriendPresence(host.UserId, {
			name = host.DisplayName,
			place = if destination == "battle" then 222 else 111,
			lobbyJob = if destination == "battle" then "invite-lobby" else destination,
		})
		local info = rt:invokeServer("FriendInvite", member, "info")
		assert(info.ok, "Invite information remains available")
		if destination == "invite-lobby" then
			assert(info.target == nil, "Already in the inviter's lobby: hide the unusable join action")
		else
			assert(info.target and info.target.battle == (destination == "battle"), "Other lobbies and battles remain joinable")
		end
	end
end
stats.add("economy.goldSource", 125)
stats.add("invite.PromptOpened", 2)
stats.flush()
local snapshot = stats.snapshot()
assert(snapshot.ok and snapshot.counts["economy.goldSource"] == 125, "匿名集計を永続化")
stats.flush()
assert(stats.snapshot().counts["economy.goldSource"] == 125, "再送しても二重加算しない")
-- A timeout after the database committed must not double the next retry.
local handle = rt.services.DataStoreService:GetDataStore("GameStatistics_v1")
local update = handle.UpdateAsync
handle.UpdateAsync = function(self, key, transform)
	update(self, key, transform)
	error("committed response lost")
end
stats.add("economy.goldSource", 5)
stats.flush()
handle.UpdateAsync = update
stats.flush()
assert(stats.snapshot().counts["economy.goldSource"] == 130, "Committed-but-failed response is deduplicated")
rt.workspace:SetAttribute("PrivateDebugOwner", "1001")
stats.add("economy.goldSource", 999)
assert(stats.snapshot().counts["economy.goldSource"] == 130, "専用テスト戦場は集計しない")
rt.workspace:SetAttribute("PrivateDebugOwner", nil)
rt.requireInstance(common.OperationsService).start()
assert(not rt:invokeServer("Operations", stranger, "statistics").ok, "統計は管理者のみ読み出し可能")
for _, value in rt.stores.data.GameStatistics_v1 do
	assert(not value.userId and not value.name, "統計に人物の識別情報を入れない")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 友達の検証・正規／傭兵の合流・満員拒否、匿名統計の保存と権限制限")
