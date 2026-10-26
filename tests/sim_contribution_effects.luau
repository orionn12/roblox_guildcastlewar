--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local scripts = rt.game:GetService("ServerScriptService")
local shared = rt.game:GetService("ReplicatedStorage").Shared
rt.requireInstance(shared.Net).setup()
-- 廃止技は公開カタログに含めず、保持した設置物エンジンだけを独立検査する。
local retained = rt.requireInstance(shared.Data.Weapons)
assert(retained.byId.tool_barricade == nil, "Retired barricades are absent from public catalog")
for _, weapon in retained.legacyList do
	if weapon.id == "tool_barricade" or weapon.id == "tool_hammer" or weapon.id == "banner_rally" then
		retained.byId[weapon.id] = weapon -- このRuntimeだけの検査用注入。
		rt.requireInstance(shared.Config).ContentRelease.items[weapon.id] = "public" -- この隔離Runtimeのエンジン検査用。製品の設定は変更しない。
	end
end
local combat = rt.requireInstance(scripts.Common.CombatService)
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
		return if gid == "red" then 1 else 2
	end,
})
local function spawn(name, guild)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	local e = combat.register(p.Character, { player = p, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true })
	e.root.Anchored = true
	e.stats.regen = 0
	e.humanoid.MaxHealth, e.humanoid.Health = 100000, 100000
	return e
end
local a, b, c, d = spawn("Enemy", "red"), spawn("Target", "blue"), spawn("StrongGuard", "blue"), spawn("WeakGuard", "blue")
local weapon = table.clone(rt.requireInstance(shared.Data.Weapons).byId.sword_slash)
weapon.mechanic = nil
local t = rt.workspace:GetServerTimeNow()
b.guardLayers[c] = { value = 0.5, endsAt = t + 0.1 }
b.guardLayers[d] = { value = 0.2, endsAt = t + 10 }
b.guard, b.guardUntil, b.guardOwner = 0.5, t + 0.1, c
combat.damageEntity(a, b, weapon, 20)
assert(c.contribution.support == 10 and d.contribution.support == 0, "最大の防御効果一つだけを加点")
rt:run(0.2, 0.01)
combat.damageEntity(a, b, weapon, 20)
assert(c.contribution.support == 10 and d.contribution.support == 4, "強い防御の期限後は弱い防御へ戻す")
b.guardLayers, b.guard, b.guardUntil, b.guardOwner = {}, 0, 0, nil
a.damageBuff, a.damageBuffUntil, a.damageBuffOwner = 0.5, t + 10, c
combat.damageEntity(a, b, weapon, 20)
assert(c.contribution.support == 20, "増加した実ダメージだけを強化元へ加点")
b.humanoid.Health = 5
combat.damageEntity(a, b, weapon, 20)
assert(c.contribution.support == 20, "オーバーキル部分に強化点なし")
local victim = spawn("ControlTarget", "blue")
a.damageBuff, a.damageBuffUntil, a.damageBuffOwner = 0, 0, nil
local stun = table.clone(weapon)
stun.mechanic = nil
stun.status = { kind = "stun", duration = 100 }
combat.damageEntity(a, victim, stun, 1)
local root = table.clone(weapon)
root.mechanic = nil
root.status = { kind = "root", duration = 100 }
local other = spawn("OtherAttacker", "red")
combat.damageEntity(other, victim, root, 1)
rt:run(5, 0.01)
assert(math.abs(a.contribution.support - 100) < 0.001 and other.contribution.support == 0, "重なる制限は最大一つ、同一対象10秒10点を上限")
local atCap = a.contribution.support
rt:run(4, 0.01)
assert(a.contribution.support == atCap, "上限後は同じ対象を拘束しても加点しない")
-- 実スキルで設置→敵攻撃→他人の修理→自己修理を検査。
combat.clearAll()
local owner = spawn("Builder", "blue")
local repairer = spawn("Repairer", "blue")
local attacker = spawn("Siege", "red")
local v = roblox.Vector3
owner.root.CFrame = roblox.CFrame.new(0, 3, 0)
local placementDistance = rt.requireInstance(shared.Data.Weapons).byId.tool_barricade.range
repairer.root.CFrame = roblox.CFrame.new(0, 3, -placementDistance + 4)
attacker.root.CFrame = roblox.CFrame.new(0, 3, -placementDistance - 4)
owner.actives = { "tool_barricade", "tool_hammer" }
repairer.actives = { "tool_hammer" }
attacker.actives = { "sword_slash" }
assert(combat.useSkill(owner, 1, v.new(0, 0, -1), v.new(0, 0, -4)), "バリケード設置")
rt:run(1)
local before = owner.contribution.support
assert(before == 0, "設置だけでは支援点なし")
assert(combat.useSkill(attacker, 1, v.new(0, 0, 1)), "敵がバリケードを攻撃")
rt:run(0.2)
local destroyed = attacker.contribution.structureDamage
assert(destroyed > 0 and owner.contribution.support == destroyed, "敵構造物SとバリケードB")
assert(combat.useSkill(repairer, 1, v.new(0, 0, -1)), "他人のバリケードを修理")
rt:run(0.2)
assert(repairer.contribution.support == destroyed, "敵による損失の実修復P")
owner.cooldowns, owner.gcdUntil = {}, 0
attacker.cooldowns, attacker.gcdUntil = {}, 0
assert(combat.useSkill(attacker, 1, v.new(0, 0, 1)), "再び敵が攻撃")
rt:run(0.2)
local selfBefore = owner.contribution.support
owner.root.CFrame = roblox.CFrame.new(0, 3, -placementDistance + 4)
assert(combat.useSkill(owner, 2, v.new(0, 0, -1)), "自己修理は可能")
rt:run(0.2)
assert(owner.contribution.support == selfBefore, "自作の修理Pは0")
combat.clearAll()
local banner = spawn("Banner", "red")
local fighter = spawn("Fighter", "red")
local enemy = spawn("FlagEnemy", "blue")
banner.actives = { "banner_rally" }
assert(combat.useSkill(banner, 1, v.new(0, 0, -1), v.new(0, 0, -4)), "鼓舞の旗を設置")
rt:run(1)
combat.graceMovement(fighter.model, 10)
fighter.root.CFrame = roblox.CFrame.new(banner.root.CFrame.Position + v.new(0, 0, -retained.byId.banner_rally.range))
rt:run(0.6)
assert(banner.contribution.support == 0, "旗の設置・範囲内滞在だけでは加点なし")
combat.damageEntity(fighter, enemy, weapon, 20)
assert(banner.contribution.support == 3, "旗で増えた実ダメージ15%だけ加点")
local progression = rt.requireInstance(shared.Progression)
assert(
	progression.contribution({ damage = 100, structureDamage = 100, symbolDamage = 30, kills = 1, assists = 1, support = 100, damageTaken = 1000 }) == 50,
	"D/S/H/B/U/C共通換算と被ダメージ加点撤去"
)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 実効支援・防御重複/期限・強化差分/オーバーキル・制限重複/上限・係数 OK")
