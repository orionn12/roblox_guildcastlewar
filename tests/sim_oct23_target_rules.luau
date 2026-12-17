--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local weapons = rt.requireInstance(shared.Data.Weapons)
local rules = rt.requireInstance(shared.SkillRules)
local V, C = R.Vector3.new, R.CFrame.new
local base, dir = V(0, 4, -100), V(0, 0, -1)
local symbol, symbolDamage = nil, 0
combat.start({
	canFight = function()
		return true
	end,
	symbolAttackable = function()
		return symbol ~= nil
	end,
	symbolPosition = function()
		return symbol
	end,
	onSymbolHit = function(_, n)
		symbolDamage += n
	end,
	onDeath = function() end,
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local function entity(name, guild, pos)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	p.Character:PivotTo(C(pos))
	return combat.register(p.Character, { player = p, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true })
end
local caster = entity("Caster", "A", base)
local foe = entity("Target", "B", base + dir * 10)
local other = entity("Other", "B", base + V(200, 0, 0))
local ally = entity("Ally", "A", base + V(200, 0, 0))
local function reset(id)
	combat.clearAll()
	symbol = nil
	for _, e in { caster, foe, other, ally } do
		e.statuses, e.passives, e.cooldowns = {}, {}, {}
		e.gcdUntil, e.stealthUntil, e.casting, e.poison = 0, 0, nil, nil
		e.alive, e.protected = true, false
		e.humanoid.MaxHealth, e.humanoid.Health = 5000, 5000
		e.moveGraceUntil = rt.workspace:GetServerTimeNow() + 1000
		e.model:SetAttribute("Stealthed", false)
	end
	caster.root.CFrame = C(base)
	foe.root.CFrame = C(base + dir * 10)
	other.root.CFrame = C(base + V(200, 0, 0))
	ally.root.CFrame = C(base + V(200, 0, 0))
	caster.actives = { id }
end
local function use(id, wait)
	reset(id)
	assert(combat.useSkill(caster, 1, dir), id)
	rt:run(wait or weapons.byId[id].castTime + 0.2)
end
assert(rules.angle(15) == 50 and rules.angle(16) == 30 and rules.angle(15, true) == 25 and rules.angle(100, true) == 15, "unified selection angles")
for _, id in { "sword_bash", "staff_fireball" } do
	reset(id)
	foe.root.CFrame = C(base + dir * 200)
	local first = #rt:remoteFired("Fx")
	assert(not combat.useSkill(caster, 1, dir), "no target rejects")
	local swung = false
	for i, ev in rt:remoteFired("Fx") do
		if i > first and ev.args[1].t == "skill" then
			assert(id == "sword_bash", "rejected magic does not display a successful spell release")
			swung = true
		end
	end
	assert(not swung, "rejected casts never emit release effects, including melee")
end
for _, w in weapons.list do
	assert(rules.mode(w) ~= "legacy", w.id .. " classified")
	if rules.needsTarget(w) then
		reset(w.id)
		foe.root.CFrame = C(base + dir * 200)
		local effectsBefore = #rt:remoteFired("Fx")
		local ok, why = combat.useSkill(caster, 1, dir)
		assert(not ok and why == "skill.noTarget" and not caster.cooldowns[1], w.id .. " rejects without CT")
		assert(#rt:remoteFired("Fx") == effectsBefore, w.id .. " rejected target emits no effects")
	end
end
reset("staff_fireball")
foe.root.CFrame = C(base + dir * 61)
assert(not combat.useSkill(caster, 1, dir), "selection range capped at 60")
reset("prayer_quick")
assert(not combat.useSkill(caster, 1, dir), "self is not an ally target")
ally.root.CFrame = C(base + dir * 55)
ally.humanoid.Health = 20
assert(combat.useSkill(caster, 1, dir))
rt:run(1)
assert(ally.humanoid.Health > 20, "selected ally is healed")
reset("stealth_pin")
-- #349：足止めのない敵も指定できるが、発動の時点で条件を満たさなければ不発（CT に入る）
assert(combat.useSkill(caster, 1, dir), "pin can select an uncontrolled target")
rt:run(0.4)
assert(not foe.statuses.stun, "pin fizzles on an uncontrolled target")
assert((caster.cooldowns[1] or 0) > rt.workspace:GetServerTimeNow(), "fizzled pin still enters cooldown")
reset("stealth_pin")
foe.statuses.root = { endsAt = rt.workspace:GetServerTimeNow() + 20, immuneUntil = 0 }
assert(combat.useSkill(caster, 1, dir))
rt:run(0.4)
assert(foe.statuses.stun, "pin stuns controlled target")
reset("stealth_silence")
assert(not combat.useSkill(caster, 1, dir), "word bind requires casting")
foe.casting = { token = 999, slot = 1, endsAt = rt.workspace:GetServerTimeNow() + 20 }
assert(combat.useSkill(caster, 1, dir))
rt:run(1)
assert(foe.statuses.silence and not foe.casting, "word bind interrupts and silences")
reset("staff_drain")
assert(combat.useSkill(caster, 1, dir))
other.root.CFrame = C(base + dir * 5)
rt:run(weapons.byId.staff_drain.castTime + 0.2)
assert(foe.humanoid.Health < 5000 and other.humanoid.Health == 5000, "direct effects ignore intervening characters")
reset("staff_drain")
assert(combat.useSkill(caster, 1, dir))
foe.root.CFrame = C(base + dir * 101)
rt:run(0.1)
foe.root.CFrame = C(base + dir * 10)
rt:run(2)
assert(foe.humanoid.Health == 5000 and caster.cooldowns[1] > rt.workspace:GetServerTimeNow(), "leaving reach during cast fizzles permanently with CT")
reset("staff_fireball")
local offset = #rt:remoteFired("Fx")
assert(combat.useSkill(caster, 1, dir))
foe.root.CFrame = C(base + V(12, 0, -20))
rt:run(weapons.byId.staff_fireball.castTime + 0.03)
local projectile
for i, ev in rt:remoteFired("Fx") do
	if i > offset and ev.args[1].t == "proj" then
		projectile = ev.args[1]
	end
end
assert(projectile and projectile.dir.X > 0.4, "projectile aims at release-time target position")
foe.root.CFrame = C(base + V(-15, 0, -20))
rt:run(1)
assert(foe.humanoid.Health == 5000, "projectile does not home after release")
reset("staff_drain")
foe.stealthUntil = math.huge
assert(not combat.useSkill(caster, 1, dir), "concealed enemies excluded")
caster.passives = { "bow_p4" }
assert(combat.useSkill(caster, 1, dir), "true sight can select concealed enemies")
rt:run(2)
reset("staff_drain")
foe.root.CFrame = C(base + V(200, 0, 0))
symbol = base + dir * 20
symbolDamage = 0
assert(combat.useSkill(caster, 1, dir))
rt:run(2)
assert(symbolDamage > 0, "symbol selectable")
for _, id in { "sword_flash", "sword_rush" } do
	reset(id)
	foe.root.CFrame = C(base + V(200, 0, 0))
	symbol, symbolDamage = base + dir * 10, 0
	assert(combat.useSkill(caster, 1, dir), "symbol movement accepted")
	rt:run(weapons.byId[id].castTime + 0.3)
	assert(symbolDamage > 0 and (caster.root.CFrame.Position - base).Magnitude > 0.1, "movement attacks move and hit when targeting the symbol")
end
use("sword_spin", 1)
assert((caster.root.CFrame.Position - base).Magnitude <= 35.01 and foe.humanoid.Health < 5000, "whirlwind hits its travel path")
reset("scripture_light")
-- 12/1（#456）：光のフィールドは自分を中心にした半径40の円（前は画面内65）
foe.root.CFrame = C(base + dir * 39)
foe.stealthUntil = math.huge
assert(combat.useSkill(caster, 1, dir))
rt:run(2.2)
assert(foe.humanoid.Health == 4995 and foe.statuses.blind and foe.stealthUntil == 0, "light reaches 40, reveals, damages, blinds")
reset("scripture_light")
foe.passives = { "bow_p4" }
assert(combat.useSkill(caster, 1, dir))
rt:run(2.2)
assert(not foe.statuses.blind, "hunter eye prevents light blindness")
reset("stealth_world")
assert(combat.useSkill(caster, 1, dir))
rt:run(2.2)
assert(
	foe.statuses.darkness and caster.model:GetAttribute("DarkFieldUntil") ~= 0 and foe.statuses.darkness.endsAt > rt.workspace:GetServerTimeNow(),
	"dark field is active"
)
foe.actives = { "scripture_light" }
assert(combat.useSkill(foe, 1, -dir))
rt:run(2.2)
assert(caster.model:GetAttribute("DarkFieldUntil") == 0 and not foe.statuses.darkness, "later light cancels dark field and allied darkness")
reset("staff_drain")
assert(combat.useSkill(caster, 1, dir))
local castle = R.Instance.new("Folder")
castle.Name, castle.Parent = "Castle", rt.workspace
local walls = R.Instance.new("Folder")
walls.Name, walls.Parent = "Walls", castle
local wall = R.Instance.new("Part")
wall.Anchored, wall.Size, wall.CFrame, wall.Parent = true, V(20, 12, 1), C(base + dir * 5), walls
combat.refreshWallParams()
rt:run(0.1)
wall:Destroy()
combat.refreshWallParams()
rt:run(2)
assert(
	foe.humanoid.Health == 5000 and caster.cooldowns[1] > rt.workspace:GetServerTimeNow(),
	"wall appearing during direct cast fizzles even after it disappears"
)
castle:Destroy()
reset("staff_fireball")
assert(combat.useSkill(caster, 1, dir))
other.root.CFrame = C(base + dir * 5)
rt:run(2)
assert(other.humanoid.Health < 5000 and foe.humanoid.Health == 5000, "intervening enemy intercepts projectile")
reset("sword_cross")
foe.root.CFrame = C(base + dir * 50)
other.root.CFrame = C(base + V(28, 0, -50))
caster.cooldowns[1] = rt.workspace:GetServerTimeNow() - 12
assert(combat.useSkill(caster, 1, dir))
rt:run(0.3)
assert(foe.humanoid.Health == 4950 and other.humanoid.Health == 5000, "charged cutter stretches its fan forward without damaging rectangle corners")
reset("sword_cross")
foe.root.CFrame = C(base + dir * 26)
assert(not combat.useSkill(caster, 1, dir), "uncharged cutter can only select within 25")
reset("staff_wind")
assert(combat.useSkill(caster, 1, dir))
foe.root.CFrame = C(base + dir * 100)
other.root.CFrame = C(base + dir * 8)
rt:run(1)
assert(other.humanoid.Health < 5000 and foe.humanoid.Health == 5000, "frontal area still fires along locked direction and hits reachable enemies")
reset("stealth_bind")
assert(combat.useSkill(caster, 1, dir))
rt:run(0.7)
foe.root.CFrame = C(base + dir * 61)
rt:run(0.1)
assert(not caster.model:GetAttribute("ShadowActive") and not foe.statuses.root, "bind breaks immediately beyond 60")
reset("staff_fireball")
offset = #rt:remoteFired("Fx")
assert(combat.useSkill(caster, 1, dir))
foe.root.CFrame = C(base + V(10, 0, -20))
foe.humanoid.Health = 0
rt:run(0.03)
foe.root.CFrame = C(base + V(-10, 0, -20))
rt:run(weapons.byId.staff_fireball.castTime + 0.1)
projectile = nil
for i, ev in rt:remoteFired("Fx") do
	if i > offset and ev.args[1].t == "proj" then
		projectile = ev.args[1]
	end
end
assert(projectile and projectile.dir.X > 0.4, "dead projectile target retains its death position")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS Oct23 targeting: all 51 categories; no target/no CT; ranges, conditional targets, locks, projectiles, symbol, whirlwind, light/dark")
