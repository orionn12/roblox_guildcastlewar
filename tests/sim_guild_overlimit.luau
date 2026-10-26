--!strict
-- 旧版のデータで「所属＋申請中」がギルド上限（3）を超えている場合の整理（設計書 16.9 C-32・14.2 #37）。
--  ・申請が多すぎる：新しい申請から取り消し、ギルド側の申請一覧からも消す
--  ・上限を超えて承認された：受け取れないギルドからは抜け、ギルド側に幽霊メンバーを残さない
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "guild-overlimit-test" })
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local p = rt:addPlayer("Old")
rt:run(2)
local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local players = rt.requireInstance(common:FindFirstChild("PlayerStore"))
local function req(action: string, payload: any?)
	rt:run(0.3)
	return rt:invokeServer("LobbyRequest", p, action, payload)
end
local uid = tostring(p.UserId)
local function seed(id: string, member: boolean)
	rt.stores.data.Guilds_v1["g_" .. id] = {
		id = id,
		name = id,
		ownerId = 999,
		colorIndex = 1,
		members = if member then { [uid] = p.Name, ["999"] = "Master" } else { ["999"] = "Master" },
		memberCount = if member then 2 else 1,
		pending = if member then {} else { [uid] = { name = p.Name, at = rt.baseTime } },
		xp = 0,
		stats = { matches = 0, wins = 0, captures = 0, points = 0 },
		createdAt = rt.baseTime,
	}
end
local function guild(id: string): any
	return rt.stores.data.Guilds_v1["g_" .. id]
end

-- 1) 所属2＋申請中2（合計4）→ 新しい申請（後ろ）を1つ取り消す
seed("OWN_A", true)
seed("OWN_B", true)
seed("REQ_A", false)
seed("REQ_B", false)
players.update(p, function(d)
	d.guildIds, d.guildId = { "OWN_A", "OWN_B" }, "OWN_A"
	d.pendingGuilds, d.pendingGuild = { "REQ_A", "REQ_B" }, "REQ_A"
end)
req("getState")
local d = players.get(p)
assert(#d.guildIds == 2 and #d.pendingGuilds == 1 and d.pendingGuilds[1] == "REQ_A", "the newest extra request is cancelled")
assert(guild("REQ_B").pending[uid] == nil, "the guild's request list is cleaned too")
assert(guild("REQ_A").pending[uid] ~= nil, "the request within the limit is kept")

-- 2) 所属3つのところに、4つ目が承認された → そのギルドから抜ける
seed("OWN_C", true)
seed("LATE_1", true) -- 承認済み（ギルド側はメンバー）
players.update(p, function(d2)
	d2.guildIds, d2.guildId = { "OWN_A", "OWN_B", "OWN_C" }, "OWN_A"
	d2.pendingGuilds, d2.pendingGuild = { "LATE_1" }, "LATE_1"
end)
req("getState")
d = players.get(p)
assert(#d.guildIds == 3 and not table.find(d.guildIds, "LATE_1"), "a 4th approval is not added")
assert(#d.pendingGuilds == 0, "the over-limit approval is cleared from the player")
assert(guild("LATE_1").members[uid] == nil, "no ghost member is left in the 4th guild")
assert(guild("OWN_A").members[uid] ~= nil and guild("OWN_C").members[uid] ~= nil, "existing memberships are kept")

-- 3) ふつうのデータ（所属1＋申請中1）は変わらない
players.update(p, function(d3)
	d3.guildIds, d3.guildId = { "OWN_A" }, "OWN_A"
	d3.pendingGuilds, d3.pendingGuild = { "REQ_A" }, "REQ_A"
end)
req("getState")
d = players.get(p)
assert(#d.guildIds == 1 and #d.pendingGuilds == 1, "data within the limit is unchanged")

-- 4) ギルド自体の定員はレベルによらず50人。49人→50人は承認、51人目は拒否。
local guildStore = rt.requireInstance(common:FindFirstChild("GuildStore"))
seed("CAP", false)
local capped = guild("CAP")
for i = 1, 48 do
	capped.members[tostring(2000 + i)] = "Member" .. i
end
capped.memberCount = 49
assert(guildStore.requestJoin("CAP", 5000, "LastSlot"))
assert(guildStore.decide("CAP", 999, 5000, true), "the 50th member is accepted")
assert(guild("CAP").memberCount == 50, "the saved member count reaches 50")
assert(guildStore.requestJoin("CAP", 5001, "Overflow"))
local accepted, why = guildStore.decide("CAP", 999, 5001, true)
assert(not accepted and why == "guild.full", "the 51st approval is refused")
assert(guild("CAP").members["5001"] == nil and guild("CAP").memberCount == 50, "a refused approval does not add a member")

-- 5) 会社Q-8：旧テストデータはマスターを残して50人へ整理。新しい加入は止める。
seed("LEGACY_CAP", false)
local legacy = guild("LEGACY_CAP")
legacy.xp = 10 ^ 9
for i = 1, 50 do
	legacy.members[tostring(4000 + i)] = "Legacy" .. i
end
legacy.memberCount = 51
local existing = guildStore.get("LEGACY_CAP")
assert(
	existing.memberCount == 50 and existing.members["999"] ~= nil and existing.members["4050"] == nil,
	"legacy test guild is trimmed to 50 with its master retained"
)
local joined, reason = guildStore.join("LEGACY_CAP", 5000, "NewMember")
assert(not joined and reason == "guild.full", "a high-level legacy guild cannot grow past 50")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 所属上限を超えた古いデータの整理のテスト OK")
