--!strict
local Runtime = require("./sim/Runtime")
local r = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local weapons = rt.requireInstance(shared.Data.Weapons)
local passives = rt.requireInstance(shared.Data.Passives)
local loadout = rt.requireInstance(shared.Loadout)
local profile = rt.requireInstance(shared.SystemProfile)
local catalog = rt.requireInstance(shared.SystemCatalog)
local V = r.Vector3
local C = r.CFrame
local base = V.new(0, 4, -100)
local dir = V.new(0, 0, -1)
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
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local function entity(name, guild, pos)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	p.Character:PivotTo(C.new(pos))
	return combat.register(p.Character, { player = p, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true })
end
local user = entity("User", "A", base)
local foe = entity("Foe", "B", base + dir * 7)
local ally = entity("Ally", "A", base + V.new(3, 0, 0))
local function reset()
	combat.clearAll()
	for _, e in { user, foe, ally } do
		e.passives = {}
		e.statuses = {}
		e.cooldowns = {}
		e.gcdUntil = 0
		e.protected = false
		e.alive = true
		e.humanoid.MaxHealth = 5000
		e.humanoid.Health = 5000
		e.stealthUntil = 0
		e.poison = nil
		e.model:SetAttribute("Stealthed", false)
	end
	user.moveGraceUntil = rt.workspace:GetServerTimeNow() + 1000
	foe.moveGraceUntil = rt.workspace:GetServerTimeNow() + 1000
	ally.moveGraceUntil = rt.workspace:GetServerTimeNow() + 1000
	user.root.CFrame = C.new(base)
	foe.root.CFrame = C.new(base + dir * 7)
	ally.root.CFrame = C.new(base + V.new(3, 0, 0))
end
local function use(id, waitSeconds)
	user.actives = { id }
	user.cooldowns = {}
	user.gcdUntil = 0
	local ok, why = combat.useSkill(user, 1, dir)
	assert(ok, id .. ":" .. tostring(why))
	rt:run(waitSeconds or weapons.byId[id].castTime + 0.3)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end
