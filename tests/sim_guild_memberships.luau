--!strict
-- 所属と加入申請を、保存サービスの障害で消さない。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "guild-membership-test" })
rt:mountProject("lobby.project.json")
local failedId = ""
local onRead = nil
local original = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = original(service, name)
	if name == "Guilds_v1" then
		local get = handle.GetAsync
		handle.GetAsync = function(store, key)
			if key == "g_" .. failedId then
				error("ギルド読み込み障害")
			end
			if onRead then
				onRead(key)
			end
			return get(store, key)
		end
	end
	return handle
end
rt:runServerScript("Lobby")
local p = rt:addPlayer("Applicant")
rt:run(2)
local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local players = rt.requireInstance(common:FindFirstChild("PlayerStore"))
local guilds = rt.requireInstance(common:FindFirstChild("GuildStore"))
local function req(action, payload)
	rt:run(0.3)
	return rt:invokeServer("LobbyRequest", p, action, payload)
end
local function seed(id, member)
	rt.stores.data.Guilds_v1["g_" .. id] = {
		id = id,
		name = id,
		ownerId = 999,
		colorIndex = 1,
		members = if member then { [tostring(p.UserId)] = p.Name, ["999"] = "Master" } else { ["999"] = "Master" },
		memberCount = if member then 2 else 1,
		pending = if member then {} else { [tostring(p.UserId)] = { name = p.Name, at = rt.baseTime } },
		xp = 0,
		stats = { matches = 0, wins = 0, captures = 0, points = 0 },
		createdAt = rt.baseTime,
	}
end
seed("OWN001", true)
seed("REQ001", false)
failedId = "OWN001"
players.update(p, function(d)
	d.guildIds, d.guildId = { "OWN001" }, "OWN001"
	d.pendingGuilds, d.pendingGuild = { "REQ001" }, "REQ001"
end)
failedId = "OWN001"
req("getState")
assert(players.get(p).guildId == "OWN001", "読み込み障害で主ギルドを消さない")
assert(#players.get(p).guildIds == 1, "読み込み障害で所属を消さない")
failedId = "REQ001"
req("getState")
assert(players.get(p).pendingGuild == "REQ001", "読み込み障害で加入申請を却下扱いしない")
failedId = ""
assert(guilds.decide("REQ001", 999, p.UserId, true), "申請を承認できる")
req("getState")
assert(#players.get(p).guildIds == 2, "復旧後に承認を所属へ反映する")
assert(#players.get(p).pendingGuilds == 0, "承認済みの申請を整理する")
-- 同期が保存サービスを待っている間に、別の操作が申請を変更した状況。
seed("WAIT01", true)
seed("WAIT02", false)
players.update(p, function(d)
	d.pendingGuilds, d.pendingGuild = { "WAIT01" }, "WAIT01"
end)
onRead = function(key)
	if key == "g_WAIT01" then
		onRead = nil
		players.update(p, function(d)
			d.pendingGuilds, d.pendingGuild = { "WAIT02" }, "WAIT02"
		end)
	end
end
req("getState")
assert(players.get(p).pendingGuild == "WAIT02", "古い同期結果で新しい申請を上書きしない")
players.update(p, function(d)
	d.pendingGuilds, d.pendingGuild = {}, ""
end)
assert(req("chooseStarter", "warrior").ok, "初期職を選べる")
local made3, third = guilds.create(999, "Master", "三つ目の所属先", 1)
local made4, fourth = guilds.create(999, "Master", "四つ目の所属先", 1)
assert(made3 and made4, "上限検証用の団を作成できる")
assert(req("joinGuild", third.id).ok, "三枠目への申請を送れる")
assert(not req("joinGuild", fourth.id).ok, "承認待ちを含めて四枠目の申請を拒否する")
assert(
	req("createGuild", { name = "申請を取り消して新設", color = 1 }).ok,
	"作成すると未承認の申請を取り消して最後の枠に作成する"
)
assert(#players.get(p).pendingGuilds == 0 and players.get(p).pendingGuild == "", "作成後は申請を空にする")
assert(not guilds.decide(third.id, 999, p.UserId, true), "取り消した申請を後から承認できない")
req("getState")
assert(#players.get(p).guildIds == 3, "承認後は三つの団に所属する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 複数ギルド：読み込み障害と復旧")
