--!strict
-- 11/28（#439）：城が取られたら、新しい城主以外の人と兵士はスタート地点へ戻る。新しい城主の人と兵士は残る。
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
local winner = rt:addPlayer("Winner")
rt.workspace:SetAttribute("PrivateDebugTeam", "TEST_B")
local loser = rt:addPlayer("Loser")
rt.workspace:SetAttribute("PrivateDebugTeam", nil)
rt:run(14)
local combat = rt.requireInstance(server.Common.CombatService)
local geometry = rt.requireInstance(shared.MapGeometry)
local map, built = match.getMap()
local x, z = geometry.cellCenter(built.dims, map.symbol.x, map.symbol.y)
assert(combat.entityOf(winner).guildId ~= combat.entityOf(loser).guildId, "別の陣営")
local function place(model, dx, dz)
	model:PivotTo(R.CFrame.new(x + dx, 5, z + dz))
end
local function soldier(name, guildId, dx)
	local model = rt.services.Players:CreateHumanoidModelFromDescription(R.Instance.new("HumanoidDescription"), R.Enum.HumanoidRigType.R15)
	model.Name, model.Parent = name, rt.workspace
	place(model, dx, 0)
	combat.register(model, { name = name, job = "warrior", guildId = guildId, actives = {}, passives = {} })
	return model
end
local function inStart(model): boolean
	local p = model:GetPivot().Position
	return geometry.isStartArea(built.dims, p.X, p.Z)
end
combat.graceMovement(winner.Character, 60)
combat.graceMovement(loser.Character, 60)
place(winner.Character, 4, 4)
place(loser.Character, -4, 4)
local ownSoldier = soldier("WinnerSoldier", combat.entityOf(winner).guildId, 6)
local oldSoldier = soldier("OldOwnerSoldier", match.getOwner() or "tmp_B", -6)
local otherSoldier = soldier("OtherSoldier", combat.entityOf(loser).guildId, -2)
assert(not inStart(oldSoldier) and not inStart(loser.Character), "最初は全員が象徴の部屋")
assert(match.hitSymbolForTest(winner, 100000), "Winnerが城を取る")
assert(match.getOwner() == combat.entityOf(winner).guildId, "Winnerの陣営が城主")
assert(inStart(loser.Character), "城主以外の人はスタート地点へ")
assert(inStart(oldSoldier) and inStart(otherSoldier), "城主以外の兵士もスタート地点へ（#439）")
assert(not inStart(winner.Character) and not inStart(ownSoldier), "新しい城主の人と兵士は残る")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 城を取られたら新しい城主以外の人と兵士がスタート地点へ戻る（#439）")
