-- 2026-10-03 の会社決定（設計書 11.1b）のうち、戦場のルールを確かめる：
--  G-10 復活時間（1回目5秒、倒されるたびに+3秒・最大15秒、60秒生き延びるごとに-3秒）
--  G-11 スタート地点の無敵エリア（中では技が使えない・中の人はダメージを受けない・城主ギルドは入れない）
--  G-4  象徴が割られたら、割ったギルド以外の全員をスタート地点へ戻す
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local V3, CF = roblox.Vector3, roblox.CFrame

local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.Symbol.MaxHp = 1
config.Symbol.InvulnerableSeconds = 1
config.Symbol.SiegePerSecond = 0 -- 囲まれて削れる仕組み（#350）は sim_oct28_core で確認
config.Match.HoldToWinSeconds = 3600
config.Match.DurationSeconds = 3600
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local MapGeometry = rt.requireInstance(shared:FindFirstChild("MapGeometry"))
local scripts = rt.game:GetService("ServerScriptService")
local combat = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("CombatService"))
local store = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("PlayerStore"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()
local alice, bob = rt:addPlayer("Alice"), rt:addPlayer("Bob") -- 練習試合では赤・青に分かれる
store.get(alice).stats.matches = 10 -- 一般プレイヤー（ベテラン）として G-10 ペナルティを検証
store.get(bob).stats.matches = 10
rt:run(14)
assert(match.getPhase() == "running", "match starts")
local _, built = match.getMap()
local function inStart(p)
	local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	return r ~= nil and MapGeometry.isStartArea(built.dims, r.CFrame.Position.X, r.CFrame.Position.Z)
end
local function place(p, pos)
	combat.graceMovement(p.Character, 5)
	p.Character:PivotTo(CF.new(pos))
end
local function respawnWait(p)
	-- 無敵エリアの中では倒れないので、城の中（エリアの外）へ出してから倒す
	place(p, built.symbolPosition + V3.new(0, 0, 8))
	rt:run(0.3)
	local h = p.Character:FindFirstChildOfClass("Humanoid")
	local before = #rt:remoteFired("Feed")
	h.Health = 0
	rt:run(0.3)
	local fired = rt:remoteFired("Feed")
	for i = #fired, before + 1, -1 do
		local d = fired[i].args[1]
		if fired[i].to == p and d.t == "respawn" then
			return math.floor(d.at - (rt.baseTime + rt.now) + 0.3 + 0.5)
		end
	end
	error("respawn notice not sent")
end
local function waitRespawn(p)
	for _ = 1, 80 do
		rt:run(0.25)
		local h = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
		if h and h.Health > 0 then
			return
		end
	end
	error("did not respawn")
end

-- G-10：1回目5秒 → 8 → 11 → 14 → 15（上限）
local waits = {}
for _ = 1, 5 do
	table.insert(waits, respawnWait(alice))
	waitRespawn(alice)
end
assert(table.concat(waits, ",") == "5,8,11,14,15", "respawn waits grow by 3 up to 15: " .. table.concat(waits, ","))
-- 61秒生き延びると3秒減る（15 → 12）
rt:run(61)
local afterSurvive = respawnWait(alice)
assert(afterSurvive == 12, "surviving 60s reduces the wait by 3 (" .. afterSurvive .. ")")
waitRespawn(alice)

-- C-20 新兵の加護：新兵（matches < 3）は倒されてもペナルティ加算がなく常に基本5秒
local charlie = rt:addPlayer("Charlie")
rt:run(2)
local charlieWaits = {}
for _ = 1, 3 do
	table.insert(charlieWaits, respawnWait(charlie))
	waitRespawn(charlie)
end
assert(table.concat(charlieWaits, ",") == "5,8,11", "new players use the common respawn penalty: " .. table.concat(charlieWaits, ","))

-- G-11：スタート地点の中では技が使えない
local startPos = built.startSpawns[1].Position
place(alice, startPos)
rt:run(0.5)
assert(inStart(alice), "Alice is in the start area")
local a = combat.entityOf(alice)
assert(not combat.useSkill(a, 1, V3.new(0, 0, -1)), "skills cannot be used inside the start area")

-- G-11：中にいる人はダメージを受けない（外から撃たれても）
local b = combat.entityOf(bob)
place(bob, startPos + V3.new(0, 0, -(startPos.Z + 3))) -- 無敵エリアのすぐ外（北）
place(alice, startPos)
rt:run(0.5)
local hp = alice.Character:FindFirstChildOfClass("Humanoid").Health
for slot = 1, 6 do
	combat.useSkill(b, slot, V3.new(0, 0, 1))
	rt:run(0.6)
end
assert(alice.Character:FindFirstChildOfClass("Humanoid").Health >= hp, "players inside the start area take no damage")

-- G-4：象徴を割ると、割ったギルド以外の全員がスタート地点へ戻る
place(bob, built.symbolPosition + V3.new(0, 0, 5))
-- Keep the other character away so #351 does not correctly prioritize her over the symbol.
place(alice, built.symbolPosition + V3.new(30, 0, 20))
rt:run(2)
b = combat.entityOf(bob)
b.actives = { "sword_slash", "sword_rush" }
b.cooldowns, b.gcdUntil = {}, 0
assert(combat.useSkill(b, 1, V3.new(0, 0, -1)) or combat.useSkill(b, 2, V3.new(0, 0, -1)), "Bob attacks the symbol")
rt:run(3)
assert(match.getOwner() == b.guildId, "Bob's guild captures the castle")
assert(inStart(alice), "the other guild is sent back to the start area")
assert(not inStart(bob), "the capturing guild stays in the castle")

-- G-11：城主ギルドはスタート地点に入れない（押し出される）
place(bob, startPos)
rt:run(1)
assert(not inStart(bob), "the owner guild is pushed out of the start area")

-- C-41 象徴の危機アラート（城主ギルドへの防衛支援トースト）：
-- 残HPが50%以下、20%以下になった時に城主ギルドのプレイヤーへ警告が届き、攻撃側ギルドには届かない
match.setSymbolHpForTest(100, 100)
match.hitSymbolForTest(alice, 60) -- 100 -> 40 (<=50%)
rt:run(0.2)
local alerted50Bob, alerted50Alice = false, false
for _, f in rt:remoteFired("Feed") do
	local d = f.args[1]
	if d.t == "toast" and d.message == "symbol.danger50" then
		if f.to == bob then
			alerted50Bob = true
		elseif f.to == alice then
			alerted50Alice = true
		end
	end
end
assert(not alerted50Bob, "owner guild no longer receives danger50 toast alert (C-41)")
assert(not alerted50Alice, "attacker guild does not receive danger50 toast alert (C-41)")
local attacked50Alice = false
for _, f in rt:remoteFired("Feed") do
	local d = f.args[1]
	if d.t == "toast" and d.message == "symbol.attack50" and f.to == alice then
		attacked50Alice = true
	end
end
assert(not attacked50Alice, "attacker guild no longer receives attack50 toast alert (C-65)")

match.hitSymbolForTest(alice, 25) -- 40 -> 15 (<=20%)
rt:run(0.2)
local alerted20Bob, alerted20Alice = false, false
for _, f in rt:remoteFired("Feed") do
	local d = f.args[1]
	if d.t == "toast" and d.message == "symbol.danger20" then
		if f.to == bob then
			alerted20Bob = true
		elseif f.to == alice then
			alerted20Alice = true
		end
	end
end
assert(not alerted20Bob, "owner guild no longer receives danger20 toast alert (C-41)")
assert(not alerted20Alice, "attacker guild does not receive danger20 toast alert (C-41)")
local attacked20Alice = false
for _, f in rt:remoteFired("Feed") do
	local d = f.args[1]
	if d.t == "toast" and d.message == "symbol.attack20" and f.to == alice then
		attacked20Alice = true
	end
end
assert(not attacked20Alice, "attacker guild no longer receives attack20 toast alert (C-65)")

-- 会社決定：ほかの所属ギルドの参戦による敵対通知は撤去
local store = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("PlayerStore"))
store.update(alice, function(d)
	d.guildIds = d.guildIds or {}
	table.insert(d.guildIds, "OTHER1")
end)
local before = #rt:remoteFired("Notify")
match.ensureGuild("OTHER1", "後から来た団", roblox.Color3.fromRGB(120, 200, 120))
rt:run(0.3)
local warned, warnedBob = false, false
local fired = rt:remoteFired("Notify")
for i = before + 1, #fired do
	local m = fired[i].args[1]
	if type(m) == "table" and m.key == "guild.enemyNotice" then
		if fired[i].to == alice then
			warned = true
		elseif fired[i].to == bob then
			warnedBob = true
		end
	end
