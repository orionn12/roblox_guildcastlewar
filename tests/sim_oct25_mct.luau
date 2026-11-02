--!strict
-- 10/25会社決定：段廃止、連続MCT、技ID単位の復活・装備変更、死後のCT加速。
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local timing = rt.requireInstance(shared.SkillTiming)
local weapons = rt.requireInstance(shared.Data.Weapons)
local locale = rt.requireInstance(shared.Locale)
assert(locale.t("detail.cast", { n = 0.5599999999999999 }, "ja"):find("0.56", 1, true), "小数誤差を丸めて表示")
local rules = rt.requireInstance(shared.SkillRules)
local fs = require("@lune/fs")
local documentPath = require("@lune/process").env.GCW_DESIGN_DOCUMENT
assert(documentPath and documentPath ~= "", "検査対象の正本をGCW_DESIGN_DOCUMENTで指定してください")
local document = fs.readFile(documentPath)
local byName = {}
for _, w in weapons.list do
	byName[w.name] = w
end
local compared = 0
for line in document:gmatch("[^\n]+") do
	local cells = string.split(line, "|")
	if #cells == 10 and tonumber(cells[2]:match("^%s*(%d+)%s*$")) then
		local name = cells[3]:match("^%s*(.-)%s*$")
		local w = byName[name]
		assert(w, "設計書の技が存在する: " .. name)
		assert(w.castTime == tonumber(cells[5]:match("[%d.]+")) and w.cooldown == tonumber(cells[6]), name .. " 詠唱・CTが設計書と一致")
		if w.mechanic ~= "tornado" then
			assert(w.mct == (tonumber(cells[7]) or 0), name .. " MCTが設計書と一致")
		end
		compared += 1
	end
end
assert(compared == 51, "設計書全51技を数値照合")
local V, C = R.Vector3.new, R.CFrame.new
local dir, origin = V(0, 0, -1), V(0, 4, -100)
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
local function create(name, guild, pos, contribution)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	p.Character:PivotTo(C(pos))
	return combat.register(
		p.Character,
		{ player = p, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true, contribution = contribution }
	)
end
local caster = create("MCT", "A", origin)
local foe = create("Target", "B", origin + dir * 10)
foe.humanoid.MaxHealth, foe.humanoid.Health = 10000, 10000
for _, w in weapons.list do
	assert(document:find(locale.weaponDesc(w.id, "ja"), 1, true), w.id .. " ゲーム内説明本文を設計書にも記載")
	assert(w.mct ~= nil and w.chargeMax == nil and w.chargeSeconds == nil, w.id .. " uses continuous MCT")
	for _, lang in { "ja", "en" } do
		local description = locale.weaponDetail(w.id, lang)
		assert(not description:find("タメ") and not description:find("charge stage") and not description:find("999999"), w.id .. " current description")
	end
end
for _, passive in rt.requireInstance(shared.Data.Passives).list do
	assert(document:find(locale.passiveDesc(passive.id, "ja"), 1, true), passive.id .. " パッシブ説明全文を設計書にも記載")
end
for _, id in { "staff_missile", "gstaff_meteor", "bow_quick", "bow_repeat", "dagger_combo", "dagger_throw" } do
	local w = weapons.byId[id]
	for _, ratio in { 0, 0.01, 0.499, 0.5, 0.999, 1 } do
		local prepared = timing.prepare(w, ratio)
		assert(prepared.hitCount == w.countMin + math.floor(ratio * (w.countMax - w.countMin) + 1e-7), id)
	end
