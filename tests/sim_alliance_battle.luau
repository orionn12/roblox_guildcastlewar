-- 同盟は1つのチームで戦い、試合の結果はそれぞれの主ギルドに入る（設計書 4.7・#92）
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "battle-alliance", privateServerId = "psid-ally" })
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local Config = rt.requireInstance(shared:FindFirstChild("Config"))
Config.LobbyPlaceId, Config.BattlePlaceId = 111, 222
Config.Match.DurationSeconds = 360
local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local MatchBridge = rt.requireInstance(common:FindFirstChild("MatchBridge"))
local GuildStore = rt.requireInstance(common:FindFirstChild("GuildStore"))
local okA, guildA = GuildStore.create(9001, "甲の長", "同盟甲団", 1)
local okB, guildB = GuildStore.create(9002, "乙の長", "同盟乙団", 2)
assert(okA and okB, "guilds created")
local idA, idB = (guildA :: any).id, (guildB :: any).id
local team = "al_testally"
-- 1001・1002 は rt:addPlayer の UserId（作った順）
local uidA, uidB = 1001, 1002
for _, pair in { { uidA, idA }, { uidB, idB } } do
	rt.stores.data.PlayerData_v1 = rt.stores.data.PlayerData_v1 or {}
	-- 版2以降の保存データには必ずお金がある（cd12ac9 から、欠けたデータは壊れたものとして読み込まない）
	rt.stores.data.PlayerData_v1["u_" .. pair[1]] =
		{ version = 2, guildId = pair[2], guildIds = { pair[2] }, starterChosen = true, items = {}, gold = { free = 0, paid = 0 } }
end
MatchBridge.setMatch("psid-ally", {
	matchId = "m-ally",
	accessCode = "code-ally",
	seed = 3,
	createdAt = os.time(),
	flags = { [team] = { name = "同盟甲団 / 同盟乙団", color = { 200, 60, 60 }, open = true } },
	members = { [tostring(uidA)] = team, [tostring(uidB)] = team },
	mercenaries = {},
})
rt:runServerScript("Battle")
rt:run(1)
local a, b = rt:addPlayer("AllyA"), rt:addPlayer("AllyB")
assert(a.UserId == uidA and b.UserId == uidB, `user ids ({a.UserId}, {b.UserId})`)
rt:run(20)
assert(a:GetAttribute("GuildId") == team and b:GetAttribute("GuildId") == team, "both allied guilds fight as one team")
local MatchService = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Battle"):FindFirstChild("MatchService"))
assert(MatchService.setRemaining(1), "end the match")
rt:run(8)
local snap = rt.stores.snapshot()
local guilds = snap.data["Guilds_v1"] or {}
local ga, gb = guilds["g_" .. idA], guilds["g_" .. idB]
assert(ga and ga.stats.matches == 1, `guild A records the match ({ga and ga.stats.matches})`)
assert(gb and gb.stats.matches == 1, `guild B records the match ({gb and gb.stats.matches})`)
assert(guilds["g_" .. team] == nil, "no guild record is created for the alliance team id")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 同盟は1つのチームで戦い、結果は各ギルドに入るテスト OK")