end
assert(not warned, "removed enemy guild notices stay absent even for multi-guild members")
assert(not warnedBob, "players not in that guild are not warned")

-- 6章の仮決定：活躍は試合に出た全員のうち貢献度の上位3割（2人なら上位1人だけ）。
-- ここでは順位のルールだけを見るので、最低ラインは 0 にする
config.Money.ActiveScoreThreshold = 0
-- 順位検査は新パッシブの自動回復や同点に依存させない。
for _, entity in { a, b } do
	for key, value in entity.contribution do
		if type(value) == "number" then
			entity.contribution[key] = 0
		end
	end
	entity.contribution.moved = 100
end
a.contribution.damage = 10000
b.contribution.damage = 100

match.setRemaining(1)
rt:run(4)
local results = {}
for _, e in rt:remoteFired("Feed") do
	if e.args[1].t == "result" then
		results[e.to] = e.args[1]
	end
end
local activeCount = 0
local board
for _, event in rt:remoteFired("BattleState") do
	local state = event.args[1]
	if state.result and state.result.board then
		board = state.result.board
	end
end
assert(results[alice] and results[bob] and board, "both players receive results and the final board")
for _, row in board do
	if row.active then
		activeCount += 1
	end
end
-- 試合中のお金は獲得済み貢献に従う。最終順位の活躍表示は成績表で検査する。
assert(activeCount == 1, `only the top 30% are counted as active ({activeCount})`)

-- 11.1b：1 試合のギルド数に上限はない。ギルドが 10 を超えても、チームの色が重ならない（チームの区別・チャットが混ざらない）
for i = 1, 24 do
	match.ensureGuild("MANY" .. i, "多数の団" .. i, roblox.Color3.fromRGB(200, 60, 60))
	-- ギルドマークを決めていないギルドの枠色は、パレット（MarkColors 色）の範囲に収める
	local model = roblox.Instance.new("Model")
	local head = roblox.Instance.new("Part")
	head.Name = "Head"
	head.Parent = model
	match.decorate(model, "MANY" .. i)
	local tag = head:FindFirstChild("GuildTag") or model:FindFirstChildWhichIsA("BillboardGui", true)
	assert(tag, "name tag is created")
	local markColor = tag:GetAttribute("MarkColor")
	assert(markColor >= 1 and markColor <= config.Guild.MarkColors, `default mark color out of range: {markColor}`)
	model:Destroy()
end
local teamColors = {}
for _, team in rt.game:GetService("Teams"):GetChildren() do
	local n = team.TeamColor.Name
	assert(not teamColors[n], "team colors must be unique: " .. n)
	teamColors[n] = true
end

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 会社決定の戦場ルール（復活時間・無敵エリア・城主交代）の統合テスト OK")
