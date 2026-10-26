--!strict
-- 2026-10-16会社決定。段階の実数はConfig.CompanyCombatに集約する。
local Config = require("../Config")
local Types = require("./Types")
local C = Config.CompanyCombat
local list: { Types.Weapon } = {}
local function add(
	id: string,
	name: string,
	en: string,
	system: string,
	mechanic: string,
	element: string,
	power: string,
	cast: string,
	cooldown: string,
	desc: string,
	english: string
)
	local w: Types.Weapon = {
		id = id,
		name = name,
		category = if system == "twohand_staff" then "greatstaff" else "staff",
		system = system,
		kind = "self",
		aim = "facing",
		damage = C.Power[power] or 0,
		castTime = C.Cast[cast],
		cooldown = C.Cooldown[cooldown],
		range = C.Range,
		rarity = 1,
		source = "gacha",
		description = desc,
		damageType = "magic",
		element = element,
		mechanic = mechanic,
		englishName = en,
		englishDescription = english,
	}
	if system == "prayer" or (system == "scripture" and mechanic ~= "light") then
		w.damage = 0
	end
	table.insert(list, w)
end
add(
	"staff_fireball",
	"ファイヤーボール",
	"Fireball",
	"onehand_staff",
	"fireball",
	"fire",
	"low",
	"upperLow",
	"shortest",
	"炎の玉。タメ0は単体、最大3段で着弾範囲拡大。30%で火傷。",
	"A fireball: single target without charge, wider impact up to 3 charges. 30% burn chance."
)
add(
	"staff_wind",
	"ウィンドランス",
	"Wind Lance",
	"onehand_staff",
	"wind",
	"wind",
	"minimum",
	"fastest",
	"shortest",
	"前方の短く広い風の槍。相手を押し飛ばす。",
	"A short, wide wind lance pushes enemies backwards, including off ledges."
)
add(
	"staff_drain",
	"ソウルドレイン",
	"Soul Drain",
	"onehand_staff",
	"drain",
	"dark",
	"low",
	"medium",
	"medium",
	"敵1体に闇の魔法。実際に与えたダメージ分、自分を回復。",
	"Dark magic hits one enemy and restores your HP by the actual damage dealt."
)
add(
	"staff_ice",
	"フローズンマジック",
	"Frozen Magic",
	"onehand_staff",
	"freeze",
	"water",
	"minimum",
	"low",
	"medium",
	"単体の氷弾。50%で5秒氷結。被弾で割れる。",
	"An ice projectile with a 50% chance to freeze for 5 seconds. Damage breaks the ice."
)
add(
	"staff_missile",
	"マジックミサイル",
	"Magic Missile",
	"onehand_staff",
	"missile",
	"none",
	"minimum",
	"fastest",
	"medium",
	"魔法の矢。タメ1段で1発、最大6段で6発。",
	"Magic arrows: 1 shot when ready, up to 6 shots with 6 charges."
)
add(
	"gstaff_meteor",
	"メテオ",
	"Meteor",
	"twohand_staff",
	"meteor",
	"fire",
	"upperLow",
	"longest",
	"medium",
	"タメ1段で隕石1個、最大6段で6個。各隕石が中範囲へ30ダメージを3回与える。",
	"Up to 6 charged meteors strike random positions. Each deals three upper-low hits in a medium area."
)
add(
	"gstaff_quake",
	"アースクエイク",
	"Earthquake",
	"twohand_staff",
	"quake",
	"earth",
	"minimum",
	"longest",
	"huge",
	"0.5秒ごと10回。大範囲と中心で威力・移動不可・スタン確率が変化。",
	"10 pulses every 0.5 seconds. The center deals more damage and has stronger root and stun chances."
)
add(
	"gstaff_explosion",
	"エクスプロージョン",
	"Explosion",
	"twohand_staff",
	"explosion",
	"dark",
	"upperMedium",
	"large",
	"large",
	"敵1体に白い爆発。30%で即死。相手への予告印なし。",
	"A white explosion directly hits one enemy with a 30% instant-death chance. No target warning."
)
add(
	"gstaff_thunder",
	"召雷",
	"Thunderstorm",
	"twohand_staff",
	"thunder",
	"wind",
	"low",
	"huge",
	"huge",
	"見えている敵や象徴から最大3体に、10連打の雷を落とす。狙った相手が遠ざかっても雷は途切れない。",
	"Strike up to three visible foes or the symbol with ten rapid lightning hits. Once selected, targets remain struck even if they move away."
)
add(
	"gstaff_water",
	"ウォーターキャノン",
	"Water Cannon",
	"twohand_staff",
	"water",
	"water",
	"medium",
	"medium",
	"medium",
	"1秒間続く、一直線に貫通する水流。",
	"A piercing straight stream of water lasting 1 second."
)
add(
	"staff_heal",
	"ヒーリング",
	"Healing",
	"prayer",
	"healing",
	"light",
	"medium",
	"medium",
	"medium",
	"自分を回復。最大3段のタメで味方への範囲が広がる。",
	"Heal yourself. Up to 3 charges expand the area to nearby allies."
)
add(
	"staff_sanctuary",
	"サンクチュアリ",
	"Sanctuary",
	"prayer",
	"sanctuary",
	"light",
	"tiny",
	"large",
	"large",
	"少し前に緑の領域。味方を1秒ごと10回回復。",
	"Create a green sanctuary ahead, healing allies once per second for 10 ticks."
)
add(
	"staff_purify",
	"祝福",
	"Benediction",
	"prayer",
	"purify",
	"light",
	"none",
	"medium",
	"medium",
	"自分と広い範囲の味方の状態異常を1つ治す。毒と即死は治せない。",
	"Remove one ailment from yourself and allies in a wide area, excluding poison and instant death."
)
add(
	"prayer_link",
	"ソウルリンク",
	"Soul Link",
	"prayer",
	"link",
	"light",
	"tiny",
	"low",
	"medium",
	"味方1体と緑の光の線でつなぎ、双方を1秒ごと30秒回復。線は2本まで。離れると切れる。",
	"Link an ally with a green light beam and heal both every second for 30 seconds. Up to 2 links; distance breaks a link."
)
add(
	"prayer_quick",
	"クイックヒール",
	"Quick Heal",
	"prayer",
	"quick",
	"light",
	"low",
	"fastest",
	"low",
	"狙った方向の味方1体を素早く回復。",
	"Quickly heal one ally in the aimed direction."
)
add(
	"scripture_barrier",
	"ホーリーバリア",
	"Holy Barrier",
	"scripture",
	"barrier",
	"light",
	"none",
	"low",
	"huge",
	"自分中心の中範囲で3秒間、物理・魔法を防ぐ。その間は行動不可。",
	"Block physical and magical attacks in a medium dome for 3 seconds. You cannot act during it."
)
add(
	"scripture_bless",
	"ブレス",
	"Bless",
	"scripture",
	"bless",
	"light",
	"none",
	"low",
	"medium",
	"味方1体のダメージと回復を3分間20%アップ。",
	"Increase one ally's physical and magical damage and healing by 20% for 3 minutes."
)
add(
	"scripture_light",
	"ライト",
	"Light",
	"scripture",
	"light",
	"light",
	"tiny",
	"low",
	"large",
	"周囲の暗闇を解除し、潜伏を見破る。敵に5ダメージを与え、5秒間まぶしくする。",
	"Dispel nearby darkness and reveal stealth. Deal 5 damage and blind enemies for 5 seconds."
)
add(
	"scripture_guard",
	"ホーリーガード",
	"Holy Guard",
	"scripture",
	"guard",
	"light",
	"none",
	"low",
	"large",
	"味方1体の受ける物理ダメージを30秒間30%減。",
	"One ally takes 30% less physical damage for 30 seconds."
)
add(
	"scripture_fast",
	"ファストキャスト",
	"Fast Cast",
	"scripture",
	"fast",
	"light",
	"none",
	"none",
	"low",
	"味方1体の次の詠唱を60%短くする。",
	"Shorten one ally's next cast by 60%."
)
for _, w in list do
	local m = w.mechanic
	if m == "fireball" or m == "freeze" or m == "drain" or m == "missile" then
		w.kind, w.aim, w.speed = "projectile", "assist", C.ProjectileSpeed
	elseif m == "meteor" or m == "quake" or m == "sanctuary" then
		w.kind, w.aim, w.radius = "ground", "ground", C.MediumRadius
	end
	if m == "sanctuary" then
		w.range = C.SanctuaryRange
	end
	if m == "wind" then
		w.kind, w.range, w.angle, w.knockback = "melee", C.WindRange, C.WindAngle, C.WindPush
	end
	if m == "meteor" then
		w.meteorCount, w.meteorDuration, w.meteorFallSeconds, w.meteorImpactRadius = 1, C.MeteorDuration, C.MeteorFall, C.MediumRadius
		w.radius = C.LargeRadius
	end
	-- 2026-10-20 会社：マジシャンの威力の調整
	if m == "fireball" or m == "drain" or m == "wind" or m == "freeze" then
		w.damage *= 1.5
	elseif m == "missile" then
		w.damage *= 1.2
	elseif m == "explosion" then
		w.damage = 80
	elseif m == "water" then
		w.damage = C.WaterPower
	end
	if m == "link" then
		w.cooldown = C.LinkCooldown
	end
end
return list
