-- 会社決定の復活無敵・衝突グループと、不正な技入力の回帰テスト。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local kit = rt.requireInstance(shared:FindFirstChild("Loadout")).starterKit("warrior")
local groups = {}
rt.services.PhysicsService.CollisionGroupSetCollidable = function(_, a, b, collidable)
	groups[a .. "/" .. b] = collidable
end
local combat = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("CombatService"))
local canFight = false
local lastDeathKiller = nil
combat.start({
	canFight = function()
		return canFight
	end,
	symbolAttackable = function()
		return false
	end,
	symbolPosition = function()
		return nil
	end,
	onSymbolHit = function() end,
	onDeath = function(_victim, killer, _assisters)
		lastDeathKiller = killer
	end,
	guildIndex = function(gid)
		return if gid == "red" then 1 else 2
	end,
	isStartArea = function(pos)
		return pos.Z > 50
	end,
	isOwnerGuild = function(gid)
		return gid == "red"
	end,
})
local function spawn(name, guild, customKit)
	local player = rt:addPlayer(name)
	player:LoadCharacterAsync()
	local usedKit = customKit or { actives = kit.actives, passives = {} }
	combat.register(player.Character, { player = player, name = name, guildId = guild, actives = usedKit.actives, passives = usedKit.passives })
	return player, combat.entityOf(player)
end
local alice, a = spawn("Alice", "red")
local _, b = spawn("Bob", "blue")
assert(groups["Protected/Guild1"] == false and groups["Protected/Guild2"] == false, "protected players cannot body-block either team")
assert(groups["Guild1/Barricade1"] == false, "friendly barricades remain passable")
assert(groups["Guild1/Guild1"] == false and groups["Guild2/Guild2"] == false, "allies pass through each other (B-10)")
assert(groups["Guild1/Guild2"] == false and groups["Guild2/Guild1"] == false, "enemies pass through each other (B-10)")
assert(not combat.useSkill(a, 1), "countdown blocks skills")
assert(a.protected, "denied skill must not remove spawn protection")
canFight = true
rt:run(90)
assert(a.protected and b.protected, "standing still maintains protection beyond 60 seconds")
assert(a.root.CollisionGroup == "Protected", "protected collision group maintained")
for _, payload in
	{
		{ dir = roblox.Vector3.new(math.huge, 0, 1) },
		{ dir = roblox.Vector3.new(0 / 0, 0, 1) },
		{ target = roblox.Vector3.new(1, 0, -math.huge) },
	}
do
	rt:fireServer("UseSkill", alice, 1, payload)
	rt:run(0.1)
	assert(a.protected and next(a.cooldowns) == nil, "non-finite inputs must be rejected before skill execution")
end
assert(combat.useSkill(a, 1, roblox.Vector3.new(0, 0, -1)), "valid skill is accepted")
assert(not a.protected and a.root.CollisionGroup == "Guild1", "skill ends protection and restores collision group")
b.root.CFrame += roblox.Vector3.new(3, 0, 0)
rt:run(0.6)
assert(not b.protected and b.root.CollisionGroup == "Guild2", "movement ends protection")

-- ヒーラーの満タン回復支援とアシスト判定の検証（C-21）
local healerKit = rt.requireInstance(shared:FindFirstChild("Loadout")).starterKit("healer")
local _, charlie = spawn("Charlie", "red", healerKit)
charlie.root.CFrame = a.root.CFrame + roblox.Vector3.new(2, 0, 0)
local supportBefore = charlie.contribution.support
-- Alice は満タンだが、Charlie が回復スキル（staff_heal）を使用
charlie.cooldowns[1] = rt.workspace:GetServerTimeNow() - 12
assert(combat.useSkill(charlie, 1, roblox.Vector3.new(0, 0, -1), a.root.CFrame.Position), "Charlie heals Alice")
rt:run(rt.requireInstance(shared.Data.Weapons).byId.staff_heal.castTime + 0.1)
assert(charlie.contribution.support == supportBefore, "満タンの味方への回復は加点しない")
assert(a.recentSupporters[charlie] == nil, "効果のない回復はアシストを予約しない")
a.stats.regen = 0
charlie.stats.healAura = 0
a.humanoid.Health -= 20
charlie.cooldowns, charlie.gcdUntil = {}, 0
charlie.cooldowns[1] = rt.workspace:GetServerTimeNow() - 12
assert(combat.useSkill(charlie, 1, roblox.Vector3.new(0, 0, -1), a.root.CFrame.Position), "実回復を実行")
rt:run(rt.requireInstance(shared.Data.Weapons).byId.staff_heal.castTime + 0.1)
assert(charlie.contribution.support == supportBefore + 20, "実回復HPだけ加点")
assert(a.recentSupporters[charlie] ~= nil, "Alice の支援者として Charlie が記録される")

-- Alice が Bob を攻撃して撃破
b.root.CFrame = a.root.CFrame + roblox.Vector3.new(0, 0, -3)
local charlieAssistsBefore = charlie.contribution.assists
combat.damageEntity(a, b, rt.requireInstance(shared:FindFirstChild("Data"):FindFirstChild("Weapons")).byId["sword_slash"], 1000)
rt:run(0.1)
assert(not b.alive, "Bob が倒れる")
assert(charlie.contribution.assists == charlieAssistsBefore + 1, "実回復した Charlie にキルアシストを付与")

