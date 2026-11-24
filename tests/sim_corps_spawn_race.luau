--!strict
-- アバター生成中に兵団の統合や試合終了が起きても、古い陣営を復活させない。
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
if require("@lune/process").args[1] == "before" then
	rt.sources["src/server/battle/BotService.luau"] = require("@lune/fs").readFile("build/nov24_before_spawn_race.luau")
end
rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local present, ended, humans = true, false, 0
local args = require("@lune/process").args
local mode = if args[1] == "before" then args[2] else args[1]
match.soldierTeams = function()
	return if present then { { id = "tmp_A", name = "Expedition Corps", color = R.Color3.fromRGB(200, 60, 60), humans = humans } } else {}
end
match.humanTeams = function()
	return {}
end
match.getOwner = function()
	return "tmp_B"
end
match.getPhase = function()
	return if ended then "ended" else "running"
end
match.spawnCFrameFor = function()
	return R.CFrame.new(0, 3, 20)
end
match.getMap = function()
	return {}, {}
end
match.decorate = function() end
local resurrected = 0
match.ensureGuild = function()
	if not present then
		resurrected += 1
	end
	return 1
end
local create = rt.services.Players.CreateHumanoidModelFromDescription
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
rt.services.Players.CreateHumanoidModelFromDescription = function(...)
	if mode == "end" then
		ended = true
	elseif mode == "join" then
		humans = 5 -- 生成を待つ間に人だけで定員を満たす。
	else
		present = false -- 生成を待つ間に、受け入れギルドとの統合が確定する。
	end
	return create(...)
end
local bots = rt.requireInstance(rt.game.ServerScriptService.Battle.BotService)
bots.reconcile()
-- 次の調整処理が誤生成を片付ける前に確認する。
assert(#combat.allEntities() == 0, "生成中の統合・満員・試合終了を最初のreconcileで検出し、兵士を登録しない")
bots.reconcile()
assert(resurrected == 0, "生成待ちの間に統合された兵団をensureGuildで復活させない")
assert(#combat.allEntities() == 0, "統合済み陣営の兵士を後から登録しない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS アバター生成中の統合・満員・試合終了で不要な兵士を一度も登録しない")
