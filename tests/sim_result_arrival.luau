--!strict
local Runtime = require("./sim/Runtime")
local early = require("@lune/process").args[1] == "early"
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local player = rt:addPlayer("ReturningFighter")
rt:run(0.5)
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
local data = store.get(player)
data.starterChosen, data.tutorialDone = true, true
data.lastResult = { at = rt.workspace:GetServerTimeNow(), won = true, money = 123, winnerName = "Arrival Guild" }
-- 帰還部屋の中央掲示は撤去し、個人の結果画面だけを残す。
player:SetAttribute("PostMatchLobby", true)
player:SetAttribute("PostMatchRoom", 1)
player:SetAttribute("PostMatchId", "arrival-result")
data.lastResult.matchId = "arrival-result"
if early then
	data.lastResult = { at = rt.workspace:GetServerTimeNow(), reason = "leftEarly", won = false, money = 0, matchId = "unfinished" }
end
local ctx = rt:createClient(player)
rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
rt:run(3)
local gui = ctx.playerGui:FindFirstChild("LobbyUi")
assert(
	not ctx.playerGui:FindFirstChild("PostMatchRecord") and not rt.workspace:FindFirstChild("PostMatchRecordAnchor"),
	"帰還部屋の中央に戦歴を重複表示しない"
)
if early then
	assert(gui and not gui:FindFirstChild("PanelTitle", true), "rejoining after leaving an unfinished match does not open a defeat panel")
	assert(not gui:FindFirstChild("LobbyRewardPopup", true), "early departure does not show a match reward popup")
	assert(data.lastResult.reason == "leftEarly" and data.lastResult.matchId == "unfinished", "departure accounting remains saved")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("PASS early departure remains recorded without a defeat panel on rejoin")
	return
end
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
