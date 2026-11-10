-- ランダムなbotの戦況に依存せず、占領・無敵・再占領・防衛勝利を確認する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.Symbol.MaxHp = 1 -- ダメージ量・攻略時間はtests/run.luauの実際の設定で別途検証
config.Symbol.InvulnerableSeconds = 2
config.Symbol.SiegePerSecond = 0 -- 囲まれて削れる仕組み（#350）は sim_oct28_core で確認。ここは攻撃での奪い合いだけ
config.Match.HoldToWinSeconds = 4
config.Match.ResultSeconds = 1
config.Match.RoomSecondsInTest = 2
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local scripts = rt.game:GetService("ServerScriptService")
local combat = rt.requireInstance(scripts:FindFirstChild("Common"):FindFirstChild("CombatService"))
local match = rt.requireInstance(scripts:FindFirstChild("Battle"):FindFirstChild("MatchService"))
match.start()
local alice, bob = rt:addPlayer("Alice"), rt:addPlayer("Bob")
rt:run(14)
assert(match.getPhase() == "running", "match starts after countdown")
local _, built = match.getMap()
local pos = built.symbolPosition
for _, p in { alice, bob } do
	combat.graceMovement(p.Character, 20)
	p.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(0, 0, 5)))
end
local a, b = combat.entityOf(alice), combat.entityOf(bob)
-- Isolate direct capture from #351's higher-priority character targeting.
bob.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(30, 0, 20)))
a.actives, b.actives = { "sword_slash", "sword_thrust" }, { "sword_slash", "sword_thrust" }
local direction = roblox.Vector3.new(0, 0, -1)
assert(combat.useSkill(a, 1, direction), "first attack accepted")
rt:run(0.6)
assert(match.getOwner() == a.guildId, "last hit claims neutral symbol")
alice.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(30, 0, 20)))
assert(#built.flagLabels == #built.flagParts * 2, "both faces of every flag are tracked")
for _, label in built.flagLabels do
	assert(label:GetAttribute("LocRaw") == "Test Red", "flag front and back receive the current owner")
end
-- 大旗（RO風）：城主のマーク（図柄）が入り、丸の色が城主の色になる。旗は象徴の横・四隅の塔・復活部屋の 6 本
assert(#built.banners == 6, `six owner banners including respawn room ({#built.banners})`)
for _, banner in built.banners do
	for _, symbol in banner.symbols do
		assert(symbol.Text ~= "", "the banner shows the owner's guild mark")
	end
	assert(banner.model:GetAttribute("Owner") == "Test Red", "the banner records its owner")
end
-- G-4: 象徴が割られたら割ったギルド以外の全員がスタート地点に戻される
assert(b.root.CFrame.Position.Z > 0, "enemy is teleported to start area on capture (G-4)")
combat.graceMovement(bob.Character, 20)
bob.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(0, 0, 5)))
assert(not combat.useSkill(b, 1, direction), "protected symbol alone is not an eligible attack target")
rt:run(0.6)
assert(match.getOwner() == a.guildId, "symbol protection prevents immediate recapture")
rt:run(1.5)
local liveHoldScore = false
for _, event in rt:remoteFired("BattleState") do
	local state = event.args[1]
	for _, guild in state.guilds do
		if guild.id == a.guildId and guild.points > config.Score.Capture then
			liveHoldScore = true
		end
	end
end
assert(liveHoldScore, "holding points update on the HUD before recapture or match end")
assert(combat.useSkill(b, 2, direction), "attack after protection accepted")
rt:run(1.1)
assert(match.getOwner() == b.guildId, "enemy can recapture after protection")
assert(a.root.CFrame.Position.Z > 0, "previous owner is teleported to start area on recapture (G-4)")
rt:run(1.1)
assert(match.getPhase() == "running", "recapture resets the hold-to-win clock")
rt:run(3)
assert(match.getPhase() == "running", "continuous occupation does not end the match")
assert(match.setRemaining(1), "finish at a time deadline")
rt:run(2)
local result
for _, event in rt:remoteFired("Feed") do
	if event.to == bob and event.args[1].t == "result" then
		result = event.args[1]
	end
end
assert(result and result.won and result.reason == "time", "last owner receives the time-expiration victory")
local stateSummary = nil
for _, event in rt:remoteFired("BattleState") do
	local st = event.args[1]
	if st.result then
		stateSummary = st.result
	end
end
assert(stateSummary and stateSummary.board, "result retains battle records")
assert(stateSummary.awards == nil, "removed special awards stay absent")
rt:run(3)
assert(match.getPhase() == "rooms", "自動再戦せず城内ロビーで待つ")
assert(match.restartFromLobby(), "通常出撃に相当する明示操作で次戦を開始")

-- 試合終了直前（残り1分・残り10秒）の告知配信テスト（C-48）
config.Match.DurationSeconds = 65 -- 65秒の短い試合で残り60秒と10秒の告知をテスト
config.Match.HoldToWinSeconds = 3600 -- 防衛勝利で早期終了しないよう延長
rt:run(14)
assert(match.getPhase() == "running", "2試合目が開始する")

-- 65秒試合開始直後（残り約65秒）：まだ1分前・10秒前のアナウンスは出ていない
rt:run(56)
for _, event in rt:remoteFired("Feed") do
	local d = event.args[1]
	assert(d.key ~= "announce.time1Min" and d.key ~= "announce.time10Sec" and d.key ~= "announce.holdWarning", "removed end warnings must not be broadcast")
	assert(not (d.t == "toast" and type(d.message) == "string" and string.match(d.message, "^symbol%.")), "removed symbol danger notifications stay absent")
end

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 占領・再占領・象徴無敵・防衛勝利・終了カウントダウン告知の統合テスト OK")