-- 出待ちリスキル防止の安全出撃バフの検証（C-23）
local _, david = spawn("David", "blue")
david.root.CFrame = roblox.CFrame.new(0, 5, 60)
david.wasInStartArea = true
rt:run(0.2)
assert(david.speedBuff == 0 and david.guard == 0, "スタートエリア内ではバフは付かない")

-- David がスタートエリアの外（Z = 40）へ出る
david.root.CFrame = roblox.CFrame.new(0, 5, 40)
rt:run(0.2)
assert(david.speedBuff == 0, "no speed buff when leaving safe area")
assert(david.guard == 0, "no damage reduction buff when leaving safe area")

-- 新兵の加護（C-20）：初出撃プレイヤーに対する被ダメージ20%軽減の検証
local rookiePlayer = rt:addPlayer("Rookie")
rookiePlayer:LoadCharacterAsync()
combat.register(rookiePlayer.Character, {
	player = rookiePlayer,
	name = "Rookie",
	guildId = "blue",
	actives = kit.actives,
	passives = kit.passives,
	isRookie = true,
	noProtection = true,
})
local r = combat.entityOf(rookiePlayer)
assert(r.isRookie == nil, "removed rookie state stays absent")
local hpBefore = r.humanoid.Health

local normalPlayer = rt:addPlayer("Normal")
normalPlayer:LoadCharacterAsync()
combat.register(normalPlayer.Character, {
	player = normalPlayer,
	name = "Normal",
	guildId = "blue",
	actives = kit.actives,
	passives = kit.passives,
	isRookie = false,
	noProtection = true,
})
local n = combat.entityOf(normalPlayer)
local normalHpBefore = n.humanoid.Health

local swordDef = table.clone(rt.requireInstance(shared:FindFirstChild("Data"):FindFirstChild("Weapons")).byId["sword_slash"])
swordDef.mechanic = nil
combat.damageEntity(a, n, swordDef, 50)
local normalDmg = normalHpBefore - n.humanoid.Health

combat.damageEntity(a, r, swordDef, 50)
local rookieDmg = hpBefore - r.humanoid.Health

assert(normalDmg > 0, "通常プレイヤーにダメージが入る")
assert(rookieDmg == normalDmg, "same equipment takes same damage regardless of rookie status")

-- 設置物のライフサイクル管理と不正防止の検証（C-43）
local engKit = { actives = { "trap_blast", "tool_trap" }, passives = {} }
local engPlayer, eng = spawn("EngineerBob", "red", engKit)
eng.root.CFrame = roblox.CFrame.new(0, 5, 0)
local initialPlaceables = combat.getPlaceablesCount()
assert(initialPlaceables == 0, "初期状態では設置物は 0")

-- 工兵がバリケードを設置（castTime 0.8秒）
local barricadePlaced = combat.useSkill(eng, 1, roblox.Vector3.new(0, 0, -1), roblox.Vector3.new(0, 0, 5))
assert(barricadePlaced, "ブラスト罠の設置に成功する")
rt:run(2.0)
assert(combat.getPlaceablesCount() == 1, "ブラスト罠が1個登録される")

-- 工兵が罠を設置（castTime 0.5秒）
-- 2026-10-20 会社：ほかの罠の近くには置けないので、別の向きに置く
local trapPlaced = combat.useSkill(eng, 2, roblox.Vector3.new(1, 0, 0), roblox.Vector3.new(20, 0, 0))
assert(trapPlaced, "罠の設置に成功する")
rt:run(2.0)
assert(combat.getPlaceablesCount() == 2, "ブラスト罠とトラばさみの計2個が登録される")

-- unregister（練習場退場・死亡・キャラ破棄）時に設置物が一括撤去されることの検証
combat.unregister(engPlayer.Character)
assert(combat.getPlaceablesCount() == 0, "unregister により工兵の設置物がすべて即座に撤去される（C-43）")

-- 再度登録して設置後、removePlaceablesOfPlayer で撤去されることの検証
combat.register(engPlayer.Character, {
	player = engPlayer,
	name = "EngineerBob",
	guildId = "red",
	actives = engKit.actives,
	passives = engKit.passives,
	noProtection = true,
})
local eng2 = combat.entityOf(engPlayer)
assert(combat.useSkill(eng2, 1, roblox.Vector3.new(0, 0, -1), roblox.Vector3.new(0, 0, 5)), "再度バリケードを設置")
rt:run(2.0)
assert(combat.getPlaceablesCount() == 1, "ブラスト罠が1個再設置される")
combat.removePlaceablesOf(eng2)
assert(combat.getPlaceablesCount() == 0, "removePlaceablesOf によりエンティティの設置物がすべて撤去される（C-43）")