assert(#weapons.list == 51 and #passives.list == 40, "会社決定51技40パッシブ")
local counts = {}
for _, w in weapons.list do
	counts[w.system] = (counts[w.system] or 0) + 1
end
for system, count in counts do
	assert(count == (if system == "stealth" then 6 else 5), system)
end
for _, job in { "warrior", "archer", "scout", "mage", "healer" } do
	for _ = 1, 20 do
		local kit = loadout.randomStarterKit(job)
		local owned = {}
		for _, ids in { kit.actives, kit.passives } do
			for _, id in ids do
				owned[id] = true
			end
		end
		assert(loadout.validate(job, kit, owned), job)
	end
end
local saved = profile.migrate({
	version = 8,
	job = "archer",
	items = { trap_thorn = true },
	equipmentSets = {
		{
			job = "archer",
			loadout = {
				actives = { "bow_quick", "bow_pierce", "tool_trap", "trap_thorn" },
				passives = {
					"bow_p1",
					"bow_p2",
					"trap_p1",
					"trap_p2",
				},
			},
		},
	},
	coins = 123,
	receipts = { trap_thorn = true },
	guildName = "stealth_poison",
}, catalog, {})
assert(
	saved.version == 10
		and saved.items.trap_blast
		and saved.retiredItems.trap_thorn
		and saved.coins == 123
		and saved.receipts.trap_thorn
		and saved.guildName == "stealth_poison",
	"v9は所持品・通貨・無関係な文字列を保持"
)
reset()
use("sword_slash")
assert(foe.humanoid.Health == 4970 and foe.statuses.slow, "払い切り30ダメージと鈍足")
assert(user.model:GetAttribute("TornadoCharge") == 1, "1回の物理技で1カウント")
use("sword_tornado")
assert(foe.humanoid.Health == 4930 and user.model:GetAttribute("TornadoCharge") == 0, "竜巻カウント消費")
reset()
use("sword_slash")
foe.root.CFrame = C.new(base + dir * 55)
local rangedHp = foe.humanoid.Health
use("sword_tornado")
assert(rangedHp - foe.humanoid.Health == 40, "tornado reaches enemies 55 studs away")
-- 2026-10-23: selection is capped at 60, tornado reach is 70.
reset()
use("sword_slash")
foe.root.CFrame = C.new(base + dir * 85)
rangedHp = foe.humanoid.Health
user.actives = { "sword_tornado" }
user.cooldowns, user.gcdUntil = {}, 0
local accepted, reason = combat.useSkill(user, 1, dir)
assert(not accepted and reason == "skill.noTarget" and foe.humanoid.Health == rangedHp, "60より遠い敵は指定できない")
reset()
local foe2 = entity("Foe2", "B", base + dir * 6 + V.new(2, 0, 0))
foe2.moveGraceUntil = rt.workspace:GetServerTimeNow() + 1000
use("sword_slash")
assert(user.model:GetAttribute("TornadoCharge") == 2, "2体に当てた払い切りで2段")
combat.unregister(foe2.model)
foe2.model:Destroy()
reset()
foe.root.CFrame = C.new(base + dir * 42)
use("sword_thrust")
assert(foe.humanoid.Health == 4960, "earth splitter reaches 42 studs and deals 40 damage")
reset()
use("sword_bash")
assert(foe.humanoid.Health == 4940, "bash deals its revised 60 damage")
-- 2026-10-23: short-range selection is 50 degrees at every distance.
reset()
foe.root.CFrame = C.new(base + dir * 14)
use("sword_bash")
assert(foe.humanoid.Health == 4940, "強打は14スタッド先に届く")
local side = V.new(-dir.Z, 0, dir.X)
reset()
foe.root.CFrame = C.new(base + (dir * math.cos(math.rad(49)) + side * math.sin(math.rad(49))) * 8)
use("sword_bash")
assert(foe.humanoid.Health == 4940, "49度の敵を指定できる")
reset()
foe.root.CFrame = C.new(base + (dir * math.cos(math.rad(100)) + side * math.sin(math.rad(100))) * 3)
user.actives = { "sword_bash" }
accepted, reason = combat.useSkill(user, 1, dir)
assert(not accepted and reason == "skill.noTarget" and foe.humanoid.Health == 5000, "至近距離でも100度の敵は指定しない")
reset()
user.actives = { "sword_flash" }
user.cooldowns = { [1] = rt.workspace:GetServerTimeNow() - 40 }
user.gcdUntil = 0
assert(combat.useSkill(user, 1, dir))
rt:run(1.2)
assert(foe.humanoid.Health == 4730 and user.root.CFrame.Position.Z < foe.root.CFrame.Position.Z, "一閃タメ2段で3倍・走り抜け")
reset()
foe.root.CFrame = C.new(base + dir * 80)
user.actives = { "sword_flash" }
accepted, reason = combat.useSkill(user, 1, dir)
assert(not accepted and reason == "skill.noTarget" and not user.cooldowns[1], "no target means no cooldown")
assert(user.root.CFrame.Position == base, "敵なし一閃は不発")
reset()
foe.statuses.root = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 }
use("bow_pierce", 2)
assert(foe.humanoid.Health == 4760, "狙撃40の500%アップは6倍で240")
reset()
user.actives = { "bow_repeat" }
user.cooldowns = { [1] = rt.workspace:GetServerTimeNow() - 16 }
assert(combat.useSkill(user, 1, dir))
rt:run(3)
assert(foe.humanoid.Health == 4875, "連射MCT満杯で25×5発")
reset()
user.actives = { "dagger_combo" }
user.cooldowns = { [1] = rt.workspace:GetServerTimeNow() - 40 }
foe.statuses.root = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 }
assert(combat.useSkill(user, 1, dir))
rt:run(2)
-- 11/20 ユーザー決定で足止め中は25から1.2倍（18）へ変更。
assert(foe.humanoid.Health == 4820, "暗殺剣10段・足止め中15×1.2＝18×10")
reset()
user.actives = { "dagger_combo" }
user.cooldowns = { [1] = rt.workspace:GetServerTimeNow() - 40 }
user.stealthUntil = math.huge
assert(combat.useSkill(user, 1, dir))
rt:run(2)
assert(foe.humanoid.Health == 4820, "暗殺剣10段・足止めなし潜伏から15×1.2＝18×10")
reset()
user.actives = { "dagger_combo" }
user.cooldowns = { [1] = rt.workspace:GetServerTimeNow() - 40 }
user.stealthUntil = math.huge
foe.statuses.root = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 }
assert(combat.useSkill(user, 1, dir))
rt:run(2)
assert(foe.humanoid.Health == 4780, "暗殺剣10段・足止め＋潜伏15×1.44＝22×10")
reset()
user.stealthUntil = math.huge
use("dagger_stab", 1.5)
assert(foe.humanoid.Health == 4820 and user.stealthUntil == 0, "潜伏串刺し特大120＋潜伏50%")
reset()
foe.passives = { "dagger_p1" }
foe.humanoid.Health = 4000
local avoided = 0
for _ = 1, 100 do
	local hp = foe.humanoid.Health
	combat.damageEntity(user, foe, weapons.byId.sword_slash, 20)
	if foe.humanoid.Health >= hp then
		avoided += 1
		assert(not foe.statuses.slow, "回避した攻撃の状態異常も無効")
	else
		foe.statuses = {}
	end
