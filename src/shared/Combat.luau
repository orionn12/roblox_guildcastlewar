--!strict
-- 戦闘の計算（平面 x-z の座標で扱う）。Roblox の Vector3 には依存しない。

local Config = require("./Config")

export type Vec = { x: number, z: number }

local Combat = {}

function Combat.vec(x: number, z: number): Vec
	return { x = x, z = z }
end

function Combat.len(v: Vec): number
	return math.sqrt(v.x * v.x + v.z * v.z)
end

function Combat.normalize(v: Vec): Vec
	local l = Combat.len(v)
	if l < 1e-6 then
		return { x = 0, z = -1 }
	end
	return { x = v.x / l, z = v.z / l }
end

function Combat.sub(a: Vec, b: Vec): Vec
	return { x = a.x - b.x, z = a.z - b.z }
end

function Combat.dot(a: Vec, b: Vec): number
	return a.x * b.x + a.z * b.z
end

-- 2つの向きのなす角（度）
function Combat.angleBetween(a: Vec, b: Vec): number
	local d = Combat.dot(Combat.normalize(a), Combat.normalize(b))
	return math.deg(math.acos(math.clamp(d, -1, 1)))
end

-- 弾道系の向き補正（設計書 4.1）：正面から maxAngle 以内・range 以内の敵のうち、
-- 角度が一番小さい敵へ向きを合わせる。いなければ元の向きのまま。
function Combat.aimAssist(origin: Vec, dir: Vec, targets: { Vec }, maxAngle: number?, range: number?): (Vec, number?)
	local limitAngle = maxAngle or Config.Combat.AimAssistAngleDegrees
	local limitRange = range or Config.Combat.AimAssistRange
	local best: Vec? = nil
	local bestIndex: number? = nil
	local bestAngle = math.huge
	for i, t in targets do
		local to = Combat.sub(t, origin)
		local dist = Combat.len(to)
		if dist > 0.1 and dist <= limitRange then
			local a = Combat.angleBetween(dir, to)
			if a <= limitAngle and a < bestAngle then
				bestAngle = a
				best = Combat.normalize(to)
				bestIndex = i
			end
		end
	end
	return best or Combat.normalize(dir), bestIndex
end

-- 扇形の当たり判定。targetRadius は相手の体の半径
function Combat.inArc(origin: Vec, dir: Vec, target: Vec, range: number, angleDegrees: number, targetRadius: number?): boolean
	local to = Combat.sub(target, origin)
	local dist = Combat.len(to)
	local r = targetRadius or 1.5
	if dist > range + r then
		return false
	end
	if angleDegrees >= 360 or dist < r then
		return true
	end
	return Combat.angleBetween(dir, to) <= angleDegrees / 2
end

-- 線分 a-b と点 p の距離（突進・貫通の判定）
function Combat.segmentDistance(a: Vec, b: Vec, p: Vec): number
	local ab = Combat.sub(b, a)
	local ap = Combat.sub(p, a)
	local l2 = Combat.dot(ab, ab)
	if l2 < 1e-9 then
		return Combat.len(ap)
	end
	local t = math.clamp(Combat.dot(ap, ab) / l2, 0, 1)
	local closest = { x = a.x + ab.x * t, z = a.z + ab.z * t }
	return Combat.len(Combat.sub(p, closest))
end

-- 地面設置・範囲技の位置を射程内に収める
function Combat.clampToRange(origin: Vec, target: Vec, range: number): Vec
	local to = Combat.sub(target, origin)
	local d = Combat.len(to)
	if d <= range then
		return target
	end
	local n = Combat.normalize(to)
	return { x = origin.x + n.x * range, z = origin.z + n.z * range }
end

-- ダメージ計算
--  base         : 技の威力
--  damageBonus  : 攻撃側の与ダメージ上乗せ（旗の鼓舞など）
--  reduction    : 防御側の被ダメージ軽減（防具）
--  guard        : 防御側の構えによる軽減
function Combat.damage(base: number, damageBonus: number, reduction: number, guard: number): number
	local d = base * (1 + damageBonus) * (1 - reduction) * (1 - guard)
	return math.max(1, math.floor(d + 0.5))
end

-- 状態異常の管理：効果が切れてから Config.Combat.StatusReapplyCooldown 秒は同じ種類にかからない
export type StatusState = {
	[string]: { endsAt: number, immuneUntil: number },
}

function Combat.newStatusState(): StatusState
	return {}
end

-- かかったら効果の終了時刻を返す。かからなければ nil
function Combat.applyStatus(state: StatusState, kind: string, duration: number, resist: number, now: number): number?
	if duration <= 0 or (resist > 0 and math.random() < math.clamp(resist, 0, 1)) then
		return nil
	end
	local actual = duration
	local endsAt = now + actual
	state[kind] = { endsAt = endsAt, immuneUntil = endsAt + Config.Combat.StatusReapplyCooldown }
	return endsAt
end

function Combat.hasStatus(state: StatusState, kind: string, now: number): boolean
	local cur = state[kind]
	return cur ~= nil and now < cur.endsAt
end

-- 移動と技の可否
function Combat.canMove(state: StatusState, now: number): boolean
	return not Combat.hasStatus(state, "barrier", now)
		and not Combat.hasStatus(state, "stun", now)
		and not Combat.hasStatus(state, "root", now)
		and not Combat.hasStatus(state, "freeze", now)
end

function Combat.canAct(state: StatusState, now: number): boolean
	return not Combat.hasStatus(state, "barrier", now) and not Combat.hasStatus(state, "stun", now) and not Combat.hasStatus(state, "freeze", now)
end

function Combat.speedFactor(state: StatusState, now: number): number
	if not Combat.canMove(state, now) then
		return 0
	end
	if Combat.hasStatus(state, "slow", now) then
		return 0.6
	end
	return 1
end

return Combat
