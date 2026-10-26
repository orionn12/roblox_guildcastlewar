-- 戦場サーバーの統合テスト：lune run tests/sim_battle.luau
-- 模擬環境（tests/sim/Runtime.luau）で戦場のサーバーコードを丸ごと動かし、
-- 練習試合（プレイヤー2人＋bot）を早回しで 2 試合分流す。
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")

math.randomseed(12345)
local rt = Runtime.new()
rt:mountProject("battle.project.json")

-- 試合を短くする（本番の値は変えない）
local Shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local Config = rt.requireInstance(Shared:FindFirstChild("Config"))
local MATCH = tonumber(process.args[1]) or 240
Config.Match.DurationSeconds = MATCH

rt:runServerScript("Battle")
rt:run(1)
local alice = rt:addPlayer("Alice")
local bob = rt:addPlayer("Bob")

-- クライアントの真似：近くの敵へ技を撃つ
local Vector3 = roblox.Vector3
local fired = 0
local function clientTick(p)
	local c = p.Character
	if not c then
		return
	end
	local ok, root = pcall(function()
		return c:FindFirstChild("HumanoidRootPart")
	end)
	if not ok or not root then
		return
	end
	local pos = root.CFrame.Position
	if pos.Z > 0 then
		root.CFrame = roblox.CFrame.new(pos.X, pos.Y, math.max(-5, pos.Z - 4))
		pos = root.CFrame.Position
	end
	local best, bestD = nil, 60
	for _, m in rt.workspace:GetChildren() do
		if m:IsA("Model") and m ~= c and m:GetAttribute("Combatant") and m:GetAttribute("GuildId") ~= p:GetAttribute("GuildId") then
			local r = m:FindFirstChild("HumanoidRootPart")
			local h = m:FindFirstChildOfClass("Humanoid")
			if r and h and h.Health > 0 then
				local d = (r.CFrame.Position - pos).Magnitude
				if d < bestD then
					best, bestD = r.CFrame.Position, d
				end
			end
		end
	end
	local slot = math.random(1, 6)
	local dir = if best then Vector3.new(best.X - pos.X, 0, best.Z - pos.Z) else Vector3.new(0, 0, -1)
	if dir.Magnitude < 0.1 then
		dir = Vector3.new(0, 0, -1)
	end
	rt:fireServer("UseSkill", p, slot, { dir = dir.Unit, target = best or (pos + dir.Unit * 10) })
	fired += 1
	-- 変な入力も送る（サーバーが弾けるか）
	if math.random() < 0.05 then
		rt:fireServer("UseSkill", p, "x", nil)
		rt:fireServer("UseSkill", p, 0 / 0, { dir = "bad" })
		rt:fireServer("PlacePin", p, "attack", pos)
		rt:fireServer("PlacePin", p, "hack", "nope")
	end
end

-- 瞬間移動の不正：戦闘中に Bob を遠くへ飛ばし続けると、サーバーが元の位置へ戻すか
local function teleportCheat()
	local c = bob.Character
	local root = c and c:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	local before = root.CFrame.Position
	root.CFrame = roblox.CFrame.new(before + Vector3.new(0, 0, -150))
	rt:run(1.5, 0.1)
	return (root.CFrame.Position - before).Magnitude
end
rt:run(20)
local cheatDistance = teleportCheat()

-- 練習用のチャットコマンド
local tcs = rt.game:GetService("TextChatService")
local function chat(p, alias, message)
	local cmd = tcs:FindFirstChild("Debug_" .. alias)
	if cmd then
		local s = cmd.Triggered
		s:Fire({ UserId = p.UserId }, message)
	end
	rt:run(1)
end
chat(alice, "job", "/job mage")
chat(alice, "bots", "/bots 4")
local jobChanged = alice:GetAttribute("Job") == "mage"

local total = 3 + 10 + MATCH + 15
local t = 0
local restarted = false
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
while t < total * 2 + 20 do
	rt:run(0.3, 0.1)
	t += 0.3
	if match.getPhase() == "rooms" and not restarted then
		assert(match.restartFromLobby(), "Studio lobby sortie starts the second match")
		restarted = true
	end
	clientTick(alice)
	clientTick(bob)
end

-- 集計
local counts = {}
for _, f in rt:remoteFired("Feed") do
	local d = f.args[1]
	counts[d.t] = (counts[d.t] or 0) + 1
end
local fxCounts = {}
for _, f in rt:remoteFired("Fx") do
	local d = f.args[1]
	fxCounts[d.t] = (fxCounts[d.t] or 0) + 1
end
local phases = {}
local lastPhase = nil
for _, f in rt:remoteFired("BattleState") do
	local s = f.args[1]
	if s.phase ~= lastPhase then
		table.insert(phases, s.phase)
		lastPhase = s.phase
	end
end
local moved, blocked = 0, 0
for _, info in rt.humanoids do
	moved += info.distance
	blocked += info.blocked
end

print(`早回し {math.floor(rt.now)} 秒 / クライアントの技 {fired} 回`)
print(
	"告知:",
	(function()
		local list = {}
		for k, v in counts do
			table.insert(list, `{k}={v}`)
		end
		table.sort(list)
		return table.concat(list, " ")
	end)()
)
print(
	"演出:",
	(function()
		local list = {}
		for k, v in fxCounts do
			table.insert(list, `{k}={v}`)
		end
		table.sort(list)
		return table.concat(list, " ")
	end)()
)
print("試合の流れ:", table.concat(phases, " → "))
print(`生きている Humanoid の移動距離 合計 {math.floor(moved)}（壁で止まった回数 {blocked}）`)
for _, w in rt.warnings do
	print("warn:", w)
end

local failures = {}
local function check(cond, msg)
	if not cond then
		table.insert(failures, msg)
	end
end
check(#rt.errors == 0, `実行時エラー {#rt.errors} 件`)
check(cheatDistance ~= nil and cheatDistance < 20, `瞬間移動が戻されていない（{cheatDistance}）`)
local guarded = false
for _, w in rt.warnings do
	if string.find(w, "[Guard]", 1, true) then
		guarded = true
	end
end
check(guarded, "移動の見張りが働いていない")
check(jobChanged, "/job で職業が変わらない")
local replies = 0
for _, f in rt:remoteFired("Notify") do
	if f.to == alice then
		replies += 1
	end
end
check(replies >= 2, "コマンドの返事が届かない")
check((counts.kill or 0) > 0, "撃破が一度も起きていない")
check((counts.result or 0) >= 2, "結果がプレイヤーに届いていない")
check((counts["end"] or 0) >= 2, "2 試合目が終わっていない")
check((fxCounts.hit or 0) > 0, "ダメージが一度も入っていない")
check(table.find(phases, "running") ~= nil, "戦闘が始まっていない")
-- 占領はbotの偶然の戦況に依存させず、sim_match_rulesで確実に成立させて検証する。

for i, e in rt.errors do
	if i <= 5 then
		print("ERROR:", e)
	end
end
if #failures > 0 then
	print("\n✗ " .. table.concat(failures, "\n✗ "))
	process.exit(1)
end
print("\n✓ 戦場の統合テスト OK")
