--!strict
-- 11/30ユーザー（#450）：「死んだのに倒れたモーションが出てない」のでは。鎧を着た兵士を倒し、
-- 体（鎧・マントを含む）が倒れた姿勢になり、復活で消えるまで立ち上がらないことを確かめる。
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, privateServerId = "death-case", jobId = "death-case" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds = 0.1
config.Symbol.SiegePerSecond = 0
local bridge = rt.requireInstance(common.MatchBridge)
local human = rt:addPlayer("Lone")
bridge.setMatch("death-case", {
	matchId = "death",
	accessCode = "code",
	seed = 42,
	createdAt = rt.baseTime,
	initialOwner = "tmp_B",
	flags = {
		tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
		tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
	},
	members = { [tostring(human.UserId)] = "tmp_A" },
	mercenaries = { [tostring(human.UserId)] = true },
})
rt:runServerScript("Battle")
rt.followBody = true
rt:run(2)
rt.followBody = false
local combat = rt.requireInstance(common.CombatService)
local soldier = nil
for _, e in combat.allEntities() do
	if not e.player and e.guildId == "tmp_B" and e.alive then
		soldier = e
		break
	end
end
assert(soldier, "城塞兵団の兵士")
local model = soldier.model
local head = assert(model:FindFirstChild("Head"), "兵士の頭") :: any
local before = head.CFrame.Position
local neck = soldier.root.CFrame:PointToObjectSpace(before)
assert(math.abs(neck.X) < 0.1 and math.abs(neck.Z) < 0.1, "転倒前の頭は兵士の真上にある")
local parts = 0
for _, d in model:GetDescendants() do
	if d:IsA("BasePart") then
		parts += 1
	end
end
soldier.humanoid.Health = 0
rt:run(0.5, 0.1)
assert(not soldier.alive and model:GetAttribute("Downed"), "倒れたことを記録")
local after = head.CFrame.Position
assert(head.Anchored and after.Y < before.Y - 1, `頭が下がって倒れた姿勢になる（{before.Y} → {after.Y}）`)
local loose = 0
for _, d in model:GetDescendants() do
	if d:IsA("BasePart") and d ~= soldier.root and not d.Anchored then
		loose += 1
	end
end
assert(loose == 0, `鎧・マントも体と一緒に倒れる（固定されていない部品 {loose}/{parts}）`)
-- 復活までのあいだ立ち上がらない（兵士の復活は基本15秒）
for _ = 1, 12 do
	rt:run(1, 0.25)
	local ok, y = pcall(function()
		return head.CFrame.Position.Y
	end)
	if ok and model.Parent then
		assert(y < before.Y - 1, "復活するまで倒れたまま")
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 倒れた兵士は鎧ごと倒れた姿勢になり、復活まで立ち上がらない")
process.exit(0)
