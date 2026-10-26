--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local player = rt:addPlayer("ReturningFighter")
rt:run(0.5)
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
local data = store.get(player)
data.starterChosen, data.tutorialDone = true, true
data.lastResult = { at = rt.workspace:GetServerTimeNow(), won = true, money = 123, winnerName = "Arrival Guild" }
local ctx = rt:createClient(player)
rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
rt:run(3)
local gui = ctx.playerGui:FindFirstChild("LobbyUi")
assert(gui and gui:FindFirstChild("PanelTitle", true), "result opens automatically at the destination lobby")
local found = false
for _, item in gui:GetDescendants() do
	if item:IsA("TextLabel") and item.Text:find("Arrival Guild", 1, true) then
		found = true
	end
end
assert(found, "the opened panel is the returned match result")
local close = gui:FindFirstChild("PanelClose", true)
assert(close, "result can be dismissed")
rt:click(close)
rt:run(1)
assert(not gui:FindFirstChild("PanelTitle", true), "refresh does not reopen an already displayed result")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS result opens on lobby arrival and stays dismissed after refresh")
