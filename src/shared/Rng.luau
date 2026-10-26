--!strict
-- 種（シード）から同じ乱数列を出す自前の乱数（mulberry32）。
-- Roblox の Random は使わない：Lune のテストと Roblox で同じマップを再現するため。

local Rng = {}
Rng.__index = Rng

export type Rng = typeof(setmetatable({} :: { state: number }, Rng))

-- 32ビット整数の掛け算（オーバーフロー分を捨てる）
local function imul(a: number, b: number): number
	local aHi = bit32.rshift(a, 16)
	local aLo = bit32.band(a, 0xFFFF)
	local bHi = bit32.rshift(b, 16)
	local bLo = bit32.band(b, 0xFFFF)
	local hi = bit32.band(aHi * bLo + aLo * bHi, 0xFFFF)
	return bit32.band(aLo * bLo + bit32.lshift(hi, 16), 0xFFFFFFFF)
end

function Rng.new(seed: number): Rng
	return setmetatable({ state = bit32.band(math.floor(seed), 0xFFFFFFFF) }, Rng)
end

-- 0 以上 1 未満
function Rng.next(self: Rng): number
	self.state = bit32.band(self.state + 0x6D2B79F5, 0xFFFFFFFF)
	local t = self.state
	t = imul(bit32.bxor(t, bit32.rshift(t, 15)), bit32.bor(t, 1))
	t = bit32.bxor(t, t + imul(bit32.bxor(t, bit32.rshift(t, 7)), bit32.bor(t, 61)))
	t = bit32.band(t, 0xFFFFFFFF)
	return bit32.bxor(t, bit32.rshift(t, 14)) / 4294967296
end

-- min 以上 max 以下の整数
function Rng.int(self: Rng, min: number, max: number): number
	return min + math.floor(self:next() * (max - min + 1))
end

function Rng.chance(self: Rng, p: number): boolean
	return self:next() < p
end

function Rng.pick<T>(self: Rng, list: { T }): T
	return list[self:int(1, #list)]
end

function Rng.shuffle<T>(self: Rng, list: { T }): { T }
	for i = #list, 2, -1 do
		local j = self:int(1, i)
		list[i], list[j] = list[j], list[i]
	end
	return list
end

-- 重み付き抽選。weights[i] は list[i] の重み
function Rng.weighted<T>(self: Rng, list: { T }, weights: { number }): T
	local total = 0
	for _, w in weights do
		total += w
	end
	local r = self:next() * total
	for i, w in weights do
		r -= w
		if r < 0 then
			return list[i]
		end
	end
	return list[#list]
end

return Rng