end
assert(avoided > 25 and avoided < 75, "物理回避が実際に発生")
assert(combat.basicMetrics(foe.contribution).evades == avoided, "回避の運営計測")
local hp = foe.humanoid.Health
combat.damageEntity(user, foe, weapons.byId.staff_drain, 20)
assert(foe.humanoid.Health == hp - 20, "物理回避では魔法を防げない")
reset()
foe.passives = { "twohand_sword_p1" }
foe.humanoid.MaxHealth = 240
foe.humanoid.Health = 240
combat.damageEntity(user, foe, weapons.byId.sword_slash, 999)
assert(foe.humanoid.Health == 1, "死線の踏ん張りHP1")
combat.damageEntity(user, foe, weapons.byId.sword_slash, 999)
assert(foe.humanoid.Health == 1, "2秒間無敵")
rt:run(2.2)
foe.humanoid.Health = 240
combat.damageEntity(user, foe, weapons.byId.sword_slash, 999)
assert(foe.humanoid.Health == 0, "180秒制限")
reset()
user.passives = { "stealth_p1" }
user.casting = { token = 999, slot = 1, endsAt = rt.workspace:GetServerTimeNow() + 20 }
rt:run(11.2)
assert(not user.model:GetAttribute("Stealthed"), "casting is activity: lurker must not turn an attacking bot invisible")
user.casting = nil
rt:run(11.2)
assert(user.stealthUntil > rt.workspace:GetServerTimeNow(), "10秒静止で潜伏")
rt:run(0.6)
assert(combat.basicMetrics(user.contribution).stealthSeconds > 0.4, "潜伏秒数の運営計測")
hp = user.humanoid.Health
combat.damageEntity(foe, user, weapons.byId.sword_slash, 20)
assert(user.humanoid.Health == hp, "潜伏者は物理を無効")
local physicalStatus = table.clone(weapons.byId.sword_slash)
physicalStatus.status = { kind = "stun", duration = 5 }
combat.damageEntity(foe, user, physicalStatus, 20)
assert(user.humanoid.Health == hp and not user.statuses.stun, "hidden lurker rejects physical damage and its guaranteed stun")
combat.damageEntity(foe, user, weapons.byId.staff_drain, 20)
assert(user.humanoid.Health == hp - 20, "潜伏者も魔法は被弾")
user.stealthUntil = math.huge
user.model:SetAttribute("Stealthed", true)
foe.passives = { "bow_p4" }
assert(combat.canSee(foe, user))
combat.damageEntity(foe, user, weapons.byId.staff_drain, 20)
assert(user.humanoid.Health == hp - 40, "看破からは被弾")
reset()
foe.stats.statusResist = 1
use("stealth_bind", 1)
assert(foe.statuses.root, "影縛りは耐性無視")
user.root.CFrame = C.new(base + V.new(2, 0, 0))
rt:run(0.7)
assert(not foe.statuses.root, "術者移動で影縛り解除")
foe.stats.statusResist = 0
reset()
foe.casting = { token = 9999, slot = 1, endsAt = rt.workspace:GetServerTimeNow() + 20 }
use("stealth_silence", 1)
assert(foe.statuses.silence and foe.statuses.silence.endsAt - rt.workspace:GetServerTimeNow() > 13, "言葉縛り15秒")
reset()
foe.stealthUntil = math.huge
foe.model:SetAttribute("Stealthed", true)
hp = foe.humanoid.Health
use("scripture_light", 2.2)
assert(foe.stealthUntil == 0, "ライトが潜伏を解除")
assert(foe.humanoid.Health == hp - 5 and foe.statuses.blind, "潜伏を解除したライトも5ダメージ・まぶしさ")
reset()
foe.root.CFrame = C.new(base + dir * 6)
use("dagger_poison")
assert(foe.poison, "毒ナイフは必ず毒")
user.passives = { "dagger_p2" }
hp = foe.humanoid.Health
rt:run(3.2)
assert(hp - foe.humanoid.Health >= 100, "毒の達人で1秒ごと")
ally.poison = table.clone(foe.poison)
ally.model:SetAttribute("Poisoned", true)
rt:run(3.7)
assert(not ally.poison, "味方の毒は3秒後に治癒")
reset()
foe.root.CFrame = C.new(base + dir * 70)
ally.root.CFrame = C.new(base - dir * 40)
use("tool_trap", 1.2)
assert(combat.getPlaceablesCount() == 1, "設置物作成")
local p = rt.game.Workspace.Placeables:GetChildren()[1]
-- 2026-10-20 会社：作動は2回、トラばさみのダメージは半分（低20×0.5=10×3回）
assert(p and p:GetAttribute("Activations") == 2, "作動回数2")
foe.root.CFrame = C.new(p.CFrame.Position + V.new(0, 3, 0))
hp = foe.humanoid.Health
rt:run(2.7)
assert(hp - foe.humanoid.Health == 30 and p:GetAttribute("Activations") == 1, "1回作動は10×3、設置物は残る")
assert(foe.statuses.root.endsAt <= rt.workspace:GetServerTimeNow() + 1, "3発で足止めを5秒へ延長せず、作動開始から3秒")
assert(combat.basicMetrics(user.contribution).placeActivations == 1, "設置物の作動回数を計測")
foe.root.CFrame = C.new(base + dir * 70)
-- 2026-10-20 会社：キャラ・象徴・ほかの罠の近くには置けない
do
	user.actives = { "trap_ice" }
	user.cooldowns = {}
	user.gcdUntil = 0
	local ok, why = combat.useSkill(user, 1, dir)
	assert(not ok and why == "skill.placeBlocked", "ほかの罠の近くには置けない")
	assert(not user.cooldowns[1] or user.cooldowns[1] <= rt.workspace:GetServerTimeNow(), "置けなかったらクールタイムを使わない")
	combat.graceMovement(user.model, 5)
	user.root.CFrame = C.new(user.root.CFrame.Position + V.new(30, 0, 0))
	rt:run(0.1)
	foe.root.CFrame = C.new(user.root.CFrame.Position + dir * 10.8)
	user.gcdUntil = 0
	ok, why = combat.useSkill(user, 1, dir)
	assert(not ok and why == "skill.placeBlocked", "キャラの足元には置けない")
	foe.root.CFrame = C.new(base + dir * 70)
