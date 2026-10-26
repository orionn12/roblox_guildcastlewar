--!strict
-- 装備・職業のデータ型

export type StatusKind = "slow" | "root" | "stun" | "silence" | "freeze" | "burn" | "darkness" | "blind"

export type StatusEffect = {
	kind: StatusKind,
	duration: number,
	bypassResistance: boolean?,
}

-- 技の種類
--  melee      : 正面の扇形に即時ヒット
--  projectile : 弾を飛ばす（aim=assist なら向き補正あり）
--  ground     : 地面の位置を指定して範囲攻撃
--  dash       : 正面に突進し、通り道の敵に当てる
--  self       : 自分（と周囲）への効果
--  place      : 地面に設置物を置く（バリケード・罠・旗）
export type SkillKind = "melee" | "projectile" | "ground" | "dash" | "self" | "place"

-- 技の方向の決め方（設計書 4.1：技ごとに設定できるデータ構造）
--  facing : キャラの正面
--  assist : 正面を基準に、一定角度内の敵へ補正
--  ground : ドラッグ（PCはマウス）で地面の位置を決める
export type AimMode = "facing" | "assist" | "ground"

export type PlaceKind = "barricade" | "trap" | "banner" | "decoy"

export type Weapon = {
	damageType: string?,
	element: string?,
	mechanic: string?,
	englishName: string?,
	englishDescription: string?,
	mct: number?,
	mctRatio: number?,
	countMin: number?,
	countMax: number?,
	hitCount: number?,
	chargeMax: number?,
	chargeSeconds: number?,
	charge: number?,
	useToken: number?,
	targetLock: any?,
	fromStealth: boolean?,
	placement: boolean?,

	id: string,
	name: string,
	category: string,
	system: string?,
	poison: boolean?,
	combo: boolean?,
	stealth: boolean?,
	reveal: boolean?,
	tickDamage: boolean?,
	kind: SkillKind,
	aim: AimMode,
	damage: number,
	cooldown: number,
	castTime: number,
	range: number,
	angle: number?, -- melee の扇の広さ（度）
	radius: number?, -- ground / self / place の効果半径
	meteorCount: number?,
	meteorDuration: number?,
	meteorFallSeconds: number?,
	meteorImpactRadius: number?,
	speed: number?, -- projectile の弾速
	pierce: boolean?,
	status: StatusEffect?,
	knockback: number?,
	interruptCast: boolean?, -- Positive damage always interrupts casting, even with resistant armor.
	dashDistance: number?,
	guard: number?, -- self：被ダメージ軽減率
	buffDamage: number?, -- banner：味方の与ダメージ倍率の上乗せ
	duration: number?, -- self / place の持続時間
	placeKind: PlaceKind?,
	placeHp: number?,
	repair: number?, -- 味方のバリケードを修理する量
	heal: number?, -- 味方（または自分）のHPを回復する量（設計書 11.1b E-1）
	siege: number?, -- 象徴と設置物への倍率（攻城向きの武器。設計書 4.5 の「専門職」）
	rarity: number, -- 見た目だけ（★1〜3）。強さには関係しない
	source: "starter" | "gacha" | "exchange",
	description: string,
}

export type ArmorType = "heavy" | "robe" | "light" | "accessory"

export type Armor = {
	id: string,
	name: string,
	armorType: ArmorType,
	hp: number?,
	damageReduction: number?,
	speed: number?, -- 移動速度の倍率の上乗せ（0.06 = +6%）
	castReduction: number?,
	castResist: number?, -- Chance to keep casting on normal damage; never grants immunity.
	statusResist: number?, -- 状態異常の時間短縮率
	regen: number?, -- 自然回復（HP/秒）
	lifesteal: number?, -- 吸収率
	healAura: number?, -- 周囲の味方の回復量（2秒ごと）
	rarity: number,
	source: "starter" | "gacha" | "exchange",
	description: string,
}

export type Job = {
	id: string,
	name: string,
	role: string,
	systems: { string },
	activeSlots: { string },
	passiveSlots: { string },
	special: boolean,
	description: string,
}

export type Passive = {
	id: string,
	name: string,
	description: string,
	system: string,
	effect: string,
	value: number,
	rarity: number,
	source: "gacha",
}
return {}
