-- 装備と職業の数、ガチャの種類数を表示する
local Weapons = require("../src/shared/Data/Weapons")
local Armors = require("../src/shared/Data/Armors")
local Jobs = require("../src/shared/Data/Jobs")
local Gacha = require("../src/shared/Gacha")
local Balance = require("../src/shared/Balance")
print(`武器 {#Weapons.list} / 防具 {#Armors.list} / 職業 {#Jobs.list} / ガチャ {#Gacha.pool()}種`)
for _, w in Weapons.list do
	local s = Balance.weaponScore(w)
	print(string.format("%-16s %-10s %s", w.id, w.name, if s then string.format("%.1f", s) else "-"))
end