end
for _ = 1, 3 do
	use("trap_ice", 1.2)
end
-- 同じ種類は1個まで（置き直すと古いほうが消える）。トラばさみと合わせて2個
assert(combat.getPlaceablesCount() == 2, "同種は1個、別種は別枠")
rt:run(61)
assert(combat.getPlaceablesCount() == 0, "60秒で撤去")
reset()
foe.root.CFrame = C.new(base + dir * 70)
ally.root.CFrame = C.new(base - dir * 40)
user.passives = { "trap_p1", "trap_p2" }
for i = 1, 4 do
	combat.graceMovement(user.model, 10)
	user.root.CFrame = C.new(base + V.new(i * 8, 0, 0))
	use("trap_ice", 1.2)
	local placed = rt.workspace.Placeables:GetChildren()
	local newest = placed[#placed]
	assert(combat.trapBlocked(user, weapons.byId.trap_ice, newest.CFrame.Position + V.new(1, 0, 0)), "名人でも残る同種罠の近くは禁止")
end
assert(combat.getPlaceablesCount() == 2, "名人は同種2個")
for _, placed in rt.game.Workspace.Placeables:GetChildren() do
	assert(placed:GetAttribute("Activations") == 4, "品質で4回作動")
end
rt:run(61)
assert(combat.getPlaceablesCount() == 2, "品質で寿命180秒")
combat.clearAll()
assert(combat.getPlaceablesCount() == 0, "試合終了で設置物を撤去")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))

