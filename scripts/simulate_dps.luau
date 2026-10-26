-- 職業ごとの「6 つの技を回したときの火力」と、象徴が壊れるまでの目安を出す（数値調整の材料）。
-- 前提：対象は常に射程内。全部の装備を持っている前提で、職業ごとに自動で装備を付ける。
-- 使い方：lune run scripts/simulate_dps.luau
local Weapons = require("../src/shared/Data/Weapons")
local Armors = require("../src/shared/Data/Armors")
local Jobs = require("../src/shared/Data/Jobs")
local Loadout = require("../src/shared/Loadout")
local Balance = require("../src/shared/Balance")
local MatchRules = require("../src/shared/MatchRules")
local Config = require("../src/shared/Config")

local gcd = Config.Combat.GlobalCooldown
local all = {}
for _, w in Weapons.list do
	all[w.id] = true
end
for _, a in Armors.list do
	all[a.id] = true
end

local function weaponsOf(jobId)
	local lo = Loadout.autoFill(jobId, nil, all)
	local list = {}
	for _, id in lo.weapons do
		table.insert(list, Weapons.byId[id])
	end
	return list, lo
end

print(`グローバルクールタイム {gcd} 秒 / 象徴の HP {Config.Symbol.MaxHp}`)
local sum, n = 0, 0
for _, job in Jobs.list do
	local ws, lo = weaponsOf(job.id)
	local dps = Balance.sustainedDps(ws, gcd, false)
	local sym = Balance.sustainedDps(ws, gcd, true)
	sum += dps
	n += 1
	print(
		string.format(
			"%-6s 対人 %5.1f  対象徴 %5.1f（1人で %3.0f 秒）  HP %d",
			job.name,
			dps,
			sym,
			Config.Symbol.MaxHp / sym,
			Loadout.computeStats(lo.armors).maxHp
		)
	)
end
local avg = sum / n
print(string.format("平均の対人火力 %.1f → 1対1で倒すまで（HP350）約 %.1f 秒", avg, 350 / avg))
local gunner = Balance.sustainedDps((weaponsOf("gunner")), gcd, true)
for _, people in { 1, 3, 5, 10, 20 } do
	local rate = gunner * people * MatchRules.symbolCrowdFactor(people)
	print(string.format("砲術師 %2d 人で象徴を壊すまで 約 %.0f 秒", people, Config.Symbol.MaxHp / rate))
end
