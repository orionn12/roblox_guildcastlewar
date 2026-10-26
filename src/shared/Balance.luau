--!strict
-- 装備の強さの目安（設計書 4.2：強さは横並び）。
-- 武器：威力 ÷（クールタイム＋詠唱）に、範囲・状態異常・移動などの付加価値を足した「実効DPS」
-- 防具：各効果を点数にして合計した値
-- 武器の点数は診断用。会社決定により一律の式には縛らず、役割・詠唱・技を選ぶ時間を優先する。

local Types = require("./Data/Types")

local Balance = {}

-- 状態異常 1 秒あたりの価値（ダメージ換算）
Balance.StatusValue = {
	stun = 25,
	root = 18,
	silence = 15,
	slow = 8,
}

-- 実効DPS。攻撃しない技（設置・自己強化）は nil
function Balance.weaponScore(w: Types.Weapon): number?
	if w.damage <= 0 then
		return nil
	end
	local area = 1
	if w.kind == "melee" then
		local angle = w.angle or 60
		if angle >= 180 then
			area = 1.3
		elseif angle >= 100 then
			area = 1.1
		end
	elseif w.kind == "ground" then
		area = if (w.radius or 0) >= 10 then 1.4 else 1.3
	elseif w.kind == "projectile" and w.pierce then
		area = 1.15
	end
	local value = w.damage * area
	if w.status then
		value += (Balance.StatusValue[w.status.kind] or 0) * w.status.duration
	end
	value += (w.knockback or 0) * 0.2
	value += (w.dashDistance or 0) * 0.8
	value += (w.repair or 0) * 0.05
	return value / (w.cooldown + w.castTime)
end

function Balance.armorScore(a: Types.Armor): number
	local s = 0
	s += (a.hp or 0) * 1
	s += (a.damageReduction or 0) * 1000
	s += (a.speed or 0) * 900
	s += (a.castReduction or 0) * 500
	s += (a.castResist or 0) * 120
	s += (a.statusResist or 0) * 180
	s += (a.regen or 0) * 17
	s += (a.lifesteal or 0) * 700
	s += (a.healAura or 0) * 9
	return s
end

-- 装備した技を回したときの火力（1 秒あたり）。使える技のうち威力の高いものから使い、詠唱中は他の技を使えない。
-- vsSymbol = true なら象徴相手（攻城向きの倍率 siege を掛ける）
function Balance.sustainedDps(actives: { Types.Weapon }, globalCooldown: number, vsSymbol: boolean?): number
	local ready: { [number]: number } = {}
	local t, total, busyUntil = 0, 0, 0
	local seconds, dt = 120, 0.05
	while t < seconds do
		if t >= busyUntil then
			local best: number? = nil
			local bestDmg = 0
			for slot, w in actives do
				if w.damage > 0 and (ready[slot] or 0) <= t and (w.kind ~= "place" or vsSymbol ~= true) then
					local dmg = w.damage * (if vsSymbol then (w.siege or 1) else 1)
					if dmg > bestDmg then
						best, bestDmg = slot, dmg
					end
				end
			end
			if best then
				local w = actives[best]
				ready[best] = t + w.castTime + w.cooldown
				busyUntil = t + math.max(w.castTime, globalCooldown)
				total += bestDmg
			end
		end
		t += dt
	end
	return total / seconds
end

return Balance