reset()
local stats = loadout.computeStats({ "onehand_sword_p1", "onehand_sword_p3" })
assert(stats.maxHp == rt.requireInstance(shared.Config).Character.BaseHp * 1.4, "剣士の守りと呼吸法のHP増加")
user.passives = { "onehand_sword_p4" }
user.humanoid.Health = 2500
user.actives = { "sword_slash" }
combat.updateLoadout(user, user.actives, user.passives)
user.humanoid.MaxHealth = 5000
user.humanoid.Health = 2500
user.cooldowns[1] = rt.workspace:GetServerTimeNow() + 20
rt:run(2.5)
-- 2026-10-20 会社：止まって・攻撃を受けず・技を使わない状態が5秒続いてから回復
assert(user.humanoid.Health == 2500, "瞑想は5秒たつまで回復しない")
assert(user.cooldowns[1] - rt.workspace:GetServerTimeNow() < 17.3, "瞑想のCT20%は止まっていれば効く")
rt:run(4.5)
assert(user.humanoid.Health >= 2600, "5秒後から瞑想の回復")
do
	local before = user.humanoid.Health
	combat.damageEntity(foe, user, { id = "test_hit", damage = 1, damageType = "magic", element = "none" } :: any, 1)
	rt:run(3)
	assert(user.humanoid.Health <= before, "攻撃を受けると瞑想の回復は止まり、また5秒待つ")
end
reset()
user.passives = { "twohand_sword_p2" }
use("sword_spin", 0.3)
local before = user.humanoid.Health
combat.damageEntity(foe, user, weapons.byId.staff_drain, 100)
assert(before - user.humanoid.Health == 50, "移動攻撃後3秒の50%軽減")
reset()
user.passives = { "twohand_sword_p3" }
user.humanoid.Health = 2500
local extra1 = entity("Area1", "B", base + dir * 5 + V.new(2, 0, 0))
local extra2 = entity("Area2", "B", base + dir * 7 - V.new(2, 0, 0))
use("sword_spin", 0.3)
assert(user.humanoid.Health == 2850, "同一範囲技が3体に命中すると7%回復")
combat.unregister(extra1.model)
combat.unregister(extra2.model)
extra1.model:Destroy()
extra2.model:Destroy()
reset()
user.passives = { "dagger_p3" }
foe.damageBuffLayers[foe] = { value = 0.2, endsAt = rt.workspace:GetServerTimeNow() + 100 }
for _ = 1, 80 do
	combat.damageEntity(user, foe, weapons.byId.sword_slash, 1)
	if user.damageBuff > 0 then
		break
	end
end
assert(user.damageBuff == 0.2 and not next(foe.damageBuffLayers), "強化を一つ奪い残り時間を保持")
reset()
user.passives = { "stealth_p2", "stealth_p4" }
use("stealth_bind", 0.7)
local before = foe.humanoid.Health
user.root.CFrame = C.new(base + V.new(3, 0, 0))
rt:run(3.5)
assert(foe.statuses.root and foe.humanoid.Health == before - 10, "影移動は拘束を維持し暴れる影が3秒ごと10ダメージ")
reset()
user.humanoid.Health = 4000
local score = user.contribution.support
use("staff_heal", 3.2)
assert(user.contribution.support >= score + 45, "13.2の自己回復もHへ加算")
assert(combat.updateLoadout(user, { "bow_pierce" }, { "bow_p4" }), "装備変更")
assert(user.model:GetAttribute("TrueSight"), "装備変更で看破を更新")
assert(combat.updateLoadout(user, { "bow_pierce" }, {}), "装備解除")
assert(not user.model:GetAttribute("TrueSight"), "看破を外すと複製属性も解除")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))