-- ギルド単位の撤去（removePlaceablesOfGuild）の検証
eng2.cooldowns[1] = 0
assert(combat.useSkill(eng2, 1, roblox.Vector3.new(0, 0, -1), roblox.Vector3.new(0, 0, 5)), "赤ギルドでバリケード設置")
rt:run(2.0)
assert(combat.getPlaceablesCount() == 1, "ブラスト罠が1個設置される")
combat.removePlaceablesOfGuild("blue")
assert(combat.getPlaceablesCount() == 1, "異なるギルドの撤去では消えない")
combat.removePlaceablesOfGuild("red")
assert(combat.getPlaceablesCount() == 0, "所属ギルドの一括撤去（removePlaceablesOfGuild）で消去される（C-43）")

-- シャットダウンボーナスと通知フック（C-45）の検証
local _charliePlayer, charlie = spawn("Charlie", "red")
for i = 1, 5 do
	local _, victim = spawn(`Victim{i}`, "blue")
	victim.lastAttacker = charlie
	victim.lastAttackedAt = rt.workspace:GetServerTimeNow()
	charlie.contribution.damage = 100
	victim.humanoid.Health = 0
	rt:run(0.3)
	assert(lastDeathKiller == charlie, "kill attribution remains intact")
	assert(charlie.contribution.kills == i, "battle kill statistics remain intact")
	assert(charlie.contribution.damage == 100, "repeated kills must not grant fake damage or shutdown bonus")
	assert(charlie.streak == nil, "removed streak state stays absent")
end

-- Company casting rules: real damage cancels the scheduled cast, armor only reduces the chance.
do
	local loadout = rt.requireInstance(shared.Loadout)
	local weapons = rt.requireInstance(shared.Data.Weapons)
	local p, caster = spawn("Caster", "blue", { actives = { "staff_fireball" }, passives = {} })
	caster.protected = false
	caster.root.CFrame = roblox.CFrame.new(20, 5, 0)
	charlie.root.CFrame = roblox.CFrame.new(20, 5, -10)
	assert(combat.useSkill(caster, 1), "spell starts casting")
	assert(caster.casting and caster.humanoid.WalkSpeed >= 18 * 0.1 and caster.humanoid.WalkSpeed <= 18 * 0.2, "詠唱中は通常の1〜2割の速度")
	local ready = caster.cooldowns[1]
	local interruptHit = table.clone(weapons.byId.sword_slash)
	interruptHit.mechanic = nil
	combat.damageEntity(charlie, caster, interruptHit, 1)
	assert(caster.casting == nil, "normal damage interrupts without resistant armor")
	assert(caster.cooldowns[1] == ready, "interrupt does not refund cooldown")
	assert(caster.humanoid.WalkSpeed == 0, "詠唱中断直後も短い被弾停止を保つ")
	rt:run(0.15, 0.01)
	assert(caster.humanoid.WalkSpeed == 18, "被弾停止後は詠唱前の速度へ戻る")
	local projectileCount = #rt:remoteFired("Fx")
	rt:run(1)
	for i = projectileCount + 1, #rt:remoteFired("Fx") do
		local d = rt:remoteFired("Fx")[i].args[1]
		assert(not (d.t == "proj" and d.guild == "blue"), "cancelled cast must not fire its delayed projectile")
	end
	local notified = false
	for _, event in rt:remoteFired("SkillResult") do
		if event.to == p and event.args[1].t == "castInterrupted" then
			notified = true
		end
	end
	assert(notified, "client receives an interruption event")
	caster.passives = { "twohand_staff_p2" }
	assert(loadout.bonus(caster.passives, "twohand_staff", "concentration") == 0.2, "company passive gives 20% damage interruption resistance")
	assert(loadout.bonus(caster.passives, "onehand_staff", "concentration") == 0, "resistance is scoped to staff system")
	assert(loadout.bonus({ "twohand_staff_p2", "twohand_staff_p2" }, "twohand_staff", "concentration") == 0.2, "duplicates cannot multiply resistance")
	local kept = 0
	for i = 1, 200 do
		caster.casting = { token = -i, slot = 1, endsAt = rt.workspace:GetServerTimeNow() + 10 }
		caster.humanoid.Health = caster.humanoid.MaxHealth
		local interruptHit = table.clone(weapons.byId.sword_slash)
		interruptHit.mechanic = nil
		combat.damageEntity(charlie, caster, interruptHit, 1)
		if caster.casting then
			kept += 1
		end
	end
	assert(kept > 0 and kept < 200, "resistance helps without granting immunity")
	local forcedInterrupt = table.clone(weapons.byId.sword_slash)
	forcedInterrupt.interruptCast = true
	caster.stats.castResist = 1
	caster.passives = {}
	for i = 1, 40 do
		caster.casting = { token = -i, slot = 1, endsAt = rt.workspace:GetServerTimeNow() + 10 }
		caster.humanoid.Health = caster.humanoid.MaxHealth
		combat.damageEntity(charlie, caster, forcedInterrupt, 1)
		assert(caster.casting == nil, "forced interrupt overrides resistance, including during status immunity")
	end
end

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 復活無敵・衝突設定・技入力・設置物管理・シャットダウンの回帰テスト OK")
