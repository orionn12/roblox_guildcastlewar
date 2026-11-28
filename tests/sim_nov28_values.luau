--!strict
-- 11/28ユーザー決定の数値：守備隊の強さ7割（#434→#441で戻した）・払い切りのCT5秒（#436）。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local config = rt.requireInstance(shared.Config)
local weapons = rt.requireInstance(shared.Data.Weapons)
assert(config.Match.DefenderStrength == 0.7, "守備隊（兵士）の強さは7割（11/28 #441で戻した）")
assert(weapons.byId.sword_slash.cooldown == 5, "払い切りのCTは5秒: " .. tostring(weapons.byId.sword_slash.cooldown))
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 11/28の数値（守備隊7割・払い切りCT5秒）")
