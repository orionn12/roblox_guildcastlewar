--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local rules = rt.requireInstance(rep.Shared.DefenderRules)
assert(rules.count(rules.GuildId, { a = 2, b = 70 }) == 70, "守備兵に人数上限なし")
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
rt:runServerScript("Battle")
local player = rt:addPlayer("DefenderTester")
rt:run(15)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
assert(match.getOwner() == rules.GuildId, "開始時の城主は守備兵団")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(rt.workspace:GetAttribute("DefenderCount") == 1, "1人の相手に守備兵1体")
local guard = nil
for _, e in combat.allEntities() do
	if e.guildId == rules.GuildId then
		guard = e
	end
end
assert(guard and guard.model:GetAttribute("CombatStrength") == 0.7, "通常の守備兵は7割")
assert(guard.model:FindFirstChild("GuardHelmet"), "顔を覆う兜を装備")
local lo = rt.requireInstance(rep.Shared.Loadout)
assert(guard.stats.maxHp == math.floor(lo.computeStats(guard.passives).maxHp * 0.7), "最大HPへ倍率を適用")
local p2 = rt:addPlayer("EnemyTester")
rt:run(1)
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
