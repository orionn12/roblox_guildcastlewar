--!strict
-- 11/28ユーザー（#442〜#444）：守る兵士は部屋に入りつつ、ときどき部屋のすぐ外へ出て索敵する。
-- 攻める兵士は先頭（人か兵士）に集まり、象徴の部屋に入れるところでは戦闘中でも部屋へ入ってとどまる。
local R = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, privateServerId = "tactics-case", jobId = "tactics-case" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds = 0.1
config.Symbol.SiegePerSecond = 0
local bridge = rt.requireInstance(common.MatchBridge)
local first = rt:addPlayer("Lone")
bridge.setMatch("tactics-case", {
	matchId = "tactics",
	accessCode = "code",
	seed = 42,
	createdAt = rt.baseTime,
	initialOwner = "tmp_B",
	flags = {
		tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
		tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
	},
	members = { [tostring(first.UserId)] = "tmp_A" },
	mercenaries = { [tostring(first.UserId)] = true },
})
rt:runServerScript("Battle")
rt:run(2)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local combat = rt.requireInstance(common.CombatService)
local geometry = rt.requireInstance(shared.MapGeometry)
local map, built = match.getMap()
local function cellOf(e): (number?, number?)
	local ok, p = pcall(function()
		return e.root.CFrame.Position
	end)
	if not ok or not e.root.Parent then
		return nil, nil
	end
	return geometry.worldToCell(built.dims, p.X, p.Z)
end
local function soldiers(id)
	local found = {}
	for _, e in combat.allEntities() do
		if not e.player and e.guildId == id and e.alive then
			table.insert(found, e)
		end
	end
	return found
end
-- 人は出撃の間に置いたまま（守る兵士が人を追いかけないようにする）。
local defenders = soldiers("tmp_B")
assert(#defenders == 5, "城塞兵団5人")
for _, e in defenders do
	e.model:PivotTo(R.CFrame.new(built.symbolPosition + R.Vector3.new(0, 0, 6)))
end
for _, e in soldiers("tmp_A") do
	e.model:PivotTo(R.CFrame.new(0, 3, 30)) -- 攻める兵士はいったん出撃の間へ
end
local inside, outside = 0, 0
for _ = 1, 90 do
	rt:run(1, 0.25)
	for _, e in soldiers("tmp_B") do -- 倒れて出直した兵士も数える
		do
			local cx, cy = cellOf(e)
			if cx == map.symbol.x and cy == map.symbol.y then
				inside += 1
			elseif cx and cy and math.abs(cx - map.symbol.x) + math.abs(cy - map.symbol.y) <= 2 then
				outside += 1
			end
		end
	end
end
assert(inside > 0, "守る兵士は象徴の部屋にも入る: " .. inside)
assert(outside > 0, "守る兵士はときどき部屋のすぐ外へ出て索敵する: " .. outside)
-- 攻める兵士：入口のマスにいれば、敵がいても象徴の部屋へ入ってとどまる。
local entry: { number }? = nil
for _, d in { { 0, -1 }, { 1, 0 }, { -1, 0 } } do
	local mapGen = rt.requireInstance(shared.MapGen)
	if mapGen.edge(map, map.symbol.x, map.symbol.y, map.symbol.x + d[1], map.symbol.y + d[2]) then
		entry = { map.symbol.x + d[1], map.symbol.y + d[2] }
		break
	end
end
assert(entry, "象徴の部屋の入口")
-- 攻める兵士が守る兵士に全員倒されていることがあるので、起き上がるまで待つ（復活は最大30秒）。
for _ = 1, 40 do
	if soldiers("tmp_A")[1] then
		break
	end
	rt:run(1, 0.25)
end
local attacker = assert(soldiers("tmp_A")[1], "遠征兵団の兵士")
local ex, ez = geometry.cellCenter(built.dims, entry[1], entry[2])
-- 押し戻されたときのように、出撃の間側の古い経由地を覚えたまま入口に来ても、部屋へ入ること。
local farX, farZ = geometry.cellCenter(built.dims, map.entrances[1], 1)
attacker.model:PivotTo(R.CFrame.new(farX, built.symbolPosition.Y - 1, farZ))
rt:run(1, 0.25) -- 城の入口のマスで、部屋への遠い経由地を覚えさせる
attacker.model:PivotTo(R.CFrame.new(ex, built.symbolPosition.Y - 1, ez))
-- 入口で守る兵士5人に倒されると「入るか」を確かめられないので、テストの中だけ倒れないようにする。
local function sturdy()
	attacker.humanoid.MaxHealth = 100000
	attacker.humanoid.Health = 100000
end
sturdy()
local entered = false
local trace = {}
for _ = 1, 30 do
	rt:run(0.5, 0.25)
	sturdy()
	if not attacker.alive then
		break
	end
	local cx, cy = cellOf(attacker)
	local ap = attacker.root.CFrame.Position
	local near = 0
	for _, d in soldiers("tmp_B") do
		local ok, dp = pcall(function()
			return d.root.CFrame.Position
		end)
		if ok and (dp - ap).Magnitude < 12 then
			near += 1
		end
	end
	table.insert(
		trace,
		`マス{cx},{cy} 位置{math.floor(ap.X)},{math.floor(ap.Z)} 速さ{attacker.humanoid.WalkSpeed} 詠唱{attacker.casting and "中" or "-"} 近くの守る兵士{near} 状態{attacker.model:GetAttribute(
			"StatusStun"
		)}/{attacker.model:GetAttribute("StatusRoot")}/{attacker.model:GetAttribute("Frozen")}`
	)
	if cx == map.symbol.x and cy == map.symbol.y then
		entered = true
		break
	end
end
if not entered then
	print("入口", entry[1], entry[2], ex, ez, "象徴", built.symbolPosition, "職", attacker.job)
	for _, line in trace do
		print("記録", line)
	end
end
assert(entered, "攻める兵士は入口から象徴の部屋へ入る（守る兵士がいても）")
local stayed = 0
for _ = 1, 8 do
	rt:run(0.5, 0.25)
	sturdy()
	local cx, cy = cellOf(attacker)
	if attacker.alive and cx == map.symbol.x and cy == map.symbol.y then
		stayed += 1
	end
end
assert(stayed >= 6, "部屋の中にとどまって象徴を削る: " .. stayed)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 守る兵士の部屋の外の索敵・攻める兵士の部屋への突入と滞在（#442・#444）")
