--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local service = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local weapons = rt.requireInstance(shared.Data.Weapons)
local passives = rt.requireInstance(shared.Data.Passives)
local loadout = rt.requireInstance(shared.Loadout)
local locale = rt.requireInstance(shared.Locale)
for _, w in weapons.list do
	assert(locale.has("combat." .. w.damageType) and locale.has("combat." .. w.element), "種類と属性は翻訳済み")
	assert(not string.find(locale.weaponDetail(w.id), "combat.", 1, true), "技説明に翻訳キーを出さない")
end
local catalog = rt.requireInstance(shared.SystemCatalog)
local profile = rt.requireInstance(shared.SystemProfile)
local rules = rt.requireInstance(shared.Combat)
local config = rt.requireInstance(shared.Config).CompanyCombat
local V = roblox.Vector3
local direction = V.new(0, 0, -1)
local base = V.new(0, 4, -100)
service.start({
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
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local function entity(name, guild, pos)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	p.Character:PivotTo(roblox.CFrame.new(pos))
	return service.register(p.Character, { player = p, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true })
end
local caster = entity("Caster", "A", base)
local ally = entity("Ally", "A", base + direction * 8)
local enemy = entity("Enemy", "B", base + direction * 16)
local function use(id, waitSeconds)
	caster.actives = { id }
	caster.cooldowns = {}
	caster.gcdUntil = 0
	assert(service.useSkill(caster, 1, direction), id)
	rt:run(waitSeconds or weapons.byId[id].castTime + 0.2)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end
assert(#weapons.list == 51 and #passives.list == 40, "技51・パッシブ40")
for _, job in { "mage", "healer" } do
	local combinations = {}
	for _ = 1, 40 do
		local kit = loadout.randomStarterKit(job)
		local owned = {}
		for _, list in { kit.actives, kit.passives } do
			for _, id in list do
				owned[id] = true
			end
		end
		assert(loadout.validate(job, kit, owned), "ランダム配布も各系統2+2")
		combinations[table.concat(kit.actives, ",")] = true
	end
	local count = 0
	for _ in combinations do
		count += 1
	end
	assert(count > 1, "固定配布ではない")
end
local migrated = profile.migrate({
	version = 7,
	job = "mage",
	items = { staff_seal = true, gstaff_chain = true },
	money = 923,
	guildName = "staff_seal",
	receipts = { "gstaff_chain" },
	points = 77,
	equipmentSets = { { job = "mage", loadout = { actives = { "staff_seal", "", "gstaff_chain", "" }, passives = {} } } },
}, catalog, {})
assert(migrated.guildName == "staff_seal" and migrated.receipts[1] == "gstaff_chain", "装備以外の文字列は変換しない")
assert(migrated.items.staff_wind and migrated.items.gstaff_thunder and migrated.retiredItems.staff_seal, "旧品保管と置き換え")
assert(migrated.equipmentSets[1].loadout.actives[1] == "staff_wind" and migrated.money == 923 and migrated.points == 77, "装備と通貨を保持")
local statuses = rules.newStatusState()
rules.applyStatus(statuses, "root", 3, 0, 0)
assert(rules.applyStatus(statuses, "root", 3, 0, 1) == 4, "効果中でも更新")
assert(rules.applyStatus(statuses, "root", 3, 0, 4) == 7, "再付与待ち時間なし")
rules.applyStatus(statuses, "silence", 3, 0, 0)
assert(rules.canAct(statuses, 1), "魔法詠唱不可でも物理は使える")
ally.humanoid.Health = 50
caster.humanoid.Health = 50
use("staff_heal")
assert(caster.humanoid.Health > 50 and ally.humanoid.Health == 50, "MCT0%回復は自分だけ")
caster.actives = { "staff_heal" }
caster.cooldowns = { [1] = rt.game.Workspace:GetServerTimeNow() - weapons.byId.staff_heal.mct }
caster.gcdUntil = 0
assert(service.useSkill(caster, 1, direction))
rt:run(3.3)
assert(ally.humanoid.Health > 50, "MCT満杯の範囲回復")
local hp = ally.humanoid.Health
use("prayer_quick")
local predictedAlly = false
for _, event in rt:remoteFired("Fx") do
	local effect = event.args[1]
	if effect.t == "cast" and effect.weapon == "prayer_quick" and effect.pos == ally.root.CFrame.Position then
		predictedAlly = true
	end
end
assert(predictedAlly, "味方を狙う詠唱は実際の対象の位置を予告する")
assert(ally.humanoid.Health > hp, "方向の味方へ単体回復")
use("scripture_bless")
assert(ally.damageBuff == 0.2 and ally.damageBuffUntil > rt.game.Workspace:GetServerTimeNow() + 175, "ブレス3分20%")
use("scripture_fast")
ally.actives = { "staff_heal" }
ally.gcdUntil = 0
assert(service.useSkill(ally, 1, direction))
assert(ally.casting and ally.casting.endsAt - rt.game.Workspace:GetServerTimeNow() < 1.21, "次の詠唱60%減")
rt:run(1)
ally.humanoid.Health = ally.humanoid.MaxHealth
use("scripture_guard")
hp = ally.humanoid.Health
service.damageEntity(enemy, ally, weapons.byId.sword_slash, 40)
assert(math.abs(hp - ally.humanoid.Health - 28) < 0.1, "物理30%軽減")
hp = ally.humanoid.Health
service.damageEntity(enemy, ally, weapons.byId.staff_drain, 20)
assert(math.abs(hp - ally.humanoid.Health - 20) < 0.1, "ガードは魔法を減らさない")
use("scripture_barrier", 0.9)
hp = ally.humanoid.Health
service.damageEntity(enemy, ally, weapons.byId.staff_drain, 20)
assert(ally.humanoid.Health == hp and caster.humanoid.WalkSpeed == 0, "バリアは味方を守り本人行動不可")
assert(not service.useSkill(caster, 1, direction), "バリア中は技使用不可")
rt:run(3)
caster.statuses = { silence = { endsAt = rt.game.Workspace:GetServerTimeNow() + 10, immuneUntil = 0 } }
caster.actives = { "staff_heal", "sword_slash" }
caster.cooldowns = {}
caster.gcdUntil = 0
assert(not service.useSkill(caster, 1, direction), "詠唱不可は魔法を拒否")
enemy.root.CFrame = roblox.CFrame.new(caster.root.CFrame.Position + direction * 14)
assert(service.useSkill(caster, 2, direction), "物理は使用可")
caster.statuses = {}
rt:run(1)
enemy.statuses = { freeze = { endsAt = rt.game.Workspace:GetServerTimeNow() + 5, immuneUntil = 0 } }
enemy.passives = { "scripture_p4" }
enemy.humanoid.Health = 200
service.damageEntity(caster, enemy, weapons.byId.staff_wind, 20)
assert(not enemy.statuses.freeze and math.abs(enemy.humanoid.Health - 180) < 0.1, "氷結が割れ、風追加20%は軽減の外（16+4）")
enemy.passives = {}
enemy.humanoid.Health = 200
caster.humanoid.Health = 50
service.damageEntity(caster, enemy, weapons.byId.staff_drain, 20)
assert(caster.humanoid.Health == 70, "実ダメージ分を吸収")
caster.passives = { "onehand_staff_p3" }
caster.humanoid.Health = 50
service.damageEntity(enemy, caster, weapons.byId.staff_drain, 20)
assert(caster.humanoid.Health == 70, "魔法盾は受けるはずの値を吸収回復")
-- 2026-10-20 会社：マジックシールドは1分に1回・1回だけ。続けて受けた2回目は防がない
caster.statuses = { freeze = { endsAt = rt.workspace:GetServerTimeNow() + 5, immuneUntil = 0 } }
service.damageEntity(enemy, caster, weapons.byId.staff_drain, 20)
assert(not caster.statuses.freeze and caster.humanoid.Health == 50, "1分以内の2回目は防がない（氷結も割れる）")
caster.statuses = {}
local contribution = caster.contribution
local model, player = caster.model, caster.player
service.unregister(model)
caster = service.register(
	model,
	{ player = player, name = "Caster", guildId = "A", actives = {}, passives = { "onehand_staff_p3" }, contribution = contribution, noProtection = true }
)
caster.humanoid.Health = 50
service.damageEntity(enemy, caster, weapons.byId.staff_drain, 20)
assert(caster.humanoid.Health == 30, "同じ試合の復活で1分の制限をリセットしない")
caster.passives = {}
caster.humanoid.Health = 200
enemy.root.CFrame = roblox.CFrame.new(base + direction * 6)
caster.actives = { "dagger_poison" }
caster.cooldowns = {}
caster.gcdUntil = 0
assert(service.useSkill(caster, 1, direction))
rt:run(0.8)
assert(enemy.poison and enemy.poison.endsAt == math.huge, "毒は自然治癒しない")
hp = enemy.humanoid.Health
rt:run(10.2)
assert(enemy.humanoid.Health <= hp - 2, "毒は10秒ごと最大HP1%")
use("staff_purify")
assert(enemy.poison, "祝福で毒を消さない")
-- 継続技と各パッシブの実経路を追加確認。
service.clearAll()
caster.root.CFrame = roblox.CFrame.new(base)
ally.root.CFrame = roblox.CFrame.new(base + direction * 8)
caster.humanoid.Health = 50
ally.humanoid.Health = 50
use("prayer_link", 1)
local linked = ally.humanoid.Health
assert(linked > 50 and caster.humanoid.Health > 50, "リンクは双方を回復")
ally.root.CFrame = roblox.CFrame.new(base + direction * 61)
rt:run(2)
assert(ally.humanoid.Health == linked, "距離でリンク回復も停止")
-- 2026-10-21 会社：ソウルリンクは1秒ごと5・30秒・CT15・線は2本まで
assert(weapons.byId.prayer_link.cooldown == 15 and config.Heal.link == 5 and config.LinkSeconds == 30, "ソウルリンクの数値")
assert(config.Heal.quick == 30 and config.Heal.healing == 80 and config.Heal.sanctuary == 6, "回復技の基礎回復")
assert(weapons.byId.gstaff_water.damage == 90, "ウォーターキャノン90（12/4ユーザー）")
service.clearAll()
local second = entity("Second", "A", base + V.new(6, 0, -2))
ally.root.CFrame = roblox.CFrame.new(base + direction * 8)
caster.humanoid.Health, ally.humanoid.Health, second.humanoid.Health = 50, 50, 50
use("prayer_link")
assert(ally.humanoid.Health == 55, "リンクは1秒ごと5回復")
caster.cooldowns = {}
caster.gcdUntil = 0
assert(service.useSkill(caster, 1, (second.root.CFrame.Position - caster.root.CFrame.Position).Unit), "2本目のリンク")
rt:run(1)
assert(ally.humanoid.Health >= 60 and second.humanoid.Health == 55, "1本目を保ったまま2本目をつなぐ")
rt:run(20)
local mid = ally.humanoid.Health
assert(mid > 70 and second.humanoid.Health > 70, "2本の線を20秒以上保つ")
rt:run(12)
local done = ally.humanoid.Health
rt:run(3)
assert(ally.humanoid.Health == done and done == math.min(ally.humanoid.MaxHealth, 50 + 5 * 30), "30秒で終わる")
-- 2本目の相手は以後の検査（ランダムに味方を選ぶパッシブなど）に混ざらないよう外す
service.unregister(second.model)
second.model:Destroy()
-- 支援（回復も）で強化の恩恵・副産物が発動
caster.passives = { "scripture_p1", "scripture_p2" }
caster.humanoid.Health = 50
ally.humanoid.Health = 50
use("prayer_quick")
assert(caster.humanoid.Health == 50 + caster.humanoid.MaxHealth * 0.02, "回復を与えても強化の恩恵")
assert(ally.humanoid.Health == 50 + 30 + ally.humanoid.MaxHealth * 0.02, "回復を与えても強化の副産物")
caster.passives = {}
-- 継続ダメージ（毒・火傷）では詠唱を止めない
caster.humanoid.Health = 200
caster.actives = { "gstaff_quake" }
caster.cooldowns = {}
caster.gcdUntil = 0
assert(service.useSkill(caster, 1, direction))
rt:run(0.1)
local tick = table.clone(weapons.byId.sword_slash)
tick.tickDamage = true
for _ = 1, 10 do
	service.damageEntity(enemy, caster, tick, 5)
end
assert(caster.casting, "継続ダメージでは詠唱が止まらない")
service.clearAll()
ally.root.CFrame = roblox.CFrame.new(base + direction * 8)
caster.passives = { "scripture_p1", "scripture_p2", "scripture_p3" }
caster.humanoid.Health = 50
ally.humanoid.Health = 50
use("scripture_bless")
assert(caster.humanoid.Health > 50 and ally.humanoid.Health > 50 and caster.damageBuff == 0.2, "強化の恩恵・副産物・自分への複製")
service.clearAll()
caster.passives = { "twohand_staff_p1", "twohand_staff_p3" }
caster.humanoid.Health = 50
caster.actives = { "gstaff_quake" }
caster.cooldowns = {}
caster.gcdUntil = 0
assert(service.useSkill(caster, 1, direction))
assert(math.abs(caster.casting.endsAt - rt.workspace:GetServerTimeNow() - 6.3) < 0.01, "高速詠唱30%（アースクエイクの詠唱9・12/4）")
rt:run(1.6)
assert(caster.humanoid.Health >= 54, "詠唱中0.5秒ごと1%")
service.clearAll()
caster.passives = { "prayer_p4" }
caster.humanoid.Health = 50
caster.actives = { "gstaff_quake" }
caster.cooldowns = {}
caster.gcdUntil = 0
enemy.humanoid.Health = 200
assert(service.useSkill(caster, 1, direction))
rt:run(0.1)
service.damageEntity(enemy, caster, weapons.byId.sword_slash, 20)
-- 11/20 ユーザー決定で基本HPを300にしたので、5%は最大HPから求める。
assert(not caster.casting and caster.humanoid.Health == 50 - 20 + caster.humanoid.MaxHealth * 0.05, "被弾中断時5%回復（50-20+最大HPの5%）")
caster.passives = { "twohand_staff_p2" }
caster.humanoid.Health = 200
caster.actives = { "gstaff_quake" }
caster.cooldowns = {}
caster.gcdUntil = 0
rt:run(1)
assert(service.useSkill(caster, 1, direction))
rt:run(7.5)
service.damageEntity(enemy, caster, weapons.byId.sword_slash, 10)
assert(caster.casting, "残り30%未満は必ず詠唱継続")
service.clearAll()
caster.passives = { "twohand_staff_p4" }
caster.actives = { "staff_fireball", "staff_ice" }
local now = rt.workspace:GetServerTimeNow()
service.updateLoadout(caster, caster.actives, caster.passives)
caster.cooldowns[1], caster.cooldowns[2] = now + 100, now + 100
rt:run(1.2)
assert(caster.cooldowns[1] < now + 99.95, "全技CT中は20%速く進む")
service.clearAll()
caster.passives = { "prayer_p2" }
caster.humanoid.Health = 50
service.damageEntity(enemy, caster, weapons.byId.sword_slash, 20)
assert(caster.humanoid.Health == 34, "HP30%以下で物理20%減")
local low = caster.humanoid.Health
rt:run(10.5)
assert(caster.humanoid.Health > low, "低HP時10秒ごとの1%回復")
service.clearAll()
caster.passives = { "onehand_staff_p2" }
caster.actives = { "staff_fireball" }
caster.cooldowns = { rt.workspace:GetServerTimeNow() + 999 }
rt:run(121)
assert(caster.cooldowns[1] <= rt.workspace:GetServerTimeNow(), "2分ごとランダムCT回復")
local readyBefore = caster.cooldowns[1]
rt:run(121)
assert(caster.cooldowns[1] > readyBefore, "源泉のCTリセットでMCTも0から")
service.clearAll()
caster.passives = { "prayer_p1" }
ally.humanoid.Health = 50
rt:run(61)
assert(ally.humanoid.Health > 50, "1分ごと見える味方を回復")
service.clearAll()
caster.passives = { "prayer_p3" }
caster.actives = { "staff_fireball", "staff_ice" }
caster.cooldowns = { rt.workspace:GetServerTimeNow() + 20, rt.workspace:GetServerTimeNow() + 30 }
local extra1 = entity("Ally2", "A", base + V.new(5, 0, 0))
local extra2 = entity("Ally3", "A", base + V.new(-5, 0, 0))
for _, a in { ally, extra1, extra2 } do
	service.damageEntity(enemy, a, weapons.byId.sword_slash, 1)
end
rt:run(0.51)
assert(caster.cooldowns[2] <= rt.workspace:GetServerTimeNow(), "3体同時被弾で最長CT回復")
service.clearAll()
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("会社決定：カタログ・移行・ランダム配布・タメ・回復・強化・バリア・属性・吸収・毒の検査成功")
