--!strict
-- 2026-10-17 会社決定。旧IDは同じ系統に残し保存を引き継ぐ。
local Types = require("./Types")
local C = require("../Config").CompanyCombat
local list: { Types.Weapon } = {}
local function add(
	id: string,
	name: string,
	en: string,
	system: string,
	mechanic: string,
	power: string,
	cast: string,
	cooldown: string,
	kind: Types.SkillKind,
	range: number,
	desc: string,
	english: string
)
	local w: Types.Weapon = {
		id = id,
		name = name,
		englishName = en,
		system = system,
		mechanic = mechanic,
		damage = C.Power[power] or 0,
		castTime = C.Cast[cast] or 0,
		cooldown = C.Cooldown[cooldown] or 6,
		kind = kind,
		aim = if kind == "place" then "ground" elseif kind == "projectile" then "assist" else "facing",
		range = range,
		angle = 100,
		radius = if kind == "place" then 5 else nil,
		speed = 95,
		damageType = if system == "bow" or system == "trap" or system == "stealth" then "physical_ranged" else "physical_melee",
		element = "none",
		category = if system == "bow" then "bow" elseif system == "trap" then "tool" elseif system == "dagger" or system == "stealth" then "dagger" else "sword",
		rarity = 1,
		source = "gacha",
		description = desc,
		englishDescription = english,
	}
	table.insert(list, w)