end
assert(timing.prepare(weapons.byId.staff_fireball, 0.5).radius == 2.5, "火球の半径は連続値")
assert(timing.prepare(weapons.byId.staff_heal, 0.5).radius == 5, "回復の半径は連続値")
assert(timing.prepare(weapons.byId.sword_flash, 0.5).damage == 180, "一閃の威力は連続値")
assert(rules.range(timing.prepare(weapons.byId.sword_cross, 0.999)) > 59, "満杯直前まで連続して前方へ伸長")
assert(rules.range(timing.prepare(weapons.byId.sword_cross, 1)) == 60, "満杯時の扇の先端は60")
assert(timing.ratio(weapons.byId.sword_tornado, 10, 9, 9) == 0, "CT中は竜巻ゲージなし")
assert(timing.prepare(weapons.byId.sword_tornado, 0).hitCount == 1, "CT明けは1ヒット")
assert(combat.updateLoadout(caster, { "dagger_throw", "sword_tornado", "sword_slash" }, {}))
assert(combat.useSkill(caster, 1, dir))
local bank = caster.skillClock
local ready = bank.ready.dagger_throw
rt:run(0.8)
bank.tornado = 0
combat.damageEntity(caster, foe, weapons.byId.sword_slash, 1)
assert(bank.tornado == 1, "物理命中は竜巻の追加1ヒット")
local dot = table.clone(weapons.byId.sword_slash)
dot.tickDamage = true
combat.damageEntity(caster, foe, dot, 1)
combat.damageEntity(caster, foe, weapons.byId.staff_drain, 1)
assert(bank.tornado == 1, "継続ダメージと魔法では増えない")
assert(combat.updateLoadout(caster, { "sword_tornado", "dagger_throw" }, {}))
assert(caster.cooldowns[2] == ready and bank.tornado == 1, "スロット移動でCT・命中ゲージを維持")
assert(not combat.useSkill(caster, 2, dir), "装備切替でCTを踏み倒せない")
-- 同じプレイヤーの次のキャラにも技の時計を渡す。
local player, contribution = caster.player, caster.contribution
caster.humanoid.Health = 0
rt:run(0.2)
player:LoadCharacterAsync()
player.Character:PivotTo(C(origin))
caster = combat.register(player.Character, {
	player = player,
	name = "MCT",
	guildId = "A",
	actives = { "dagger_throw", "sword_tornado" },
	passives = {},
	noProtection = true,
	contribution = contribution,
})
assert(caster.cooldowns[1] == ready and caster.skillClock == bank and bank.tornado == 1, "復活しても同じ技の時計")
rt:run(math.max(0, ready - rt.workspace:GetServerTimeNow()) + 4)
local ratio = timing.ratio(weapons.byId.dagger_throw, caster.cooldowns[1], rt.workspace:GetServerTimeNow())
assert(
	ratio >= 0.499 and ratio <= 0.52,
	"死後・復活後もMCTは時間どおり: " .. tostring(ratio) .. "/" .. tostring(ready) .. "/" .. tostring(caster.cooldowns[1])
)
local first = #rt:remoteFired("Fx")
assert(combat.useSkill(caster, 1, dir))
rt:run(0.04)
local knives, centered = 0, false
for i, event in rt:remoteFired("Fx") do
	local fx = event.args[1]
	if i > first and fx.t == "proj" then
		knives += 1
		centered = centered or fx.dir:Dot(dir) > 0.999
	end
end
assert(knives == 2 and centered, "50%MCTは2本、中心の1本は照準方向")
assert(timing.ratio(weapons.byId.dagger_throw, caster.cooldowns[1], rt.workspace:GetServerTimeNow()) == 0, "使用時ゲージ全消費")
-- 死亡中のパッシブ加速は生存tickへ依存しない。
combat.updateLoadout(caster, { "trap_ice" }, { "trap_p1" })
caster.gcdUntil = 0
assert(combat.useSkill(caster, 1, -dir))
local before = caster.cooldowns[1]
caster.humanoid.Health = 0
rt:run(2)
assert(bank.ready.trap_ice < before - 0.55, "死後も設置物名人のCT30%加速")
assert(bank.ready.dagger_throw <= before, "外した技も時計を維持")
player:LoadCharacterAsync()
player.Character:PivotTo(C(origin))
caster = combat.register(player.Character, {
	player = player,
	name = "MCT",
	guildId = "A",
	actives = { "staff_fireball", "staff_ice" },
	passives = { "twohand_staff_p4" },
	noProtection = true,
	contribution = contribution,
})
local t = rt.workspace:GetServerTimeNow()
caster.cooldowns[1], caster.cooldowns[2] = t + 10, t + 10
caster.humanoid.Health = 0
rt:run(2)
assert(bank.ready.staff_fireball < t + 9.65, "死亡中も魔法狂いのCT20%加速")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 10/25 continuous MCT, per-skill persistence, dead cooldown progress and descriptions")
