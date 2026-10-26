-- ロビーの部屋の会話は部屋の外へ漏れない（設計書 #174）
--  ・いまいる部屋が属性 LobbyZone に入る（部屋の外は hall）
--  ・通常チャットは同じ部屋の人にだけ届く
--  ・近くのボイスも同じ部屋の人にだけ届く（ギルド・同盟・チームのボイスは部屋に関係なく届く）
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local Policy = require("../src/shared/VoicePolicy")

-- ボイスの宛先（純粋な関数）
local function member(id, mode, zone, guild)
	return { userId = id, mode = mode, eligible = true, guild = guild, zone = zone }
end
local members = { member(1, "near", "room1"), member(2, "near", "room1"), member(3, "near", "hall"), member(4, "near", nil) }
local ids = Policy.recipients(members[1], members)
table.sort(ids)
assert(#ids == 2 and ids[1] == 2 and ids[2] == 4, `近くのボイスは同じ部屋（と場所の分からない人）だけ（{table.concat(ids, ",")}）`)
local guildMembers = { member(1, "guild", "room1", "G"), member(5, "guild", "hall", "G") }
assert(#Policy.recipients(guildMembers[1], guildMembers) == 1, "ギルドのボイスは部屋に関係なく届く")

local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:run(1)
local a, b, c = rt:addPlayer("A"), rt:addPlayer("B"), rt:addPlayer("C")
rt:run(2)
-- 模擬環境ではキャラは自動で出ないので、出す
for _, p in { a, b, c } do
	if not p.Character then
		p:LoadCharacterAsync()
	end
end
rt:run(1)
assert(a.Character and b.Character and c.Character, "全員のキャラが出る")
local layout = rt.requireInstance(rt.game:GetService("ReplicatedStorage").Shared.LobbyLayout)
local room1 = layout.roomCenter(1)
a.Character:PivotTo(roblox.CFrame.new(room1 + roblox.Vector3.new(-10, 3, 0)))
b.Character:PivotTo(roblox.CFrame.new(room1 + roblox.Vector3.new(-14, 3, 4)))
c.Character:PivotTo(roblox.CFrame.new(0, 3, 40))
rt:run(1.5)
assert(a:GetAttribute("LobbyZone") == "room1" and b:GetAttribute("LobbyZone") == "room1", `部屋の中の人は room1（{a:GetAttribute("LobbyZone")}）`)
assert(c:GetAttribute("LobbyZone") == "hall", "大広間の人は hall")
local zones = rt.requireInstance(rt.game:GetService("ServerScriptService").Lobby.LobbyZones)
assert(zones.sameZone(a.UserId, b.UserId), "同じ部屋の人には通常チャットが届く")
assert(not zones.sameZone(a.UserId, c.UserId), "部屋の外の人には届かない")
assert(not zones.sameZone(c.UserId, a.UserId), "部屋の外から部屋の中へも届かない")
-- 部屋を出ると、大広間の人と話せる
a.Character:PivotTo(roblox.CFrame.new(0, 3, 30))
rt:run(1.5)
assert(a:GetAttribute("LobbyZone") == "hall" and zones.sameZone(a.UserId, c.UserId), "部屋を出ると大広間の会話に入る")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ ロビーの部屋の会話は外へ漏れないテスト OK")
