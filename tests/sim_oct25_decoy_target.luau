--!strict
-- 新ターゲット方式でも囮の優先補正と、単体・弾・移動攻撃の命中を保持する。
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
rt.requireInstance(rep.Shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local weapons = rt.requireInstance(rep.Shared.Data.Weapons)
local V, C = R.Vector3.new, R.CFrame.new
local origin, dir = V(0, 4, -100), V(0, 0, -1)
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
	onSymbolHit = function(_, amount)
		symbolDamage += amount
	end,
	onDeath = function() end,
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local function create(name, guild)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	return combat.register(p.Character, { player = p, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true })
end
local owner, attacker = create("DecoyOwner", "A"), create("Attacker", "B")
for _, id in { "staff_fireball", "staff_drain", "gstaff_explosion", "sword_bash", "sword_flash", "sword_rush", "sword_spin", "bow_pierce" } do
	combat.clearAll()
	owner.root.CFrame = C(origin)
	attacker.root.CFrame = C(origin + V(40, 0, 0))
	owner.moveGraceUntil, attacker.moveGraceUntil = rt.workspace:GetServerTimeNow() + 100, rt.workspace:GetServerTimeNow() + 100
	combat.updateLoadout(owner, { "trap_decoy" }, {})
	owner.gcdUntil = 0
	assert(combat.useSkill(owner, 1, dir))
	rt:run(0.1)
	local part = rt.workspace.Placeables:GetChildren()[1]
	assert(
		part and part:GetAttribute("Activations") == nil and part:GetAttribute("MaxHp") == owner.humanoid.MaxHealth * 0.5,
		"囮は罠から独立しHP半分"
	)
	owner.root.CFrame = C(origin + V(2, 0, -25))
	attacker.root.CFrame = C(origin + V(2, 0, -5))
	combat.updateLoadout(attacker, { id }, {})
	attacker.gcdUntil = 0
	local hp = part:GetAttribute("Hp")
	assert(combat.useSkill(attacker, 1, dir), id .. " can select a decoy")
	if attacker.casting then
		assert(attacker.casting.weapon.targetLock.placeable ~= nil, id .. " prioritizes an off-axis decoy over the centered real enemy")
	end
	rt:run(weapons.byId[id].castTime + 1)
	assert(part:GetAttribute("Hp") < hp, id .. " damages the selected decoy")
end
combat.clearAll()
owner.root.CFrame = C(origin + V(200, 0, 0))
attacker.root.CFrame = C(origin)
combat.updateLoadout(attacker, { "gstaff_explosion" }, {})
attacker.gcdUntil = 0
symbol = origin + dir * 10
local untilAt = rt.workspace:GetServerTimeNow() + 100
attacker.damageBuffLayers[attacker] = { value = 0.2, endsAt = untilAt }
attacker.damageBuff, attacker.damageBuffUntil = 0.2, untilAt
local oldSiege = weapons.byId.gstaff_explosion.siege
local config = rt.requireInstance(rep.Shared.Config).CompanyCombat
local oldChance = config.ExecuteChance
config.ExecuteChance = 1
weapons.byId.gstaff_explosion.siege = 2
assert(combat.useSkill(attacker, 1, dir))
weapons.byId.gstaff_explosion.siege = oldSiege
rt:run(4.2)
config.ExecuteChance = oldChance
assert(math.abs(symbolDamage - 240) < 0.01, "爆発も共通の象徴補正：100（12/4）×攻城2×強化1.2。象徴には即死なし")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS decoy priority retained for projectiles, direct magic, melee and movement attacks")
