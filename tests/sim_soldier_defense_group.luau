--!strict
-- 11/30ユーザー（#451）：守るときも兵士が味方の近くに集まり、連携して戦う。
--   lune run tests/sim_soldier_defense_group.luau group … 味方の人がいなければ、守る兵士は先頭の兵士のまわりにまとまって動く
--   lune run tests/sim_soldier_defense_group.luau human … 守る範囲にいる味方の人のまわりに集まる
--   lune run tests/sim_soldier_defense_group.luau help  … 守る範囲で戦っている味方（入口のマス）へ助けに行く
--   lune run tests/sim_soldier_defense_group.luau spread … 11/30（#452）人が立ち止まっていても、兵士は動きながらばらけ、離れすぎない
local R = require("@lune/roblox")
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")
local mode = process.args[1] or "group"
local rt = Runtime.new({ live = true, privateServerId = "defense-group", jobId = "defense-group" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds = 0.1
config.Symbol.SiegePerSecond = 0
local bridge = rt.requireInstance(common.MatchBridge)
local human = rt:addPlayer("Ally")
-- group では人は攻める側（出撃の間に置いたまま）。human/help では人は城主（守る側）。
local humanSide = if mode == "group" then "tmp_A" else "tmp_B"
bridge.setMatch("defense-group", {
	matchId = "defense",
	accessCode = "code",
	seed = 42,
	createdAt = rt.baseTime,
	initialOwner = "tmp_B",
	flags = {
		tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
		tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
	},
	members = { [tostring(human.UserId)] = humanSide },
	mercenaries = { [tostring(human.UserId)] = true },
})
rt:runServerScript("Battle")
rt:run(5) -- 12/2（#457）兵士は少しずつ出るので、そろうまで待つ
local combat = rt.requireInstance(common.CombatService)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local geometry = rt.requireInstance(shared.MapGeometry)
local mapGen = rt.requireInstance(shared.MapGen)
local map, built = match.getMap()
local function posOf(e): any?
	local ok, p = pcall(function()
		return e.root.CFrame.Position
	end)
	return if ok then p else nil
end
local function soldiers(id: string)
	local list = {}
	for _, e in combat.allEntities() do
		if not e.player and e.guildId == id and e.alive then
			table.insert(list, e)
		end
	end
	table.sort(list, function(a, b)
		return (a.guardNumber or 0) < (b.guardNumber or 0)
	end)
	return list
end
-- 攻める兵士は出撃の間から出さない（守る兵士の動きだけを見る）。
local function holdAttackers()
	for _, e in soldiers("tmp_A") do
		e.model:PivotTo(R.CFrame.new(0, 3, 30))
	end
end
local function flat(a, b): number
	return R.Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end
local entry: { number }? = nil
for _, d in { { 0, -1 }, { 1, 0 }, { -1, 0 } } do
	if mapGen.edge(map, map.symbol.x, map.symbol.y, map.symbol.x + d[1], map.symbol.y + d[2]) then
		entry = { map.symbol.x + d[1], map.symbol.y + d[2] }
		break
	end
end
assert(entry, "象徴の部屋の入口")
local ex, ez = geometry.cellCenter(built.dims, entry[1], entry[2])

if mode == "group" then
	local defenders = soldiers("tmp_B")
	assert(#defenders == 5, "城塞兵団5人: " .. #defenders)
	-- ばらばらの所から始めて、先頭のまわりにまとまるか
	for i, e in defenders do
		e.model:PivotTo(R.CFrame.new(built.symbolPosition + R.Vector3.new((i - 3) * 9, -2, 8)))
	end
	local close, total = 0, 0
	for step = 1, 60 do
		holdAttackers()
		rt:run(0.5, 0.25)
		if step > 16 then -- 8秒後から数える
			local list = soldiers("tmp_B")
			local leader = posOf(list[1])
			for i = 2, #list do
				local p = posOf(list[i])
				if leader and p then
					total += 1
					if flat(p, leader) <= config.Match.BotGroupRadius + 6 then
						close += 1
					end
				end
			end
		end
	end
	print(`先頭の近く（{config.Match.BotGroupRadius + 6}以内）にいた割合 {close}/{total}`)
	assert(total > 0 and close / total >= 0.7, "守る兵士は先頭のまわりにまとまって動く")
elseif mode == "human" then
	local defenders = soldiers("tmp_B")
	assert(#defenders == 4, "人1人＋兵士4人: " .. #defenders)
	local character = assert(human.Character, "人のキャラ")
	local spot = built.symbolPosition + R.Vector3.new(-10, -2, 10)
	local near = 0
	for _ = 1, 40 do
		holdAttackers()
		character:PivotTo(R.CFrame.new(spot))
		rt:run(0.5, 0.25)
	end
	for _, e in soldiers("tmp_B") do
		local p = posOf(e)
		if p and flat(p, spot) <= 16 then
			near += 1
		end
	end
	print(`味方の人の近く（16以内）に集まった兵士 {near}/4`)
	assert(near >= 3, "守る兵士は守る範囲にいる味方の人のまわりに集まる")
elseif mode == "spread" then
	local character = assert(human.Character, "人のキャラ")
	local spot = built.symbolPosition + R.Vector3.new(-10, -2, 10)
	local last: { [any]: any } = {}
	local moved: { [any]: number } = {}
	local pairSum, pairCount, tooClose, inside, samples = 0, 0, 0, 0, 0
	-- 人を毎回置き直すので、移動の不正防止で戻されないようにする（戻されると先頭が入れ替わる）。
	for step = 1, 80 do
		holdAttackers()
		character:PivotTo(R.CFrame.new(spot))
		combat.graceMovement(character, 5)
		rt:run(0.5, 0.25)
		if step > 36 then -- 出撃の間から歩いてくるのを待ち、18秒後から数える
			local list = soldiers("tmp_B")
			local ps = {}
			for _, e in list do
				local p = posOf(e)
				if p then
					table.insert(ps, p)
					if last[e] then
						moved[e] = (moved[e] or 0) + flat(p, last[e])
					end
					last[e] = p
					samples += 1
					if flat(p, spot) <= config.Match.BotSpreadMax + 5 then
						inside += 1
					end
				end
			end
			for i = 1, #ps do
				for j = i + 1, #ps do
					local d = flat(ps[i], ps[j])
					pairSum += d
					pairCount += 1
					if d < 2 then
						tooClose += 1
					end
				end
			end
		end
	end
	local still = 0
	for _, e in soldiers("tmp_B") do
		print(`兵士{e.guildId}#{e.guardNumber or 0} 22秒で動いた距離 {math.floor(moved[e] or 0)}`)
		if (moved[e] or 0) < 15 then
			still += 1
		end
	end
	local avg = if pairCount > 0 then pairSum / pairCount else 0
	print(
		`兵士どうしの平均の間 {math.floor(avg * 10) / 10}・2未満に重なった割合 {tooClose}/{pairCount}・人の近く（{config.Match.BotSpreadMax + 5}以内）{inside}/{samples}`
	)
	assert(still == 0, "人が立ち止まっていても守る兵士は動き続ける")
	assert(avg >= 6 and tooClose / math.max(1, pairCount) <= 0.1, "守る兵士はばらける")
	assert(samples > 0 and inside / samples >= 0.85, "守る兵士は離れすぎない")
else
	-- 人は象徴の部屋の奥、兵士の先頭も部屋の中。入口のマスで戦っている味方の兵士を、ほかの兵士が助けに行く。
	local character = assert(human.Character, "人のキャラ")
	local list = soldiers("tmp_B")
	assert(#list == 4, "人1人＋兵士4人: " .. #list)
	local victim = list[#list]
	local enemy = assert(soldiers("tmp_A")[1], "攻める兵士")
	local helpers = 0
	for _ = 1, 30 do
		holdAttackers()
		character:PivotTo(R.CFrame.new(built.symbolPosition + R.Vector3.new(0, -2, -12)))
		victim.model:PivotTo(R.CFrame.new(ex, built.symbolPosition.Y - 2, ez))
		local t = rt.workspace:GetServerTimeNow()
		victim.lastAttackedAt = t
		victim.lastAttacker = enemy
		victim.recentDamagers[enemy] = t
		rt:run(0.5, 0.25)
	end
	for i = 1, #list - 1 do
		local p = posOf(list[i])
		if p and flat(p, R.Vector3.new(ex, 0, ez)) <= 18 then
			helpers += 1
		end
	end
	print(`入口で戦う味方のところへ来た兵士 {helpers}/{#list - 1}`)
	assert(helpers >= 2, "守る兵士は守る範囲で戦っている味方を助けに行く")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(`PASS 守る兵士の連携（{mode}）`)
process.exit(0)
