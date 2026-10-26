-- 長時間の負荷確認：本番と同じ長さ（20 分）の練習試合を、プレイヤー 10 人＋bot で早回しする。
--   lune run scripts/soak_battle.luau [人数] [bot/陣営]
-- 実行時エラー、workspace の部品の増え方（片付け忘れ）、1 分ごとの処理時間（だんだん遅くならないか）を見る。
-- 模擬環境なので実機の速さではない。「時間とともに悪くならないか」を比べるためのもの。
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Runtime = require("../tests/sim/Runtime")

local PLAYERS = tonumber(process.args[1]) or 10
local BOTS = tonumber(process.args[2]) or 6
math.randomseed(2026)
local rt = Runtime.new()
rt:mountProject("battle.project.json")
rt:runServerScript("Battle")
rt:run(1)
local players = {}
for i = 1, PLAYERS do
	table.insert(players, rt:addPlayer("P" .. i))
end
local tcs = rt.game:GetService("TextChatService")
local cmd = tcs:FindFirstChild("Debug_bots")
if cmd then
	cmd.Triggered:Fire({ UserId = players[1].UserId }, "/bots " .. BOTS)
end
-- 職業を散らす（職業ごとのお金の入り方を見る）
local Jobs = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Data"):FindFirstChild("Jobs"))
local jobCmd = tcs:FindFirstChild("Debug_job")
for i, p in players do
	if jobCmd then
		jobCmd.Triggered:Fire({ UserId = p.UserId }, "/job " .. Jobs.list[(i - 1) % #Jobs.list + 1].id)
	end
end
rt:run(1)
for i, p in players do
	assert(p:GetAttribute("Job") == Jobs.list[(i - 1) % #Jobs.list + 1].id, "負荷試験の職業が想定どおり設定される")
end
local PlayerStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
local Config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
local startGold = {}
for _, p in players do
	local d = PlayerStore.get(p)
	startGold[p] = if d then d.gold.free else 0
end
-- お金の入り方：平均・最小・最大と、1 試合の上限の額以上になった人数（開始からの合計。実績のお金・2 試合目以降も含むので、上限を超えて見えることがある）
local lastRays = 0 -- 1 分ごとのレイ（Raycast）の回数（処理時間の伸びの原因を見る）
local function moneyLine(): string
	local total, lo, hi, capped = 0, math.huge, 0, 0
	local byJob = {}
	for _, p in players do
		local d = PlayerStore.get(p)
		local got = if d then d.gold.free - startGold[p] else 0
		total += got
		lo = math.min(lo, got)
		hi = math.max(hi, got)
		if got >= Config.Money.MatchCap then
			capped += 1
		end
		local j = p:GetAttribute("Job") or "?"
		byJob[j] = byJob[j] or {}
		table.insert(byJob[j], got)
	end
	local parts = {}
	for j, list in byJob do
		local sum = 0
		for _, v in list do
			sum += v
		end
		table.insert(parts, `{j}={math.floor(sum / #list)}`)
	end
	table.sort(parts)
	return string.format("お金 平均%d 最小%d 最大%d 上限額以上%d/%d  [%s]", total // #players, lo, hi, capped, #players, table.concat(parts, " "))
end

local V3 = roblox.Vector3
local Common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local CombatService = rt.requireInstance(Common:FindFirstChild("CombatService"))
local MatchService = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Battle"):FindFirstChild("MatchService"))
local MapGeometry = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("MapGeometry"))
local function act(p)
	local c = p.Character
	local root = c and c:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local pos = root.CFrame.Position
	-- スタート地点（無敵エリア）にいたら城の中へ出す。模擬プレイヤーは出口までの道を探せないので、
	-- 出口から歩く時間は数えない（そのぶん本物より多めに稼ぐ「上限寄り」の数字になる）
	local _, built = MatchService.getMap()
	if built and MatchService.getPhase() == "running" and MapGeometry.isStartArea(built.dims, pos.X, pos.Z) then
		CombatService.graceMovement(c, 3)
		local sp = built.symbolPosition
		c:PivotTo(roblox.CFrame.new(sp + V3.new(math.random(-30, 30), 0, math.random(10, 40))))
		return
	end
	local best, bestD = nil, 80
	for _, m in rt.workspace:GetChildren() do
		if m:IsA("Model") and m ~= c and m:GetAttribute("Combatant") and m:GetAttribute("GuildId") ~= p:GetAttribute("GuildId") then
			local r = m:FindFirstChild("HumanoidRootPart")
			if r then
				local d = (r.CFrame.Position - pos).Magnitude
				if d < bestD then
					best, bestD = r.CFrame.Position, d
				end
			end
		end
	end
	-- 近くに敵がいなければ象徴へ向かって歩く（スタート地点の無敵エリアでは技が使えないので、まず外へ出る）
	local goal = best
	if not goal then
		local symbol = rt.workspace:FindFirstChild("Keepheart", true)
		goal = symbol and symbol.CFrame.Position
	end
	local dir = if goal then V3.new(goal.X - pos.X, 0, goal.Z - pos.Z) else V3.new(0, 0, -1)
	local dist = dir.Magnitude
	if dist < 0.1 then
		dir = V3.new(0, 0, -1)
	end
	if goal and dist > 8 then
		-- 移動の見張りに掛からない速さ（0.3 秒に 4 スタッド）。壁は模擬環境の歩行に任せる
		local hum = c:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:MoveTo(goal)
		end
		if best then
			root.CFrame = roblox.CFrame.new(pos + dir.Unit * math.min(4, dist - 6))
		end
	end
	rt:fireServer("UseSkill", p, math.random(1, 6), { dir = dir.Unit, target = best or pos + dir.Unit * 10 })
	if math.random() < 0.02 then
		rt:fireServer("QuickChat", p, math.random(1, 8))
	end
end

local function partCount()
	local n = 0
	for _, d in rt.workspace:GetDescendants() do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	return n
end

local minutes = 22
local rows = {}
local startWall = os.clock()
for minute = 1, minutes do
	local t0 = os.clock()
	for _ = 1, 200 do
		rt:run(0.3, 0.1)
		for _, p in players do
			act(p)
		end
	end
	local wall = os.clock() - t0
	table.insert(rows, { minute = minute, wall = wall, parts = partCount() })
	local rays = (rt.raycasts or 0) - (lastRays or 0)
	lastRays = rt.raycasts or 0
	print(string.format("%2d分  処理 %.2f秒  部品 %d  レイ %d  エラー %d  %s", minute, wall, rows[#rows].parts, rays, #rt.errors, moneyLine()))
end
print(string.format("合計 %.1f秒（早回し %d秒）", os.clock() - startWall, math.floor(rt.now)))
-- 1 試合目の結果（実績の報酬を含まない、試合のお金だけ）
local rows2 = {}
for _, p in players do
	local d = PlayerStore.get(p)
	local r = d and d.lastResult
	if r then
		table.insert(
			rows2,
			string.format("%s(%s) お金%d 勝ち=%s 貢献度%d", p.Name, p:GetAttribute("Job") or "?", r.money or 0, tostring(r.won), r.contribution or 0)
		)
	end
end
print("試合の結果：" .. table.concat(rows2, " / "))
for i, e in rt.errors do
	if i <= 5 then
		print("ERROR:", e)
	end
end
-- だんだん遅くなっていないか（後半の平均が前半の 2 倍を超えたら知らせる）
local half = math.floor(#rows / 2)
local a, b = 0, 0
for i, r in rows do
	if i <= half then
		a += r.wall
	else
		b += r.wall
	end
end
local slowdown = (b / (#rows - half)) / math.max(a / half, 1e-6)
print(string.format("後半 / 前半の処理時間：%.2f 倍", slowdown))
if #rt.errors > 0 or slowdown > 2 then
	process.exit(1)
end