end
add(
	"sword_flash",
	"一閃",
	"Flash Slash",
	"onehand_sword",
	"flash",
	"large",
	"low",
	"large",
	"melee",
	9,
	"目の前の1体を走り抜け斬る。敵がいないと不発。タメ2段で威力最大3倍。",
	"Run through one nearby foe. Fails without a target. Two charge stages, up to triple damage."
)
add(
	"sword_slash",
	"払い切り",
	"Sweeping Cut",
	"onehand_sword",
	"sweep",
	"low",
	"none",
	"low",
	"melee",
	9,
	"扇状に斬り、5秒間鈍足。",
	"Sweep a frontal arc and slow foes for 5 seconds."
)
add(
	"sword_rush",
	"踏み込み切り",
	"Advancing Cut",
	"onehand_sword",
	"advance",
	"low",
	"none",
	"medium",
	"dash",
	16,
	"1体の前へ踏み込み1秒間移動不可。壁・柵・高台を越えられない場合は不発。",
	"Step in front of one foe and root for 1 second. Fails across walls, fences or elevation."
)
add(
	"sword_bash",
	"強打",
	"Heavy Blow",
	"onehand_sword",
	"bash",
	"medium",
	"none",
	"medium",
	"melee",
	9,
	"1体に振り下ろし、50%で3秒スタン。",
	"Strike one foe; 50% chance to stun for 3 seconds."
)
add(
	"sword_tornado",
	"竜巻",
	"Tornado",
	"onehand_sword",
	"tornado",
	"low",
	"none",
	"medium",
	"melee",
	22,
	"物理の技が1回当たるごとに1段（複数に当たればその数だけ）、最大10段。前方の敵へ段数分攻撃して全消費。",
	"Gain one stage per physical hit (more targets, more stages), up to 10. Spend all stages on repeated line hits."
)
add(
	"greatsword_howl",
	"ハウリング",
	"Howling",
	"twohand_sword",
	"howl",
	"none",
	"none",
	"medium",
	"melee",
	18,
	"大きな扇状に30%で詠唱妨害、10%で3秒スタン。",
	"Wide cone: 30% casting interruption and 10% chance of a 3-second stun."
)
add(
	"sword_cross",
	"ウィンドカッター",
	"Wind Cutter",
	"twohand_sword",
	"wind_cutter",
	"medium",
	"none",
	"medium",
	"melee",
	12,
	"中範囲を斬り押し飛ばす。タメ1段で前方に波動が伸びる。",
	"Sweep and push foes. One charge stage extends a frontal cutting wave."
)
add(
	"sword_spin",
	"大旋風",
	"Great Whirlwind",
	"twohand_sword",
	"whirlwind",
	"medium",
	"none",
	"medium",
	"dash",
	24,
	"回転しながら前進し進路を斬る。移動を伴う攻撃。",
	"Advance while spinning and cut along the path. A movement attack."
)
add(
	"greatsword_slam",
	"アースインパクト",
	"Earth Impact",
	"twohand_sword",
	"slam",
	"large",
	"none",
	"large",
	"melee",
	10,
	"周囲に大ダメージ。30%で3秒スタン、60%で3秒移動不可。",
	"Slam nearby foes: 30% stun and 60% root for 3 seconds."
)
add(
	"sword_thrust",
	"地裂斬",
	"Earth Splitter",
	"twohand_sword",
	"earth_split",
	"medium",
	"none",
	"medium",
	"melee",
	28,
	"前方の貫通衝撃。20%で3秒スタン、50%で3秒移動不可。",
	"Piercing ground line: 20% stun and 50% root for 3 seconds."
)
add(
	"bow_quick",
	"乱れ撃ち",
	"Arrow Barrage",
	"bow",
	"barrage",
	"low",
	"low",
	"low",
	"projectile",
	48,
	"タメ最大4段。狙った方向へ1段につき5発、最大20発の矢を扇状にばらけさせて連射。",
	"Up to four charge stages. Fire five scattered arrows per stage, up to 20, in a fan toward your chosen direction."
)
add(
	"bow_pierce",
	"狙撃",
	"Snipe",
	"bow",
	"snipe",
	"medium",
	"low",
	"medium",
	"projectile",
	58,
	"鈍足・移動不可・スタン・氷結中の敵には威力500%アップ。",
	"Deal 500% extra damage to slowed, rooted, stunned or frozen foes."
)
add(
	"bow_repeat",
	"連射",
	"Rapid Shot",
	"bow",
	"rapid_shot",
	"medium",
	"low",
	"low",
	"projectile",
	48,
	"タメ1段で1発、最大4段で4発の矢を単体へ連射。",
	"One arrow per charge stage, up to four successive arrows at one target."
)
add(
	"bow_snare",
	"引き寄せ矢",
	"Pull Arrow",
	"bow",
	"pull_arrow",
	"minimum",
	"none",
	"medium",
	"projectile",
	45,
	"敵を自分の前へ引き寄せる。柵を越えない。40%で3秒スタン。",
	"Pull a foe in front of you without crossing fences. 40% stun for 3 seconds."
)
add(
	"bow_charge",
	"チャージアロー",
	"Charge Arrow",
	"bow",
	"charge_arrow",
	"medium",
	"none",
	"low",
	"projectile",
	48,
	"敵を遠くへ押し飛ばす。70%で3秒鈍足。",
	"Push a foe far away; 70% chance to slow for 3 seconds."
)
add(
	"tool_trap",
	"トラばさみ",
	"Bear Trap",
	"trap",
	"bear_trap",
	"low",
	"low",
	"medium",
	"place",
	18,
	"小範囲の敵を3秒間足止めする。1秒ごとに計3回攻撃し、各10%で3秒間スタン。",
	"Root nearby foes for 3 seconds. Strike three times, once per second, with a 10% stun chance per hit."
)
add(
	"trap_ice",
	"氷の罠",
	"Ice Trap",
	"trap",
	"ice_trap",
	"medium",
	"low",
	"medium",
	"place",
	18,
	"小範囲に50%で3秒氷結、必ず7秒鈍足。",
	"Small area: 50% freeze for 3 seconds and guaranteed slow for 7 seconds."
)
add(
	"trap_blast",
	"ブラストトラップ",
	"Blast Trap",
	"trap",
	"blast_trap",
	"large",
	"low",
	"medium",
	"place",
	18,
	"小範囲で爆発し、敵の進行方向と逆へ大きく押し飛ばす。",
	"Explode in a small area and push foes back against their movement."
)
add(
	"trap_decoy",
	"囮人形",
	"Decoy",
	"trap",
	"decoy",
	"medium",
	"none",
	"medium",
	"place",
	18,
	"自分と同じHPの人形。敵の照準を引き付け、破壊・起爆で爆発。",
	"A copy with your maximum HP attracts enemy aim and explodes when destroyed or triggered."
)
add(
	"trap_detonate",
	"一斉起爆",
	"Detonate All",
	"trap",
	"detonate",
	"none",
	"low",
	"medium",
	"self",
	0,
	"自分の残る設置物をすべて1回ずつ作動させる。",
	"Activate each remaining owned placeable once."
)
add(
	"dagger_combo",
	"暗殺剣",
	"Assassination",
	"dagger",
	"assassinate",
	"low",
	"low",
	"low",
	"melee",
	9,
	"タメ最大10段で1〜10回攻撃。1撃15、足止め中は25。潜伏・影縛りを詠唱中も維持し、攻撃時に解除。",
	"Up to 10 strikes: 15 each, or 25 against controlled foes. Keep stealth and Shadow Bind while casting; release on attack."
)
add(
	"dagger_stab",
	"串刺し",
	"Impale",
	"dagger",
	"impale",
	"medium",
	"low",
	"medium",
	"melee",
	9,
	"移動を伴う技の直後は威力アップ。潜伏中から使うと特大。潜伏・影縛りを詠唱中も維持し、攻撃時に解除。",
	"Stronger after movement skills; huge damage from stealth. Keep stealth and Shadow Bind while casting; release on attack."
)
add(
	"dagger_throw",
	"投げナイフ",
	"Throwing Knives",
	"dagger",
	"throw_knife",
	"low",
	"none",
	"shortest",
	"projectile",
	35,
	"タメ最大3段で1〜3本を扇状に同時投擲。60%で毒。",
	"Throw 1 to 3 knives simultaneously in a fan. 60% chance to poison."
)
add(
	"dagger_poison",
	"毒ナイフ",
	"Poison Knife",
	"dagger",
	"poison_knife",
	"medium",
	"none",
	"low",
	"melee",
	8,
	"扇状に斬り、必ず毒にする。",
	"Cut a frontal arc and poison every foe hit."
)
add(
	"dagger_impact",
	"ポイズンインパクト",
	"Poison Impact",
	"dagger",
	"poison_impact",
	"large",
	"medium",
	"large",
	"self",
	45,
	"画面内の毒の敵に大ダメージ。その周囲の敵にも毒。",
	"Explode visible poisoned enemies for large damage and spread poison nearby."
)
add(
	"stealth_hide",
	"影潜み",
	"Shadow Hide",
	"stealth",
	"shadow_hide",
	"none",
	"none",
	"low",
	"self",
	0,
	"動かない間潜伏。動くか技で解除。潜伏からの攻撃は威力50%アップ。",
	"Hide while stationary. Movement or skills reveal you. Attacks from stealth deal 50% extra damage."
)
add(
	"stealth_bind",
	"影縛り",
	"Shadow Bind",
	"stealth",
	"shadow_bind",
	"none",
	"none",
	"low",
	"projectile",
	45,
	"命中した敵を移動不可にし続ける。耐性無視。影縫いにつなげられ、暗殺剣・串刺しの詠唱中も維持。それ以外の技・移動・状態異常以外の被ダメージで解除。",
	"Root a foe, ignoring resistance. Chain into Shadow Pin; maintain through Assassination or Impale casting. Other skills, movement or non-status damage end it."
)
add(
	"stealth_pin",
	"影縫い",
	"Shadow Pin",
	"stealth",
	"shadow_pin",
	"none",
	"none",
	"medium",
	"projectile",
	45,
	"足止め中の敵を必ず3秒スタン。回避・耐性を無視。自分の行動制限はない。",
	"Guaranteed 3-second stun against controlled foes, ignoring evasion and resistance. Does not restrict your actions."
)
add(
	"stealth_silence",
	"言葉縛り",
	"Word Bind",
	"stealth",
	"word_bind",
	"none",
	"none",
	"medium",
	"projectile",
	45,
	"詠唱を止め、15秒間魔法詠唱不可。",
	"Interrupt casting and silence magic for 15 seconds."
)
add(
	"stealth_step",
	"影渡り",
	"Shadow Step",
	"stealth",
	"shadow_step",
	"none",
	"none",
	"medium",
	"projectile",
	45,
	"敵の背後へ移動し、3秒間移動不可にする。影縫い中はその相手の背後へ直接移動できる。",
	"Move behind a foe and root them for 3 seconds. During your Shadow Pin, move directly behind that foe."
)
add(
	"stealth_world",
	"影の世界",
	"Shadow World",
	"stealth",
	"shadow_world",
	"none",
	"low",
	"large",
	"self",
	10,
	"自分の周囲に5秒間の闇。影潜みか潜伏者を装備中なら潜伏。",
	"Create a dark field around you for 5 seconds. Hide if Shadow Hide or Lurker is equipped."
)
for _, w in list do
	if w.mechanic == "barrage" then
		w.aim = "facing"
	end
	if w.kind == "place" then
		w.placeKind = if w.mechanic == "decoy" then "decoy" else "trap"
		w.placeHp = if w.mechanic == "decoy" then 240 else 1
		w.duration = 60
	end
	if w.mechanic == "howl" then
		w.range, w.angle = 22, 160
		w.damageType = "physical_ranged"
	end
	-- 2026-10-20 会社：ウォーリアーの技の射程を全体的に伸ばす（剣の範囲、地裂斬の伸びる距離など）【仮調整】
	local warriorRange: { [string]: number } = {
		flash = 12,
		sweep = 12,
		advance = 22,
		bash = 15, -- 2026-10-22 会社：少し伸ばす（12→15）
		tornado = 90, -- 2026-10-22 会社：かなり伸ばす（60→90）
		howl = 28,
		wind_cutter = 18, -- タメ1段の波動は2倍の36
		whirlwind = 32,
		slam = 13,
		earth_split = 44,
	}
	local mechanic = w.mechanic or ""
	if mechanic == "shadow_hide" then
		w.cooldown = 12
	elseif mechanic == "assassinate" then
		w.damage = 15
	end
	if (w.system == "onehand_sword" or w.system == "twohand_sword") and warriorRange[mechanic] then
		w.range = warriorRange[mechanic]
	end
	-- 2026-10-20 会社：トラばさみはダメージ半分、乱れ撃ちは威力7割
	if w.mechanic == "bear_trap" then
		w.damage *= 0.5
	elseif w.mechanic == "barrage" then
		w.damage *= 0.7
	end
	-- 2026-10-20 会社：払い切りのクールタイムを少し短く（6秒→4.5秒）【仮調整】
	if w.mechanic == "sweep" then
		w.cooldown = 2
	end
	local damage: { [string]: number } =
		{ advance = 30, whirlwind = 50, earth_split = 40, wind_cutter = 50, bash = 60, sweep = 30, charge_arrow = 25, snipe = 40, rapid_shot = 35 }
	if damage[mechanic] then
		w.damage = damage[mechanic]
	end
	if mechanic == "advance" then
		w.cooldown = 10
	elseif mechanic == "whirlwind" then
		w.cooldown = 15
	end
	if w.mechanic == "tornado" or w.mechanic == "wind_cutter" or w.mechanic == "whirlwind" then
		w.element = "wind"
	end
	if w.mechanic == "slam" or w.mechanic == "earth_split" then
		w.element = "earth"
	end
	if w.mechanic == "ice_trap" then
		w.element = "water"
	elseif w.mechanic == "blast_trap" then
		w.element = "fire"
	end
	if w.system == "stealth" then
		w.element = "dark"
	end
	if w.mechanic == "poison_impact" then
		w.damageType = "magic"
	end
	if w.mechanic == "throw_knife" then
		w.damageType = "physical_ranged" -- 4.3.5：投げナイフは物理遠距離
	end
end
return list