reset()
user.passives = { "bow_p2" }
foe.actives = { "staff_fireball" }
foe.controlHistory = {}
foe.controlSources = {}
foe.controlAt = rt.workspace:GetServerTimeNow()
local credit = user.contribution.support
for i = 1, 200 do
	foe.casting = { token = i, slot = 1, endsAt = rt.workspace:GetServerTimeNow() + 100 }
	combat.damageEntity(user, foe, weapons.byId.bow_repeat, 1)
end
assert(user.contribution.support == credit + 100, "詠唱妨害5点、同一対象10秒10点上限")
foe.casting = nil

reset()
foe.root.CFrame = C.new(base + dir * 42) -- ソニックブーム：射程45（2026-10-22 会社）
user.actives = { "sword_cross" }
user.cooldowns = { [1] = rt.workspace:GetServerTimeNow() - 12 }
assert(combat.useSkill(user, 1, dir), "タメたウィンドカッター")
rt:run(0.3)
assert(foe.humanoid.Health == 4950, "タメた波動は射程45・威力50")

reset()
foe.root.CFrame = C.new(base + dir * 8 + V.new(0, 6, 0))
use("greatsword_howl", 0.8)
assert(user.model:GetAttribute("TornadoCharge") == 1, "物理遠距離のハウリングは高台へ届き、物理技命中として1カウント")
reset()
local health = foe.humanoid.Health
use("stealth_bind", 0.7)
assert(foe.humanoid.Health == health and user.model:GetAttribute("ShadowActive"), "shadow bind applies control with exactly zero damage")
local dot = table.clone(weapons.byId.dagger_poison)
dot.tickDamage, dot.poison, dot.mechanic = true, nil, nil
combat.damageEntity(foe, user, dot, 10)
assert(user.model:GetAttribute("ShadowActive"), "status damage does not release the caster's shadow bind")
combat.damageEntity(foe, user, weapons.byId.sword_bash, 10)
assert(not user.model:GetAttribute("ShadowActive") and foe.statuses.root == nil, "direct damage releases the caster and target immediately")
reset()
user.passives = { "stealth_p2" }
use("stealth_bind", 0.7)
use("sword_slash", 0.1)
assert(not user.model:GetAttribute("ShadowActive"), "an active skill releases bind even with shadow movement")
reset()
local stuns = 0
combat.damageEntity(user, foe, weapons.byId.stealth_pin, 0)
assert(not foe.statuses.stun, "Shadow Pin requires existing movement control")
foe.passives = { "dagger_p1" }
for _ = 1, 100 do
	foe.statuses = { slow = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 } }
	combat.damageEntity(user, foe, weapons.byId.stealth_pin, 0)
	if foe.statuses.stun then
		stuns += 1
	end
end
assert(stuns == 100 and not user.model:GetAttribute("ShadowActive"), "shadow pin guarantees stun on controlled foes without binding its caster")
foe.stats.statusResist = 1
foe.statuses = { slow = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 } }
for _ = 1, 30 do
	combat.damageEntity(user, foe, weapons.byId.stealth_pin, 0)
end
assert(
	foe.statuses.stun and foe.statuses.stun.endsAt - rt.workspace:GetServerTimeNow() == 3,
	"shadow pin ignores full resistance and lasts exactly three seconds"
)
foe.stats.statusResist = 0
foe.passives = {}
for _, finisher in { "dagger_combo", "dagger_stab" } do
	reset()
	use("stealth_bind", 0.7)
	use("stealth_pin", 0.3)
	assert(user.model:GetAttribute("ShadowActive") and foe.statuses.stun, "bind survives the pin combo")
	user.actives, user.cooldowns, user.gcdUntil = { finisher }, {}, 0
	assert(combat.useSkill(user, 1, dir))
	rt:run(weapons.byId[finisher].castTime * 0.5)
	assert(user.model:GetAttribute("ShadowActive") and foe.statuses.root, "bind remains throughout finisher casting")
	rt:run(weapons.byId[finisher].castTime + 0.4)
	assert(not user.model:GetAttribute("ShadowActive"), "finisher releases the bind on attack")
	-- 11/20 ユーザー決定：暗殺剣の足止め中は25から15×1.2＝18へ。
	assert(foe.humanoid.Health == 5000 - (if finisher == "dagger_combo" then 18 else 45), "combo deals the expected finisher damage")
	reset()
	use("stealth_hide", 0.1)
	user.actives, user.cooldowns, user.gcdUntil = { finisher }, {}, 0
	assert(combat.useSkill(user, 1, dir))
	rt:run(weapons.byId[finisher].castTime * 0.5)
	assert(user.model:GetAttribute("Stealthed"), "finisher preserves stealth during casting")
	rt:run(weapons.byId[finisher].castTime + 0.4)
	assert(not user.model:GetAttribute("Stealthed") and foe.humanoid.Health < 5000, "stealth finisher releases and hits")
