--!strict
local Runtime = require("./sim/Runtime")
local manual = require("@lune/process").args[1] == "manual"
local rt = Runtime.new()
rt:mountProject("battle.project.json")
rt:runServerScript("Battle")
rt:addPlayer("RespawnObserver")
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
assert(first.strength == (if manual then 1 else 0.65), "通常65%・専用テスト10割")
local bodyColors = assert(first.model:FindFirstChildOfClass("BodyColors"))
assert(first.model.Head.Color == bodyColors.HeadColor3 and bodyColors.HeadColor3.R > 0.5, "BodyColors must retain visible skin after avatar appearance loads")
assert(first.model.GuardHelmet.CFrame.Position.Y > first.model.Head.CFrame.Position.Y, "The helmet crown leaves the face open")
local originalJob = first.job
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
second.humanoid.Health = 0
rt:run(17)
assert(not aliveOnSide(), "連続死亡で18秒待つ")
rt:run(2)
assert(aliveOnSide(), "18秒後に復活")
for _ = 1, 5 do
	local guard = assert(aliveOnSide())
	assert(guard.job == originalJob and guard.job ~= "healer", "Repeated solo deaths retain a fighting job")
	guard.humanoid.Health = 0
	rt:run(32)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 守備兵の倍率・15秒復活・連続死亡18秒: " .. (if manual then "専用テスト" else "通常"))
