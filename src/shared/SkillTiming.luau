--!strict
-- 技IDごとのCTと連続MCT。スロットやキャラが変わっても同じ時計を使う。
local Timing = {}
function Timing.ratio(w: any, readyAt: number, now: number, hits: number?): number
	if now < readyAt then
		return 0
	end
	if w.mechanic == "tornado" then
		return math.clamp((hits or 0) / 9, 0, 1)
	end
	return if (w.mct or 0) > 0 then math.clamp((now - readyAt) / w.mct, 0, 1) else 0
end
function Timing.count(ratio: number, minimum: number, maximum: number): number
	return minimum + math.floor(math.clamp(ratio, 0, 1) * (maximum - minimum) + 1e-7)
end
function Timing.prepare(w: any, ratio: number): any
	local result = table.clone(w)
	result.mctRatio = ratio
	if w.countMin and w.countMax then
		result.hitCount = Timing.count(ratio, w.countMin, w.countMax)
	end
	if w.mechanic == "fireball" then
		result.radius = if ratio > 0 then ratio * 5 else nil
	elseif w.mechanic == "meteor" then
		result.meteorCount = result.hitCount
	elseif w.mechanic == "healing" then
		result.radius = ratio * 10
	elseif w.mechanic == "flash" then
		result.damage = w.damage * (1 + 2 * ratio)
	end
	return result
end
function Timing.bind(e: any, bank: any, now: number)
	for _, id in e.actives do
		if bank.ready[id] == nil then
			bank.ready[id] = now
		end
	end
	e.skillClock = bank
	bank.entity = e
	-- 既存の戦闘処理からはスロットで読めるが、保存先は常に技ID。
	e.cooldowns = setmetatable({}, {
		__index = function(_, slot)
			return bank.ready[e.actives[slot]]
		end,
		__newindex = function(_, slot, value)
			local id = e.actives[slot]
			if id then
				bank.ready[id] = value
			end
		end,
		__iter = function()
			local snapshot = {}
			for slot, id in e.actives do
				snapshot[slot] = bank.ready[id]
			end
			return next, snapshot
		end,
	})
end
return Timing
