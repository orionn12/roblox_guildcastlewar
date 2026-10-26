-- 技の演出と音の表のそろい（設計書 #177・#178）
--  ・技（51）すべてに、出だしの音と演出の設定がある
--  ・設定に書いた音の名前は、すべて効果音の表（Sfx.Library）にある
--  ・状態異常の音の名前も、効果音の表にある
local fs = require("@lune/fs")
local Weapons = require("../src/shared/Data/Weapons")

local looks = fs.readFile("src/client/common/SkillLooks.luau")
local sfx = fs.readFile("src/client/common/Sfx.luau")
local status = fs.readFile("src/client/common/StatusVisuals.luau")

-- 効果音の表の名前
local library: { [string]: boolean } = {}
local libStart = string.find(sfx, "Sfx.Library = {", 1, true)
assert(libStart, "Sfx.Library がある")
for name in string.gmatch(string.sub(sfx, libStart), "\n\t([%a]+) = { id = %d+") do
	library[name] = true
end

local missing = {}
local count = 0
for _, w in Weapons.list do
	if (w :: any).system then
		count += 1
		local line = string.match(looks, "\n\t" .. w.id .. " = (%b{})")
		if not line then
			table.insert(missing, w.id)
		else
			assert(string.find(line, "fire = {", 1, true), `{w.id} に出だしの音がない`)
			for names in string.gmatch(line, "%a+ = (%b{})") do
				for name in string.gmatch(names, '"(%a+)"') do
					assert(library[name], `{w.id} の音 {name} が効果音の表にない`)
				end
			end
		end
	end
end
assert(count >= 51, `技の数（{count}）`)
assert(#missing == 0, "演出と音の設定がない技：" .. table.concat(missing, ", "))

-- 演出の中で鳴らす音（sound({ ... }) と、if 式で選ぶ音の表）
local used = 0
for block in string.gmatch(looks, "sound%((%b{})") do
	for name in string.gmatch(block, '"(%a+)"') do
		used += 1
		assert(library[name], `演出の音 {name} が効果音の表にない`)
	end
end
for block in string.gmatch(looks, "then (%b{})") do
	for name in string.gmatch(block, '"(%a+)"') do
		assert(library[name] or not string.find(block, '{ "', 1, true), `演出の音 {name} が効果音の表にない`)
	end
end
assert(used >= 20, `演出の音の呼び出し（{used}）`)
assert(string.find(looks, "function SkillLooks.event", 1, true), "続きの出来事の音がある")

-- 状態異常のかかったときの音
local applyBlock = string.match(status, "local APPLY_SOUND.-(%b{})")
assert(applyBlock, "状態異常の音の表がある")
for name in string.gmatch(applyBlock, '"(%a+)"') do
	assert(library[name], `状態異常の音 {name} が効果音の表にない`)
end
local clearBlock = string.match(status, "local CLEAR_SOUND.-(%b{})")
assert(clearBlock, "状態異常が治ったときの音の表がある")
for name in string.gmatch(clearBlock, '"(%a+)"') do
	assert(library[name], `治ったときの音 {name} が効果音の表にない`)
end
for _, kind in { "poison", "burn", "freeze", "stun", "root", "slow", "silence" } do
	assert(string.find(status, "builders." .. kind .. " = ", 1, true), `状態異常 {kind} の見た目がある`)
end
print(`✓ 技 {count} 個の演出と音・状態異常の見た目と音の表のそろい OK`)
