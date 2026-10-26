-- 通信の連打の制限：戦場の装備セットの切り替え（開始前はその場でキャラを作り直す）を連打されても、
-- サーバーが作り直しを繰り返さないこと。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local scripts = rt.game:GetService("ServerScriptService")
local store = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("PlayerStore"))
local loadout = rt.requireInstance(shared:FindFirstChild("Loadout"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()
local alice = rt:addPlayer("Alice")
rt:run(2)
assert(match.getPhase() == "waiting" or match.getPhase() == "countdown", "before the match starts")
store.update(alice, function(d)
	d.equipmentSets[2] = { job = "mage", loadout = loadout.starterKit("mage") }
end)
local spawns = 0
alice.CharacterAdded:Connect(function()
	spawns += 1
end)
for i = 1, 60 do
	rt:fireServer("SelectSet", alice, if i % 2 == 0 then 1 else 2)
	rt:fireServer("ChangeJob", alice, if i % 2 == 0 then 2 else 1)
end
rt:run(1)
assert(spawns <= 4, `spamming set switches must not respawn the character every time ({spawns})`)
-- ピン：ギルドが決まっていない人（GuildId なし）のピンは誰にも届かない（GuildId の無い人同士に届かない）
local pins = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("PinService"))
pins.start()
local carol = rt:addPlayer("Carol")
local dave = rt:addPlayer("Dave")
rt:run(1)
carol:SetAttribute("GuildId", nil)
dave:SetAttribute("GuildId", nil)
local before = #rt:remoteFired("Pin")
rt:fireServer("PlacePin", carol, "attack", roblox.Vector3.new(0, 0, 0))
rt:run(1)
assert(#rt:remoteFired("Pin") == before, "a pin from a player without a guild is not delivered")
-- ギルドがある人のピンは同じギルドの人に届く
carol:SetAttribute("GuildId", "G1")
dave:SetAttribute("GuildId", "G1")
rt:run(4)
rt:fireServer("PlacePin", carol, "attack", roblox.Vector3.new(0, 0, 0))
rt:run(1)
assert(#rt:remoteFired("Pin") == before + 2, `a pin reaches guild mates ({#rt:remoteFired("Pin") - before})`)
-- 制限記録は攻撃入力の連打も拾う（普通のCT待ちは記録しない）。
for _ = 1, 60 do
	rt:fireServer("UseSkill", alice, 0, {})
end
rt:run(0.1)
local guard = rt.requireInstance(scripts.Common.GuardLog).read(alice.UserId)
assert(guard and (guard.counts.skillRate or 0) >= 40 and (guard.counts.skillPayload or 0) > 0, "技の連打/不正入力をサーバーから記録")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 通信の連打の制限のテスト OK")
