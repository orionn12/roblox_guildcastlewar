--!strict
-- 部屋の角・壁の外・攻撃履歴と退室を、実際の試合ループで確認する。
local R = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared, server = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService
rt.requireInstance(shared.Net).setup()
local config = rt.requireInstance(shared.Config)
config.Symbol.InvulnerableSeconds = 0
local match = rt.requireInstance(server.Battle.MatchService)
match.start()
local a, b = rt:addPlayer("LastAttacker"), rt:addPlayer("Nearest")
rt.workspace:SetAttribute("PrivateDebugTeam", "TEST_B")
local b2, b3 = rt:addPlayer("CrowdB2"), rt:addPlayer("CrowdB3")
rt.workspace:SetAttribute("PrivateDebugTeam", nil)
rt:run(14)
local combat = rt.requireInstance(server.Common.CombatService)
assert(
	combat.entityOf(b).guildId == combat.entityOf(b2).guildId
		and combat.entityOf(b).guildId == combat.entityOf(b3).guildId
		and combat.entityOf(a).guildId ~= combat.entityOf(b).guildId,
	"大人数チーム（3人）と単独チーム（1人）を構成"
)
local map, built = match.getMap()
local geometry = rt.requireInstance(shared.MapGeometry)
local x, z = geometry.cellCenter(built.dims, map.symbol.x, map.symbol.y)
local function move(p, dx, dz)
	combat.graceMovement(p.Character, 60)
	p.Character:PivotTo(R.CFrame.new(x + dx, 5, z + dz))
end
move(a, 18, 18)
move(b, 0, 60)
move(b2, 0, 60)
move(b3, 0, 60)
assert((a.Character.HumanoidRootPart.CFrame.Position - built.symbolPosition).Magnitude > 15, "旧半径の外の部屋の角")
local before = match.symbolHpForTest()
rt:run(1)
assert(before - match.symbolHpForTest() >= 18, "部屋の角でも削れる")
assert(combat.entityOf(a).contribution.symbolDamage == 0, "削りを直接攻撃の貢献にしない")
local attacker = combat.entityOf(a)
attacker.stealthUntil = rt.workspace:GetServerTimeNow() + 10
before = match.symbolHpForTest()
rt:run(1)
assert(match.symbolHpForTest() == before, "Stealth occupants cannot erode the symbol")
attacker.stealthUntil = 0
rt:run(1)
assert(match.symbolHpForTest() < before, "Erosion resumes after stealth")
move(a, 0, -21)
before = match.symbolHpForTest()
rt:run(1)
assert(match.symbolHpForTest() == before, "象徴に近くても壁の外では削れない")
assert(built.symbol.CanCollide and not built.symbol.CanQuery, "象徴は体を止め、弾の対象は手動判定")
assert(built.symbolPosition.Z < z - 5, "象徴を部屋の奥へ移して中央を空ける")
-- #358②：大人数（Bチーム3人）と1人（Aチーム1人）が象徴の部屋にいるとき、最後に直接攻撃した1人のチームが城主になる
move(a, 16, 12)
move(b, 0, -7)
move(b2, -4, -7)
move(b3, 4, -7)
assert(match.hitSymbolForTest(b, 50), "大人数側B1が先に直接攻撃")
assert(match.hitSymbolForTest(b2, 50), "大人数側B2が直接攻撃")
assert(match.hitSymbolForTest(b3, 50), "大人数側B3が直接攻撃")
assert(match.hitSymbolForTest(a, 1), "1人側Aが最後に直接攻撃の履歴を残す")
assert(match.setSymbolHpForTest(10))
rt:run(0.8)
assert(match.getOwner() == combat.entityOf(a).guildId, "大人数（3人）が近くても部屋内の最後の直接攻撃者（1人）が城主（#358②）")
-- 最後の直接攻撃者が退室したときは、部屋に残っている直前の直接攻撃者のチームが城主になる
assert(match.hitSymbolForTest(b, 100000), "いったんB陣営へ城主を交代")
assert(match.hitSymbolForTest(a, 100000), "A陣営へ城主を戻す（G-4でB陣営はスタート地点へ戻る）")
move(a, 0, 60)
move(b2, -4, -7) -- B2が再び象徴室に入る
assert(match.hitSymbolForTest(b2, 10), "在室するB2が先に直接攻撃")
-- Aは現城主なので象徴を殴れない。別陣営Cを1人追加して最後に殴らせたあと退室させる
rt.workspace:SetAttribute("PrivateDebugTeam", nil)
local c = rt:addPlayer("LeaverC")
rt:run(2)
combat.entityOf(c).guildId = "TEST_C"
match.ensureGuild("TEST_C", "Test Green", R.Color3.fromRGB(80, 190, 90))
move(b2, -4, -7)
move(c, 2, -7)
assert(match.hitSymbolForTest(c, 1), "Cが最後に直接攻撃")
move(c, 0, 60) -- 最後の直接攻撃者Cが象徴室から退室
assert(match.setSymbolHpForTest(10))
rt:run(0.8)
assert(match.getOwner() == combat.entityOf(b2).guildId, "最後の直接攻撃者が退室したら、在室中の直前の直接攻撃者が城主")
-- 全攻め手が退室したときは削れないことも確認する。
assert(match.hitSymbolForTest(a, 1), "攻め手Aの履歴")
move(a, 0, 60)
move(b, 0, 60)
move(b2, 0, 60)
move(b3, 0, 60)
move(c, 0, 60)
assert(match.setSymbolHpForTest(10))
rt:run(0.8)
assert(match.symbolHpForTest() == 10, "部屋に攻め手がいなければ削れない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 象徴室の範囲・一定の削り・履歴による城主・退室・貢献度除外")
