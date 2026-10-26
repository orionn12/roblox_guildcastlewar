--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game:GetService("ReplicatedStorage")
rt.requireInstance(rep.Shared.Net).setup()
local combat = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.CombatService)
combat.start({
	canFight = function()
		return true
	end,
	symbolAttackable = function()
		return false
	end,
	symbolPosition = function()
		return nil
	end,
	onSymbolHit = function() end,
	onDeath = function() end,
	guildIndex = function(gid)
		return if gid == "a" then 1 else 2
	end,
})
local a, b, c = rt:addPlayer("Attacker"), rt:addPlayer("PathTarget"), rt:addPlayer("FanTarget")
for _, p in { a, b, c } do
	p:LoadCharacterAsync()
	combat.register(
		p.Character,
		{ player = p, name = p.Name, guildId = if p == a then "a" else "b", actives = if p == a then { "sword_rush", "sword_bash" } else {}, passives = {} }
	)
end
local attacker, pathTarget, fanTarget = combat.entityOf(a), combat.entityOf(b), combat.entityOf(c)
local V, CF = roblox.Vector3.new, roblox.CFrame.new
local function reset()
	for _, e in { attacker, pathTarget, fanTarget } do
		e.protected = false
		e.humanoid.Health = e.humanoid.MaxHealth
		combat.graceMovement(e.model, 10)
	end
	attacker.cooldowns = {}
	attacker.gcdUntil = 0
	attacker.root.CFrame = CF(0, 3, 0)
	pathTarget.root.CFrame = CF(0, 3, -10)
	fanTarget.root.CFrame = CF(4, 3, -17)
end
reset()
local hp1, hp2 = pathTarget.humanoid.Health, fanTarget.humanoid.Health
assert(combat.useSkill(attacker, 1, V(0, 0, -1)))
rt:run(0.1)
assert(attacker.root.CFrame.Position.Z == -7, "advance stops 3 studs in front of its target")
assert(hp1 - pathTarget.humanoid.Health == 30, "path target receives the revised advance damage once")
assert(hp2 == fanTarget.humanoid.Health, "single-target advance does not hit off-path foes")
reset()
attacker.actives = { "sword_spin" }
fanTarget.root.CFrame = CF(3, 3, -8)
hp1, hp2 = pathTarget.humanoid.Health, fanTarget.humanoid.Health
assert(combat.useSkill(attacker, 1, V(0, 0, -1)))
rt:run(0.1)
assert(hp1 - pathTarget.humanoid.Health == 50 and hp2 - fanTarget.humanoid.Health == 50, "whirlwind is an area attack hitting multiple foes once")
assert(attacker.cooldowns[1] - rt.workspace:GetServerTimeNow() > 14, "whirlwind uses its revised 15-second cooldown")
attacker.actives = { "sword_rush", "sword_bash" }
local castle = roblox.Instance.new("Folder")
castle.Name, castle.Parent = "Castle", rt.workspace
local walls = roblox.Instance.new("Folder")
walls.Name, walls.Parent = "Walls", castle
local wall = roblox.Instance.new("Part")
wall.Size, wall.CFrame, wall.Anchored, wall.Parent = V(20, 12, 1), CF(0, 6, -5), true, walls
combat.refreshWallParams()
rt:run(1)
reset()
hp1, hp2 = pathTarget.humanoid.Health, fanTarget.humanoid.Health
assert(not combat.useSkill(attacker, 1, V(0, 0, -1)), "wall blocks target selection")
rt:run(0.1)
assert(attacker.root.CFrame.Position.Z > -5, "dash stops before the wall")
assert(pathTarget.humanoid.Health == hp1 and fanTarget.humanoid.Health == hp2, "neither path nor sweep hits through walls")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS company advance: single target, correct destination and wall blocking")
