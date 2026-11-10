--!strict
-- 10/27：正規ギルドの所属メンバー・傭兵は同じ倍率、臨時ギルドは通常倍率。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "bonus-audit", privateServerId = "psid-bonus" })
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.DurationSeconds = 60
local common = rt.game.ServerScriptService.Common
local bridge = rt.requireInstance(common.MatchBridge)
local guilds = rt.requireInstance(common.GuildStore)
local ok, guild = guilds.create(1001, "Member", "報酬検査ギルド", 1)
assert(ok, "ギルド作成")
-- 版2以降の保存データには必ずお金がある（cd12ac9 から、欠けたデータは壊れたものとして読み込まない）
rt.stores.data.PlayerData_v1 =
	{ u_1001 = { version = 2, guildId = guild.id, guildIds = { guild.id }, starterChosen = true, items = {}, gold = { free = 0, paid = 0 } } }
bridge.setMatch("psid-bonus", {
	matchId = "bonus-audit",
	accessCode = "bonus",
	seed = 3,
	createdAt = os.time(),
	flags = { [guild.id] = { name = guild.name, color = { 200, 60, 60 }, open = true }, tmp_A = { name = "臨時", color = { 60, 110, 210 }, open = true } },
	members = { ["1001"] = guild.id, ["1002"] = guild.id, ["1003"] = "tmp_A" },
	mercenaries = { ["1002"] = true, ["1003"] = true },
})
rt:runServerScript("Battle")
rt:run(1)
local member, merc, temp = rt:addPlayer("Member"), rt:addPlayer("Mercenary"), rt:addPlayer("Temporary")
rt:run(14)
local combat = rt.requireInstance(common.CombatService)
local store = rt.requireInstance(common.PlayerStore)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
assert(member:GetAttribute("GuildId") == merc:GetAttribute("GuildId"), "同じ陣営で比較")
for _ = 1, 10 do
	for _, p in { member, merc, temp } do
		local c = combat.entityOf(p).contribution
		c.moved += 25
		c.damage += 100
	end
	rt:run(1)
end
assert(match.setRemaining(1), "試合終了")
rt:run(3)
for _, pair in { { member, false }, { merc, false }, { temp, false } } do
	local result = store.get(pair[1]).lastResult
	assert(result, "結果を保存")
	local found = false
	for _, line in result.moneyLines do
		if line.key == "money.guild" and line.amount > 0 then
			found = true
		end
	end
	assert(found == pair[2], pair[1].Name .. " ギルド倍率の資格が正しい")
end
local memberResult = store.get(member).lastResult
local mercResult = store.get(merc).lastResult
local tempResult = store.get(temp).lastResult
assert(
	memberResult.money == mercResult.money and memberResult.money == tempResult.money,
	"正規メンバー・傭兵・臨時はすべて1倍（#370）。永続ギルドの戦績区別は維持"
)
assert(
	rt.stores.data.Guilds_v1["g_" .. guild.id].stats.matches == 1
		and rt.stores.data.Guilds_v1["g_tmp_A"] == nil
		and rt.stores.data.GuildRanking_v1["tmp_A"] == nil,
	"正規ギルドの戦績・ランキングは記録され、臨時ギルドはGuilds_v1やランキングに残らない（#363⑦）"
)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS all affiliations get x1; only actual guild membership contributes persistent guild statistics")
