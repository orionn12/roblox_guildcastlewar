--!strict
-- 11/13 Claude（E-32・D-19）：ギルドの一覧の「メッセージ・在席・最後のログイン」で、
-- いないメンバーの保存データを読まず、作者がいなくてもメッセージが出ることを確かめる。
-- 修正前（3040b7b）は、Master1人＋不在49人の10分で他人のPlayerDataを約1000回読み、49人の本文は0人表示だった。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "public-reads" })
rt:mountProject("lobby.project.json")
local service = rt.services.DataStoreService
local getStore, getOrdered = service.GetDataStore, service.GetOrderedDataStore
local ds = getStore(service, "PlayerData_v1")
local get = ds.GetAsync
local playerReads, sortedReads = 0, 0
function ds.GetAsync(self, key, ...)
	local uid = tonumber(string.sub(key, 3))
	if string.sub(key, 1, 2) == "u_" and uid and uid >= 50000 then
		playerReads += 1
	end
	return get(self, key, ...)
end
service.GetDataStore = function(self, name, ...)
	return if name == "PlayerData_v1" then ds else getStore(self, name, ...)
end
service.GetOrderedDataStore = function(self, name, ...)
	local s = getOrdered(self, name, ...)
	if string.sub(name, 1, 13) == "GuildSeen_v1_" then
		local sorted = s.GetSortedAsync
		function s.GetSortedAsync(...)
			sortedReads += 1
			return sorted(...)
		end
	end
	return s
end
local online: { [number]: boolean } = {}
rt.services.TextService.FilterStringAsync = function(_, text, author)
	if not online[author] then
		error("The sender must be connected to the current server") -- 公式・11/13 A実機
	end
	return {
		GetNonChatStringForBroadcastAsync = function()
			return text
		end,
	}
end
rt:runServerScript("Lobby")
local master = rt:addPlayer("Master")
online[master.UserId] = true
rt:run(1)
local function req(player, action, payload)
	rt:run(2.1)
	return rt:invokeServer("LobbyRequest", player, action, payload)
end
assert(req(master, "chooseStarter", "warrior").ok, "職を選ぶ")
assert(req(master, "createGuild", { name = "Reads", color = 9 }).ok, "ギルドを作る")
local gid = req(master, "getState").profile.guildId
local guilds = rt.requireInstance(rt.game.ServerScriptService.Common.GuildStore)
local seen = rt.stores.orderedStore("GuildSeen_v1_" .. gid)
local base = math.floor(rt.baseTime + rt.now)
for i = 1, 49 do
	local uid = 50000 + i
	assert(guilds.join(gid, uid, "Off" .. i))
	-- 書いたとき（作者がいた）に通した本文がギルドの記録にある。うち10人は別のロビーにいる
	assert(guilds.setProfileMessage(gid, uid, "hello " .. i))
	seen:SetAsync(tostring(uid), (base - 3600) * 2 + (if i <= 10 then 1 else 0))
	rt.stores.data.PlayerData_v1["u_" .. uid] = { version = 10, equipmentVersion = 1, statusMessage = "hello " .. i, lastSeenAt = 1 }
end
playerReads, sortedReads = 0, 0
local shown, onlineCount, lastSeen = 0, 0, 0
for _ = 1, 300 do
	local s = req(master, "getState")
	shown, onlineCount, lastSeen = 0, 0, 0
	for _, m in s.profile.guild.members do
		local pub = m.publicProfile
		if m.userId ~= master.UserId and pub then
			if pub.message ~= "" then
				shown += 1
			end
			if pub.online then
				onlineCount += 1
			elseif pub.lastSeenAt > 0 then
				lastSeen += 1
			end
		end
	end
end
print(
	("10分：他人のPlayerData読み込み %d 回・在席の一括読み込み %d 回・本文表示 %d/49・オンライン %d・最後のログイン %d"):format(
		playerReads,
		sortedReads,
		shown,
		onlineCount,
		lastSeen
	)
)
assert(playerReads == 0, "一覧の表示で他人の保存データを読まない")
assert(sortedReads <= 12, "在席はギルドごとに1分に1回までまとめて読む")
assert(shown == 49, "作者がいなくても、書いたときに通した本文を見せる（11/13ユーザー決定）")
-- 10人はオンラインの印が1時間前なので、落ちたサーバーの印として扱いオフラインにする
assert(onlineCount == 0 and lastSeen == 49, "古いオンラインの印はオフライン、全員に最後のログイン")
local fresh = math.floor(rt.baseTime + rt.now)
for i = 1, 10 do
	seen:SetAsync(tostring(50000 + i), fresh * 2 + 1)
end
rt:run(61)
req(master, "getState")
rt:run(1)
local count = 0
for _, m in req(master, "getState").profile.guild.members do
	if m.userId ~= master.UserId and m.publicProfile.online then
		count += 1
	end
end
assert(count == 10, "別のロビーにいる人（新しいオンラインの印）はオンライン")
service.GetRequestBudgetForRequestType = function()
	return 0
end
rt:run(700)
local expired = 0
for _, m in req(master, "getState").profile.guild.members do
	if m.userId ~= master.UserId and m.publicProfile.online then
		expired += 1
	end
end
assert(expired == 0, "読取予算不足でもキャッシュのオンライン表示は時刻で失効する")
service.GetRequestBudgetForRequestType = function()
	return 100
end
local failedReads = 0
service.GetOrderedDataStore = function(self, name, ...)
	if name == "GuildSeen_v1_FailureProbe" then
		return {
			GetSortedAsync = function()
				failedReads += 1
				error("simulated sorted read failure")
			end,
		}
	end
	return getOrdered(self, name, ...)
end
local presence = rt.requireInstance(rt.game.ServerScriptService.Common.GuildPresence)
for _ = 1, 10 do
	presence.rows("FailureProbe")
	rt:run(0.1)
end
assert(failedReads == 1, "初回読取の障害でも問い合わせを連発しない")
rt:run(61)
presence.rows("FailureProbe")
rt:run(0.1)
assert(failedReads == 2, "待ち時間を過ぎたら読取を再試行できる")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS ギルドの一覧の公開項目：他人の保存を読まない・作者不在でも本文・在席と最後のログイン")