end
reset()
use("stealth_bind", 0.7)
use("stealth_pin", 0.3)
local behind = foe.root.CFrame.Position - foe.root.CFrame.LookVector * 3
use("stealth_step", 0.1)
assert((user.root.CFrame.Position - behind).Magnitude < 0.1, "Shadow Step moves directly behind the pinned foe")
assert(foe.statuses.root and foe.statuses.root.endsAt - rt.workspace:GetServerTimeNow() > 2.8, "Shadow Step roots for three seconds")
reset()
use("stealth_step", 0.3)
assert(foe.statuses.root, "normal Shadow Step projectile also roots its target")
reset()
local offset = #rt:remoteFired("Fx")
foe.casting = { token = 9999, slot = 1, endsAt = rt.workspace:GetServerTimeNow() + 20 }
use("stealth_silence", 0.7)
assert(not user.model:GetAttribute("ShadowActive"), "Word Bind is independent of Shadow Bind")
for i, event in rt:remoteFired("Fx") do
	assert(i <= offset or event.args[1].t ~= "basicShadowLink", "Word Bind never emits a tether line")
end
assert(weapons.byId.stealth_hide.cooldown == 15 and weapons.byId.dagger_combo.damage == 15, "updated hide cooldown and assassination baseline")
for stage = 0, 3 do
	reset()
	user.actives = { "dagger_throw" }
	user.cooldowns = { [1] = rt.workspace:GetServerTimeNow() - stage / 3 * weapons.byId.dagger_throw.mct }
	local first = #rt:remoteFired("Fx")
	assert(combat.useSkill(user, 1, dir))
	rt:run(0.05)
	local knives = 0
	for i, event in rt:remoteFired("Fx") do
		if i > first and event.args[1].t == "proj" and event.args[1].weapon == "dagger_throw" then
			knives += 1
		end
	end
	assert(knives == 1 + math.floor(stage / 3 * 2 + 1e-7), "knife count follows MCT " .. stage)
end
-- A target in front used to attract every scattered arrow back onto the same direction.
for stage = 0, 4 do
	reset()
	foe.root.CFrame = C.new(base + dir * 30)
	user.actives = { "bow_quick" }
	user.cooldowns = { [1] = rt.workspace:GetServerTimeNow() - stage / 4 * weapons.byId.bow_quick.mct }
	local first = #rt:remoteFired("Fx")
	assert(combat.useSkill(user, 1, dir), "barrage can fire")
	rt:run(weapons.byId.bow_quick.castTime + 2.1)
	local arrows = 0
	for i, event in rt:remoteFired("Fx") do
		local fx = event.args[1]
		if i > first and fx.t == "proj" and fx.weapon == "bow_quick" then
			local bands = math.min(5, 3 + stage * 3)
			local band = arrows % bands
			arrows += 1
			local angle = math.deg(math.atan2(fx.dir.X, -fx.dir.Z))
			assert(
				angle >= -25 + band * (50 / bands) - 0.001 and angle <= -25 + (band + 1) * (50 / bands) + 0.001,
				"enemy cannot pull an arrow out of its fan band"
			)
		end
	end
	assert(arrows == 3 + stage * 3, "barrage count follows MCT " .. stage)
end
assert(weapons.byId.bow_quick.aim == "facing", "barrage bypasses projectile aim correction")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("会社基本職：51/40・タメ段数・影縛り解除・影縫い耐性・潜伏・乱れ撃ちの非補正扇状連射 OK")
