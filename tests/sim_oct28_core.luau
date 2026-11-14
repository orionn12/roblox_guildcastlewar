--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local rules = rt.requireInstance(rep.Shared.DefenderRules)
assert(rules.count(rules.GuildId, { a = 2, b = 70 }) == 20, "11/5決定：異常なチーム人数でも守備兵は最大20人")
assert(rules.count(rules.GuildId, { alliance = 20, temporary = 3 }) == 20, "同盟・臨時ギルドを含む最大チームに合わせる")
assert(rules.count("a", { a = 70 }) == 20, "人の城主だけのときも守備兵は最大20人")
assert(rules.count("a", { a = 2 }) == 2, "人の城主だけなら同人数で攻撃")
assert(rules.count("a", { a = 2, b = 1 }) == 0, "人どうしの戦いでは撤退")
local jobs = rt.requireInstance(rep.Shared.Data.Jobs)
assert(#jobs.starterChoices == 4 and jobs.byId.healer.special, "ヒーラーは初回に出ない")
local gacha = rt.requireInstance(rep.Shared.Gacha)
assert(#gacha.pool() == 91 and gacha.catalogEntry("job_healer").cost == 50, "ガチャ91品を維持、職は50ポイント")
local profile = rt.requireInstance(rep.Shared.SystemProfile)
local catalog = rt.requireInstance(rep.Shared.SystemCatalog)
local old = { version = 9, starterChosen = true, job = "warrior", items = {}, loadouts = {} }
local migrated = profile.migrate(old, catalog, {})
assert(migrated.specialJobs.healer and old.specialJobs == nil, "旧利用者の権利を元データを書き換えず保存")
local fresh = profile.migrate({ version = 9, job = "warrior", items = {}, loadouts = {}, healerAccessMigrated = true }, catalog, {})
assert(not fresh.specialJobs.healer, "新規利用者は解放が必要")
local builder = rt.requireInstance(rt.game.ServerScriptService.Battle.MapBuilder)
local gen = rt.requireInstance(rep.Shared.MapGen)
local built = builder.build(gen.generate(42))
local z = built.folder.Water.CanalWater.CFrame.Position.Z
for _, wall in built.folder.Walls:GetChildren() do
	if wall.Name == "Wall" and wall:GetAttribute("CanalAdjusted") then
		assert(wall.Size.X < wall.Size.Z, "水路と平行な壁は移動ではなく撤去")
	end
end
assert(z < 0, "水路を保持")
-- #347：水路に柱だけ・水につかった柱を残さない（外周の角の柱は残す）
for _, post in built.folder.Walls:GetChildren() do
	if post.Name == "Pillar" and not post:GetAttribute("OuterCorner") then
		local pz = post.CFrame.Position.Z
		assert(pz + post.Size.Z / 2 <= z - 3.5 or pz - post.Size.Z / 2 >= z + 3.5, "水路の中に柱がない")
	end
end
rt:runServerScript("Battle")
local player = rt:addPlayer("DefenderTester")
rt:run(15)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
assert(match.getOwner() == rules.GuildId, "開始時の城主は守備兵団")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(rt.workspace:GetAttribute("DefenderCount") == 1, "1人の相手に守備兵1体")
-- #358②・D-2（4.5）：同じギルドの2人なら守備兵2体、途中合流・離脱で即時増減し、20人を超えても守備兵は最大20体
rt.workspace:SetAttribute("PrivateDebugTeam", "TEST_A")
local sameGuild2 = rt:addPlayer("SameGuild2")
rt:run(1)
assert(sameGuild2:GetAttribute("GuildId") == player:GetAttribute("GuildId"), "同じギルドとして参戦")
assert(rt.workspace:GetAttribute("DefenderCount") == 2, "同じギルドの2人には守備兵2体（#358②）")
local extras = {}
for i = 3, 22 do
	table.insert(extras, rt:addPlayer("SameGuild" .. i))
end
rt:run(1)
assert(rt.workspace:GetAttribute("DefenderCount") == 20, "実戦ループでも守備兵は最大20体で頭打ち（D-2・4.5）")
for _, ex in extras do
	rt:removePlayer(ex)
end
rt:removePlayer(sameGuild2)
rt.workspace:SetAttribute("PrivateDebugTeam", nil)
rt:run(1)
assert(rt.workspace:GetAttribute("DefenderCount") == 1, "味方が抜けると守備兵も即座に同数（1体）へ減る")
local guard = nil
for _, e in combat.allEntities() do
	if e.guildId == rules.GuildId then
		guard = e
	end
end
assert(guard and guard.model:GetAttribute("CombatStrength") == 0.65, "通常の守備兵は65%（#352）")
assert(guard.model:FindFirstChild("GuardHelmet"), "顔を覆う兜を装備")
local lo = rt.requireInstance(rep.Shared.Loadout)
assert(guard.stats.maxHp == math.floor(lo.computeStats(guard.passives).maxHp * 0.65), "最大HPへ倍率を適用")
-- #350：城主以外のキャラが象徴のまわりにいると、人数に関係なく一定の速さで削れる
local config = rt.requireInstance(rep.Shared.Config)
local _, builtMap = match.getMap()
local function nearSymbol(p, dx)
	local c = p.Character
	c:PivotTo(CFrame.new(builtMap.symbolPosition + Vector3.new(dx, 0, 4)))
	combat.graceMovement(c, 10)
end
nearSymbol(player, 0)
local before = match.symbolHpForTest()
rt:run(2)
local eroded = before - match.symbolHpForTest()
assert(math.abs(eroded - config.Symbol.SiegePerSecond * 2) <= config.Symbol.SiegePerSecond * 0.6, `1人で一定の速さで削れる（{eroded}）`)
local p2 = rt:addPlayer("EnemyTester")
rt:run(1)
if p2.Character then
	nearSymbol(p2, 3)
	nearSymbol(player, 0)
	before = match.symbolHpForTest()
	rt:run(2)
	eroded = before - match.symbolHpForTest()
	assert(math.abs(eroded - config.Symbol.SiegePerSecond * 2) <= config.Symbol.SiegePerSecond * 0.6, `2人でも同じ速さ（{eroded}）`)
end
player.Character:PivotTo(CFrame.new(builtMap.symbolPosition + Vector3.new(0, 0, 200)))
assert(match.hitSymbolForTest(player, 100000), "占領を検査")
rt:run(1)
assert(rt.workspace:GetAttribute("DefenderCount") == 0, "人の敵がいれば撤退")
rt:removePlayer(p2)
rt:run(9)
assert(rt.workspace:GetAttribute("DefenderCount") == 0, "10秒未満では戻らない")
rt:run(2)
assert(rt.workspace:GetAttribute("DefenderCount") == 1, "10秒後に戻る")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 守備兵団の人数・HP・撤退・復帰、ヒーラー移行と交換、水路壁の撤去")
