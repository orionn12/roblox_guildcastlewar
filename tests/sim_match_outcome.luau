--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
config.Match.CountdownSeconds, config.Match.DurationSeconds = 0, 1
rt.requireInstance(rt.game.ServerScriptService.Battle.BotService).start = function() end
rt:runServerScript("Battle")
local player = rt:addPlayer("EndViewer")
local ctx = rt:createClient(player)
rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.Hud).start()
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
for _ = 1, 32 do
	if match.getPhase() == "ended" then
		break
	end
	rt:run(0.25)
end
assert(match.getPhase() == "ended", "match reaches its end")
local character = player.Character
assert(
	character:GetAttribute("MatchFinished") and character.HumanoidRootPart.Anchored and character.Humanoid.WalkSpeed == 0,
	"match end freezes the player on the server"
)
local title = ctx.playerGui.Result:FindFirstChild("OutcomeTitle", true)
assert(title and title.AnchorPoint.X == 0.5 and title.Position.Y.Scale == 0.5, "outcome is prominent and centered immediately")
local net = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net)
local locale = rt:require(ctx, rt.game.ReplicatedStorage.Shared.Locale)
for _, result in { { won = true, key = "result.win" }, { won = false, key = "result.lose" }, { draw = true, key = "result.draw" } } do
	net.event("Feed"):FireClient(player, { t = "rooms" })
	net.event("Feed"):FireClient(player, { t = "outcome", won = result.won, draw = result.draw })
	assert(ctx.playerGui.Result:FindFirstChild("OutcomeTitle", true).Text == locale.t(result.key), "win/lose/draw use the correct centered label")
end
rt:run(config.Match.ResultSeconds + 0.5)
assert(
	match.getPhase() == "rooms" and not character.HumanoidRootPart.Anchored and not character:GetAttribute("MatchFinished"),
	"Studio return restores movement after the short result pause"
)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS immediate centered outcomes, authoritative freeze and restored movement after return")
