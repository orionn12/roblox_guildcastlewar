--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local map = rt.requireInstance(shared.MapGen).generate(42)
local built = rt.requireInstance(rt.game.ServerScriptService.Battle.MapBuilder).build(map)
local geometry = rt.requireInstance(shared.MapGeometry)
local x, z = geometry.cellCenter(built.dims, map.symbol.x, map.symbol.y)
local owner = "tmp_B"
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
match.getOwner = function()
	return owner
end
match.getPhase = function()
	return "running"
end
match.humanTeams = function()
	return { HUMAN = 1 }
end
rt.requireInstance(shared.Config).Match.SoldierTeamSize = 1
match.soldierTeams = function()
	return { { id = "tmp_B", name = "Fortress Garrison", color = R.Color3.fromRGB(60, 110, 210), humans = 0 } }
end
match.ensureGuild = function()
	return 1
end
match.decorate = function() end
match.getMap = function()
	return map, built
end
match.spawnCFrameFor = function()
	return if owner == "tmp_B" then R.CFrame.new(x, 3, z + 4) else R.CFrame.new(0, 3, 12)
end
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
combat.start({
	canFight = function()
		return false
	end,
	symbolAttackable = function()
		return false
	end,
	symbolPosition = function()
		return nil
	end,
	onSymbolHit = function() end,
	onDeath = function() end,
	guildIndex = function()
		return 1
	end,
})
rt.requireInstance(rt.game.ServerScriptService.Battle.BotService).start()
rt:run(1)
local function guard()
	for _, e in combat.allEntities() do
		if e.model:GetAttribute("Defender") and e.alive then
			return e
		end
	end
	return nil
end
local e = assert(guard())
local visited = {}
local inside = false
for _ = 1, 40 do
	rt:run(0.5)
	local pos = e.root.CFrame.Position
	visited[`{math.floor(pos.X / 8)}:{math.floor(pos.Z / 8)}`] = true
	local cx, cy = geometry.worldToCell(built.dims, pos.X, pos.Z)
	inside = inside or (cx == map.symbol.x and cy == map.symbol.y)
end
local count = 0
for _ in visited do
	count += 1
end
assert(inside and count >= 4, "守備兵は象徴室に入り、複数の地点を巡回して待機しない")
local human = rt:addPlayer("CornerIntruder")
human:LoadCharacterAsync()
human.Character:PivotTo(R.CFrame.new(x - 16, 3, z - 16))
local target = combat.register(human.Character, { player = human, name = human.Name, job = "warrior", guildId = "HUMAN", actives = {}, passives = {} })
rt:run(8)
assert((target.root.CFrame.Position - e.root.CFrame.Position).Magnitude < 16, "象徴室の端にいる人を発見して接近する")
combat.unregister(human.Character)
human.Character:Destroy()
owner = "HUMAN"
e.model:PivotTo(R.CFrame.new(0, 3, 12))
rt:run(0.5)
local reached = false
local previousCell = nil
local firstEntry = nil
for _ = 1, 160 do
	rt:run(0.5)
	local cx, cy = geometry.worldToCell(built.dims, e.root.CFrame.Position.X, e.root.CFrame.Position.Z)
	if cx == map.symbol.x and cy == map.symbol.y then
		reached = true
		firstEntry = previousCell
		break
	end
	if cx and cy then
		previousCell = `{cx}:{cy}`
	end
end
assert(reached, "城主交代後は出撃地点から象徴室へ攻め直す")
rt:run(0.5)
owner = "tmp_B"
rt:run(1)
owner = "HUMAN"
e.model:PivotTo(R.CFrame.new(0, 3, 12))
rt:run(0.5)
local secondEntry = nil
previousCell = nil
for _ = 1, 220 do
	rt:run(0.5)
	local cx, cy = geometry.worldToCell(built.dims, e.root.CFrame.Position.X, e.root.CFrame.Position.Z)
	if cx == map.symbol.x and cy == map.symbol.y then
		secondEntry = previousCell
		break
	end
	if cx and cy then
		previousCell = `{cx}:{cy}`
	end
end
assert(firstEntry and secondEntry and firstEntry ~= secondEntry, "再進軍では直前とは別の入口を使う")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 守備兵の室内巡回・隅の人の索敵・城主交代後の再進軍")
