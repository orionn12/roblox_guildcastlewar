--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local rules = rt.requireInstance(rep.Shared.DefenderRules)
local corps = rt.requireInstance(rep.Shared.CorpsRules)
for humans = 0, 70 do
	assert(corps.missing(humans) == math.max(0, 5 - humans), "Human plus soldier target is five")
end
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
assert(rt.workspace:GetAttribute("DefenderCount") == 5, "城塞兵団は人0人なので兵5体")
-- #358②・D-2（4.5）：同じギルドの2人なら守備兵2体、途中合流・離脱で即時増減し、20人を超えても守備兵は最大20体
rt.workspace:SetAttribute("PrivateDebugTeam", "TEST_A")
local sameGuild2 = rt:addPlayer("SameGuild2")
rt:run(1)
assert(sameGuild2:GetAttribute("GuildId") == player:GetAttribute("GuildId"), "同じギルドとして参戦")
assert(rt.workspace:GetAttribute("DefenderCount") == 5, "別陣営の人の増加で城塞兵団の人数は変わらない")
local extras = {}
for i = 3, 22 do
	table.insert(extras, rt:addPlayer("SameGuild" .. i))
end
rt:run(1)
assert(rt.workspace:GetAttribute("DefenderCount") == 5, "人の人数と兵士の枠は分離する")
for _, ex in extras do
	rt:removePlayer(ex)
end
rt:removePlayer(sameGuild2)
rt.workspace:SetAttribute("PrivateDebugTeam", nil)
rt:run(1)
assert(rt.workspace:GetAttribute("DefenderCount") == 5, "別陣営の離脱で城塞兵団は減らない")
local guard = nil
for _, e in combat.allEntities() do
	if e.guildId == rules.GuildId then
		guard = e
	end
end
assert(guard and guard.model:GetAttribute("CombatStrength") == 0.7, "通常の守備兵は70%（#441）")
assert(guard.model:GetAttribute("CatalogArmor") and not guard.model:FindFirstChild("GuardHelmet"), "選定鎧だけ・旧鎧に戻さない（#438）")
local lo = rt.requireInstance(rep.Shared.Loadout)
assert(guard.stats.maxHp == math.floor(lo.computeStats(guard.passives).maxHp * 0.7), "最大HPへ倍率を適用")
-- #350：城主以外のキャラが象徴のまわりにいると、人数に関係なく一定の速さで削れる
local config = rt.requireInstance(rep.Shared.Config)
local _, builtMap = match.getMap()
local function nearSymbol(p, dx)
	local c = p.Character
	c:PivotTo(CFrame.new(builtMap.symbolPosition + Vector3.new(dx, 0, 4)))
	combat.graceMovement(c, 10)
	-- 11/30（#451）：守る兵士が集まって助け合うようになり、測る2秒の間に倒されることがある。
	-- ここで確かめるのは削りの速さなので、測る間は倒れないようにする。
	local h = c:FindFirstChildOfClass("Humanoid")
	if h then
		h.MaxHealth, h.Health = 1e6, 1e6
	end
end
nearSymbol(player, 0)
local before = match.symbolHpForTest()
local trace = {}
for i = 1, 10 do
	rt:run(0.2)
	local okc, c = pcall(function()
		return player.Character
	end)
	local h = okc and c and c:FindFirstChildOfClass("Humanoid")
	table.insert(
		trace,
		`{i} {okc and c and tostring(c:GetPivot().Position) or "キャラなし"} HP{h and math.floor(h.Health) or -1} 象徴{match.symbolHpForTest()} 城主{match.getOwner()}`
	)
end
local eroded = before - match.symbolHpForTest()
if math.abs(eroded - config.Symbol.SiegePerSecond * 2) > config.Symbol.SiegePerSecond * 0.6 then
	print("象徴の位置", builtMap.symbolPosition, "人の陣営", player:GetAttribute("GuildId"))
	for _, line in trace do
		print("記録", line)
	end
end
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
assert(rt.workspace:GetAttribute("DefenderCount") == 5, "人どうしの戦闘でも兵団は参加し続ける")
rt:removePlayer(p2)
rt:run(11)
assert(rt.workspace:GetAttribute("DefenderCount") == 5, "旧撤退・10秒復帰の処理は使用しない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 守備兵団の人数・HP・継続参加、ヒーラー移行と交換、水路壁の撤去")
