--!strict
-- 11/30ユーザー：ときどき棒立ちの兵士がいる。生きている兵士が長く動かないままになっていないかを確かめる。
--   lune run tests/sim_soldier_idle.luau [攻め|守り] [秒]
-- 人1人（遠征兵団）＋兵士の試合を流し、生きている兵士が IDLE 秒以上ほぼ同じ場所にいたら数える。
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")
local mode = process.args[1] or "attack"
local SECONDS = tonumber(process.args[2]) or 240
local IDLE = 8
local rt = Runtime.new({ live = true, privateServerId = "idle-case", jobId = "idle-case" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds = 0.1
config.Match.DurationSeconds = SECONDS + 60
config.Symbol.SiegePerSecond = 0 -- 城主が入れ替わらないように（同じ立場の動きを長く見る）
local bridge = rt.requireInstance(common.MatchBridge)
local human = rt:addPlayer("Lone")
bridge.setMatch("idle-case", {
	matchId = "idle",
	accessCode = "code",
	seed = 42,
	createdAt = rt.baseTime,
	initialOwner = if mode == "defend" then "tmp_A" else "tmp_B",
	flags = {
		tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
		tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
	},
	members = { [tostring(human.UserId)] = "tmp_A" },
	mercenaries = { [tostring(human.UserId)] = true },
})
rt:runServerScript("Battle")
rt:run(2)
local combat = rt.requireInstance(common.CombatService)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local geometry = rt.requireInstance(shared.MapGeometry)
local _, built = match.getMap()
-- 人は動かさない（出撃の間か、城主なら象徴の横で立ったまま）。強くして倒れないようにする。
local track: { [any]: { pos: any, since: number, reported: boolean } } = {}
local episodes = {}
local t = 0
for _ = 1, SECONDS do
	rt:run(1, 0.25)
	t += 1
	local hh = human.Character and human.Character:FindFirstChildOfClass("Humanoid")
	if hh then
		hh.MaxHealth, hh.Health = 1e6, 1e6
	end
	for _, e in combat.allEntities() do
		if not e.player and e.alive and match.getPhase() == "running" then
			local ok, p = pcall(function()
				return e.root.CFrame.Position
			end)
			if ok then
				local s = track[e]
				-- 弓を引いている間（決まりで止まる）と詠唱中は、止まっていても棒立ちではない。
				if not s or (p - s.pos).Magnitude > 2 or e.casting or e.humanoid.WalkSpeed < 1 then
					track[e] = { pos = p, since = t, reported = false }
				elseif t - s.since >= IDLE and not s.reported then
					s.reported = true
					local cx, cy = geometry.worldToCell(built.dims, p.X, p.Z)
					table.insert(
						episodes,
						`{t}秒 {e.guildId} {e.name} マス{cx},{cy} 象徴まで{math.floor((p - built.symbolPosition).Magnitude)} 速さ{e.humanoid.WalkSpeed} 位置{math.floor(
							p.X
						)},{math.floor(p.Z)}`
					)
				end
			end
		end
	end
end
for _, line in episodes do
	print("止まったまま:", line)
end
print(`{mode}：{SECONDS}秒で、{IDLE}秒以上止まった兵士 {#episodes} 回`)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
if #episodes > 0 then
	process.exit(1)
end
print("PASS 生きている兵士が長く棒立ちにならない")
process.exit(0)
