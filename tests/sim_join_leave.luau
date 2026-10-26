-- 試合のどの段階で人が抜けたり入ったりしても、サーバーが壊れない（実行時エラーが出ない・次の試合が始まる）。
--  待機中・秒読み中・試合中（倒れて復活待ち／象徴を割った直後を含む）・結果表示中・雑談ルーム、抜けた人の入り直し
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local V3 = roblox.Vector3

local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.Symbol.MaxHp = 1
config.Match.DurationSeconds = 90
config.Match.ResultSeconds = 3
config.Match.RoomSecondsInTest = 4
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local scripts = rt.game:GetService("ServerScriptService")
local combat = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("CombatService"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()

local phasesSeen = {}
local function note()
	phasesSeen[match.getPhase()] = true
end

-- 待機中に入って、すぐ抜ける
local early = rt:addPlayer("Early")
rt:run(0.5)
note()
rt:removePlayer(early)
rt:run(0.5)

local a, b = rt:addPlayer("A"), rt:addPlayer("B")
-- 秒読み中に入って抜ける
for _ = 1, 40 do
	rt:run(0.25)
	if match.getPhase() == "countdown" then
		break
	end
end
note()
local cd = rt:addPlayer("Countdown")
rt:run(0.5)
rt:removePlayer(cd)
for _ = 1, 80 do
	rt:run(0.25)
	if match.getPhase() == "running" then
		break
	end
end
note()
assert(match.getPhase() == "running", "match starts")

-- 試合中：倒れて復活待ちの間に抜ける
local dead = rt:addPlayer("DiesThenLeaves")
rt:run(1)
local _, built = match.getMap()
combat.graceMovement(dead.Character, 5)
dead.Character:PivotTo(roblox.CFrame.new(built.symbolPosition + V3.new(0, 0, 8)))
rt:run(0.3)
dead.Character:FindFirstChildOfClass("Humanoid").Health = 0
rt:run(0.5)
rt:removePlayer(dead)
rt:run(10) -- 復活の予定時刻を過ぎても壊れない

-- 試合中：象徴を割った直後に抜ける
local breaker = rt:addPlayer("Breaker")
rt:run(1)
combat.graceMovement(breaker.Character, 5)
breaker.Character:PivotTo(roblox.CFrame.new(built.symbolPosition + V3.new(0, 0, 5)))
rt:run(2)
local e = combat.entityOf(breaker)
for slot = 1, 6 do
	if e and combat.useSkill(e, slot, V3.new(0, 0, -1)) then
		break
	end
	rt:run(0.6)
end
rt:run(0.2)
rt:removePlayer(breaker)
rt:run(2)

-- 抜けた人と同じ名前の人が入り直す（途中参加）
local back = rt:addPlayer("DiesThenLeaves")
rt:run(3)
assert(back.Character ~= nil, "a returning player gets a character")

-- 結果表示中・雑談ルームで抜ける
for _ = 1, 600 do
	rt:run(0.5)
	if match.getPhase() == "ended" then
		break
	end
end
note()
rt:removePlayer(back)
for _ = 1, 40 do
	rt:run(0.25)
	if match.getPhase() == "rooms" then
		break
	end
end
note()
rt:removePlayer(a)
-- 次の試合へ進める（練習試合は雑談ルームのあと次の試合）
for _ = 1, 200 do
	rt:run(0.5)
	local ph = match.getPhase()
	if ph == "waiting" or ph == "countdown" then
		break
	end
end
note()
local seen = {}
for k in phasesSeen do
	table.insert(seen, k)
end
table.sort(seen)
print("見た段階：" .. table.concat(seen, ", "))
assert(phasesSeen.running and phasesSeen.ended and phasesSeen.rooms, "covered the main phases")
assert(match.getPhase() == "rooms", "出撃を押すまでロビーに残る")
assert(match.restartFromLobby(), "明示的に次戦へ出撃")
_ = b
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 人の出入り（試合のどの段階でも）のテスト OK")
