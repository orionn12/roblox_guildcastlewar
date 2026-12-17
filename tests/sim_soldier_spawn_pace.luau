--!strict
-- 12/2ユーザー（#457）：兵士が増えたとき一時的に重くなった。足りない兵士を一度にまとめて作っていた（片側30体で1回の処理が約0.5秒）。
--   lune run tests/sim_soldier_spawn_pace.luau
-- 1回の調整では全陣営あわせて4体まで作り、1体ごとに1フレーム休む。足りない分は次の調整で出し、最後は必要な数がそろう。
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local corps = rt.requireInstance(rt.game.ReplicatedStorage.Shared.CorpsRules)
corps.missing = function()
	return 12
end
match.soldierTeams = function()
	return {
		{ id = "tmp_A", name = "Expedition Corps", color = R.Color3.fromRGB(200, 60, 60), humans = 0 },
		{ id = "tmp_B", name = "Fortress Corps", color = R.Color3.fromRGB(60, 110, 210), humans = 0 },
	}
end
match.humanTeams = function()
	return {}
end
match.getOwner = function()
	return "tmp_B"
end
match.getPhase = function()
	return "running"
end
match.spawnCFrameFor = function()
	return R.CFrame.new(0, 3, 20)
end
match.getMap = function()
	return {}, {}
end
match.decorate = function() end
match.ensureGuild = function()
	return 1
end
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
combat.start({
	canFight = function()
		return false
	end,
	symbolAttackable = function()
		return false
	end,
	symbolPosition = function()
		return nil
	end,
	onSymbolHit = function() end,
	onDeath = function() end,
	guildIndex = function()
		return 1
	end,
})
local bots = rt.requireInstance(rt.game.ServerScriptService.Battle.BotService)
local function count(side: string): number
	local n = 0
	for _, e in combat.allEntities() do
		if e.guildId == side then
			n += 1
		end
	end
	return n
end
-- 1回の調整（中で1体ごとに休む）を走らせ、終わるまで待つ
local done = false
rt:spawn(function()
	bots.reconcile()
	done = true
end)
for _ = 1, 100 do
	if done then
		break
	end
	rt:run(0.1)
end
assert(done, "1回の調整が終わる")
print(`1回目の調整：遠征 {count("tmp_A")}体・城塞 {count("tmp_B")}体`)
assert(count("tmp_A") + count("tmp_B") == 4, "1回の調整では全陣営あわせて4体まで（一度にまとめて作らない）")
for _ = 1, 7 do
	rt:spawn(bots.reconcile)
	rt:run(0.5)
end
print(`8回目まで：遠征 {count("tmp_A")}体・城塞 {count("tmp_B")}体`)
assert(count("tmp_A") == 12 and count("tmp_B") == 12, "足りない分は次の調整で出し、必要な数がそろう")
-- 少しずつ出しても、陣営ごとの職業の組み合わせは同じ（全体の数で順番を決めると偏る）
local function jobs(side: string): string
	local list = {}
	for _, e in combat.allEntities() do
		if e.guildId == side then
			table.insert(list, e.job)
		end
	end
	table.sort(list)
	return table.concat(list, ",")
end
print(`遠征 {jobs("tmp_A")} / 城塞 {jobs("tmp_B")}`)
assert(jobs("tmp_A") == jobs("tmp_B"), "どちらの陣営も同じ職業の組み合わせ")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 兵士は少しずつ出す（1回の調整で4体まで・陣営ごとの職業は同じ組み合わせ）")
