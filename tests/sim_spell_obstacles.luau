--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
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
	isOwnerGuild = function(gid)
		return gid == "blue"
	end,
	guildIndex = function(gid)
		return if gid == "red" then 1 else 2
	end,
})
local a, b = rt:addPlayer("Caster"), rt:addPlayer("Enemy")
for _, player in { a, b } do
	player:LoadCharacterAsync()
end
local V, CF = roblox.Vector3.new, roblox.CFrame.new
combat.register(a.Character, { player = a, name = "A", guildId = "red", actives = { "staff_fireball", "staff_ice" }, passives = {} })
combat.register(b.Character, { player = b, name = "B", guildId = "blue", actives = {}, passives = {} })
local attacker, target = combat.entityOf(a), combat.entityOf(b)
local castle = roblox.Instance.new("Folder")
castle.Name, castle.Parent = "Castle", rt.workspace
local walls = roblox.Instance.new("Folder")
walls.Name, walls.Parent = "Walls", castle
local wall = roblox.Instance.new("Part")
wall.Size, wall.CFrame, wall.Anchored, wall.Parent = V(20, 10, 0.5), CF(0, 5, -1.5), true, walls
combat.refreshWallParams()
local function reset()
	rt:run(3)
	-- 前の段階の火傷（30%）が残って次の段階のダメージに混ざらないよう、技の状態を消す（2026-10-28 Claude）
	combat.clearAll()
	combat.graceMovement(a.Character, 10)
	combat.graceMovement(b.Character, 10)
	attacker.root.CFrame, target.root.CFrame = CF(0, 3, 0), CF(0, 3, -5)
	attacker.root.Position, target.root.Position = V(0, 3, 0), V(0, 3, -5)
	attacker.protected, target.protected = false, false
	attacker.cooldowns, attacker.gcdUntil = {}, 0
	target.humanoid.Health = target.humanoid.MaxHealth
end
reset()
assert(not combat.useSkill(attacker, 1, V(0, 0, -1)), "wall blocks target selection")
rt:run(2)
assert(target.humanoid.Health == target.humanoid.MaxHealth, "Wall touching projectile cannot spawn beyond the wall")
-- Pick an actual area spell rather than assuming a particular staff weapon kind.
local weapons = rt.requireInstance(shared.Data.Weapons)
for _, weapon in weapons.list do
	if weapon.kind == "ground" and weapon.damage > 0 and not weapon.meteorCount then
		attacker.actives[2] = weapon.id
		break
	end
end
reset()
assert(combat.useSkill(attacker, 2, V(0, 0, -1), target.root.Position))
rt:run(10)
assert(target.humanoid.Health == target.humanoid.MaxHealth, "Area center and splash cannot cross a wall")
wall:Destroy()
combat.refreshWallParams()
reset()
target.root.CFrame = CF(0, 3, -8)
assert(combat.useSkill(attacker, 1, V(0, 0, -1)))
target.root.CFrame = CF(8, 3, 0)
rt:fireServer("UseSkill", a, 1, { dir = V(1, 0, 0), updateAim = true })
rt:run(2)
assert(target.humanoid.Health < target.humanoid.MaxHealth, "Projectile releases toward the updated casting direction")
-- A nearby owner-team enemy is preferred within the aiming cone, and fireball
-- deals one splash hit to each enemy rather than direct damage plus explosion.
reset()
attacker.cooldowns[1] = rt.workspace:GetServerTimeNow() - 0.5
local partialHp = target.humanoid.Health
assert(combat.useSkill(attacker, 1, V(0, 0, -1)))
rt:run(2)
assert(partialHp - target.humanoid.Health == weapons.byId.staff_fireball.damage, "MCT10%の小さい爆発でも直撃相手に1回当たる")
reset()
target.root.CFrame = CF(1, 3, -15)
local nearby = rt:addPlayer("Nearby")
nearby:LoadCharacterAsync()
nearby.Character:PivotTo(CF(-2, 3, -15))
local extra = combat.register(nearby.Character, { player = nearby, name = "Nearby", guildId = "green", actives = {}, passives = {}, noProtection = true })
extra.root.Position = V(-2, 3, -15)
combat.graceMovement(nearby.Character, 10)
extra.protected = false
local firstHp, secondHp = target.humanoid.Health, extra.humanoid.Health
attacker.cooldowns[1] = rt.workspace:GetServerTimeNow() - weapons.byId.staff_fireball.mct
assert(combat.useSkill(attacker, 1, V(0, 0, -1)), "Explosive projectile begins")
rt:run(2)
assert(firstHp - target.humanoid.Health == weapons.byId.staff_fireball.damage, "Direct impact victim receives exactly one area hit")
assert(secondHp - extra.humanoid.Health == weapons.byId.staff_fireball.damage, "Nearby enemy receives splash damage")
local projectile
for _, event in rt:remoteFired("Fx") do
	if event.args[1].t == "proj" then
		projectile = event.args[1]
	end
end
assert(projectile and projectile.dir.X > 0.05, "smallest angular offset selected without owner priority")
-- Both tiny and large pointer offsets select the same placement distance.
reset()
attacker.actives[2] = "gstaff_quake"
assert(combat.useSkill(attacker, 2, V(1, 0, 0), V(2, 3, 0)), "Near pointer starts ground spell")
local preview
for _, event in rt:remoteFired("Fx") do
	if event.args[1].t == "cast" then
		preview = event.args[1]
	end
end
assert(preview and math.abs(preview.pos.X - weapons.byId.gstaff_quake.range) < 0.01, "Near pointer uses fixed-distance preview")
rt:fireServer("UseSkill", a, 2, { dir = V(0, 0, -1), updateAim = true })
rt:run(weapons.byId.gstaff_quake.castTime + 0.1)
-- 2026-10-20 会社：地面を指定する技は、詠唱を始めた瞬間の位置で発動する（詠唱中に照準を動かしても変えない）
local movingPreview, burst
for _, event in rt:remoteFired("Fx") do
	if event.args[1].t == "castAim" then
		movingPreview = event.args[1]
	end
	if event.args[1].t == "companyArea" and event.args[1].kind == "quake" then
		burst = event.args[1]
	end
end
assert(not movingPreview, "地面指定の技は詠唱中に予告の位置を動かさない")
assert(burst and (preview.pos - burst.pos).Magnitude < 0.01, "詠唱を始めた位置で発動する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS spell obstacles: wall contact, area occlusion, updated release direction, ground spells fixed at cast start")
