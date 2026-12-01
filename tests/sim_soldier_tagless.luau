--!strict
-- 12/1ユーザー（#455）：名前の札も陣営の印もない兵士が、動かずに立ったまま残る。
--   lune run tests/sim_soldier_tagless.luau [秒]
-- 人の出入り（兵士が退場する）・兵士が倒れる・城主交代のある試合を流し、毎秒、戦場にいる兵士の体を調べる。
-- 札（GuildTag）か輪郭（SideOutline）がない体、または倒れたのに立ったままの体が 1.5 秒より長く残ったら数える。
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")
local SECONDS = tonumber(process.args[1]) or 150
local rt = Runtime.new({ live = true, privateServerId = "tagless-case", jobId = "tagless-case" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds = 0.1
config.Match.DurationSeconds = SECONDS + 60
local bridge = rt.requireInstance(common.MatchBridge)
local first = rt:addPlayer("First")
local members = { [tostring(first.UserId)] = "tmp_A" }
local match = {
	matchId = "tagless",
	accessCode = "code",
	seed = 7,
	createdAt = rt.baseTime,
	initialOwner = "tmp_B",
	flags = {
		tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
		tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
	},
	members = members,
	mercenaries = { [tostring(first.UserId)] = true },
}
bridge.setMatch("tagless-case", match)
rt:runServerScript("Battle")
rt:run(2)
local combat = rt.requireInstance(common.CombatService)
local service = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)

local function isSoldier(m: any): boolean
	return m:IsA("Model") and m:GetAttribute("Defender") == true and m:FindFirstChildOfClass("Humanoid") ~= nil
end
local function upright(m: any): boolean
	local head = m:FindFirstChild("Head") or m:FindFirstChild("UpperTorso") or m:FindFirstChild("Torso")
	if not head then
		return true
	end
	local ok, up = pcall(function()
		return head.CFrame.UpVector.Y
	end)
	return not ok or up > 0.6
end

local since: { [any]: number } = {}
local reported: { [any]: boolean } = {}
local episodes = {}
local joined: { any } = {}
local t = 0
for _ = 1, SECONDS * 2 do
	rt:run(0.5, 0.25)
	t += 0.5
	-- 人が入る（兵士が余って退場する）・出る
	if t == 20 or t == 40 or t == 60 then
		local p = rt:addPlayer("Join" .. t)
		members[tostring(p.UserId)] = if t == 40 then "tmp_B" else "tmp_A"
		match.mercenaries[tostring(p.UserId)] = true
		table.insert(joined, p)
	elseif t == 90 or t == 110 then
		local p = table.remove(joined, 1)
		if p then
			rt:removePlayer(p)
		end
	end
	-- 戦っている兵士を倒す（倒れる・復活）
	if t % 7 == 0 then
		for _, e in combat.allEntities() do
			if not e.player and e.alive and math.random() < 0.3 then
				e.humanoid.Health = 0
			end
		end
	end
	for _, m in rt.workspace:GetChildren() do
		if isSoldier(m) then
			local downed = m:GetAttribute("Downed") == true
			local missing = m:FindFirstChild("GuildTag", true) == nil or m:FindFirstChild("SideOutline") == nil
			local standingDead = downed and upright(m)
			local entity = nil
			for _, e in combat.allEntities() do
				if e.model == m then
					entity = e
				end
			end
			if missing or standingDead then
				since[m] = since[m] or t
				if t - since[m] > 1.5 and not reported[m] then
					reported[m] = true
					table.insert(
						episodes,
						`{t}秒 {m.Name} 札{m:FindFirstChild("GuildTag", true) ~= nil} 輪郭{m:FindFirstChild("SideOutline") ~= nil} 倒れた{downed} 立ったまま{upright(
							m
						)} 登録{entity ~= nil} 城主{service.getOwner()}`
					)
				end
			else
				since[m] = nil
			end
		end
	end
end
for _, line in episodes do
	print("札のない兵士:", line)
end
print(`{SECONDS}秒で、札のない兵士・倒れたのに立ったままの兵士 {#episodes} 体`)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
if #episodes > 0 then
	process.exit(1)
end
print("PASS 札のない兵士が立ったまま残らない")
process.exit(0)
