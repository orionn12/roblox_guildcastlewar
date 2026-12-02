--!strict
local Runtime = require("./sim/Runtime")
local manual = require("@lune/process").args[1] == "manual"
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local loadout = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Loadout)
local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
config.Match.SoldierTeamSize = 1 -- Isolate a single identity; the corps suite covers the production size of five.
local originalRandomKit = loadout.randomStarterKit
local kitDraws = 0
loadout.randomStarterKit = function(job)
	kitDraws += 1
	return originalRandomKit(job)
end
rt:runServerScript("Battle")
local observer = rt:addPlayer("RespawnObserver")
rt:run(15)
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
if manual then
	rt.workspace:SetAttribute("PrivateDebugOwner", 1001)
	rt.requireInstance(rt.game.ServerScriptService.Battle.BotService).setPerSide(1)
	rt:run(0.5)
end
local function guard()
	for _, entity in combat.allEntities() do
		if not entity.player and entity.alive then
			return entity
		end
	end
	return nil
end
local first = assert(guard(), "守備兵が出る")
assert(first.strength == (if manual then 1 else 0.7), "通常70%（#441）・専用テスト10割")
local bodyColors = assert(first.model:FindFirstChildOfClass("BodyColors"))
assert(first.model.Head.Color == bodyColors.HeadColor3 and bodyColors.HeadColor3.R > 0.5, "BodyColors must retain visible skin after avatar appearance loads")
assert(not first.model:FindFirstChild("GuardHelmet"), "#438 旧鎧の兜は付けない")
local originalJob = first.job
local originalName = first.model.Name
local originalActives = table.concat(first.actives, ",")
local originalPassives = table.concat(first.passives, ",")
local initialDraws = kitDraws
local function assertOriginalKit(entity)
	assert(entity.job == originalJob and entity.model.Name == originalName, "Respawn preserves the same guard identity and job")
	assert(table.concat(entity.actives, ",") == originalActives, "Respawn preserves all active skills and their slot order")
	assert(table.concat(entity.passives, ",") == originalPassives, "Respawn preserves all passive skills and their slot order")
	assert(kitDraws == initialDraws, "Respawn never draws a new kit")
end
assert(originalJob ~= "healer", "Lone guard is not a healer")
local side = first.guildId
local function aliveOnSide()
	for _, entity in combat.allEntities() do
		if entity.guildId == side and entity.alive then
			return entity
		end
	end
	return nil
end
first.humanoid.Health = 0
rt:run(14)
assert(not aliveOnSide(), "人の5秒より遅く、15秒未満では復活しない")
rt:run(2)
local second = assert(aliveOnSide(), "15秒を過ぎると復活")
assert(second.job == originalJob, "Respawn preserves job")
assertOriginalKit(second)
-- 11/28（#438）：兵士は読み込んだひな形の複製で作るので、生成の入口（SoldierArmor.create）で一度だけ失敗させる。
local armor = rt.requireInstance(rt.game.ServerScriptService.Battle.SoldierArmor)
local createAvatar = armor.create
local failOnce = true
armor.create = function(...)
	if failOnce then
		failOnce = false
		error("Expected transient avatar creation failure")
	end
	return createAvatar(...)
end
second.humanoid.Health = 0
rt:run(17)
assert(not aliveOnSide(), "連続死亡で18秒待つ")
rt:run(2)
assertOriginalKit(assert(aliveOnSide(), "18秒後に復活"))
assert(not failOnce, "Avatar creation failure was exercised without redrawing the guard kit")
armor.create = createAvatar
for _ = 1, 5 do
	local guard = assert(aliveOnSide())
	assert(guard.job == originalJob and guard.job ~= "healer", "Repeated solo deaths retain a fighting job")
	assertOriginalKit(guard)
	guard.humanoid.Health = 0
	rt:run(32)
end
assertOriginalKit(assert(aliveOnSide()))
if not manual then
	config.Match.SoldierTeamSize = 5
	rt.workspace:SetAttribute("PrivateDebugTeam", observer:GetAttribute("GuildId"))
	for index = 1, 4 do
		rt:addPlayer("SquadObserver" .. index)
	end
	rt:run(2) -- 12/2（#457）兵士は少しずつ出るので、そろうまで待つ
	local squad = {}
	local count = 0
	for _, entity in combat.allEntities() do
		if not entity.player and entity.alive then
			squad[entity.model.Name] = { job = entity.job, actives = table.concat(entity.actives, ","), passives = table.concat(entity.passives, ",") }
			count += 1
			entity.humanoid.Health = 0
		end
	end
	assert(count == 10, `Both human-free corps retain five soldiers each; actual {count}`)
	local squadDraws = kitDraws
	rt:run(32)
	local restored = 0
	for _, entity in combat.allEntities() do
		if not entity.player and entity.alive then
			local saved = assert(squad[entity.model.Name], "Each guard retains its own identity")
			assert(entity.job == saved.job, "Each guard retains its own job")
			assert(
				table.concat(entity.actives, ",") == saved.actives and table.concat(entity.passives, ",") == saved.passives,
				"Squad respawns do not exchange or redraw kits"
			)
			restored += 1
		end
	end
	assert(restored == count and kitDraws == squadDraws, "Both corps respawn without exchanging or redrawing any kit")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 守備兵の倍率・15秒復活・連続死亡18秒: " .. (if manual then "専用テスト" else "通常"))
