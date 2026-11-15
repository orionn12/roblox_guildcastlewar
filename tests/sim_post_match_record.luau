--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
local player = rt:addPlayer("Returning")
local ctx = rt:createClient(player)
player:LoadCharacterAsync()
local layout = rt.requireInstance(rt.game.ReplicatedStorage.Shared.LobbyLayout)
player.Character:PivotTo(R.CFrame.new(layout.roomCenter(2) + R.Vector3.new(0, 4, 2)))
local changed = R.Instance.new("BindableEvent")
local profile: any = {}
local source = {
	getProfile = function()
		return profile
	end,
	Changed = changed.Event,
}
rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient.PostMatchRecord).start(source)
assert(not player.PlayerGui:FindFirstChild("PostMatchRecord"), "No record in a normal lobby")
player:SetAttribute("PostMatchLobby", true)
player:SetAttribute("PostMatchRoom", 2)
player:SetAttribute("PostMatchId", "ended-match")
profile.lastResult = { matchId = "older-match", won = true }
changed:Fire("profile")
rt:run(0.1)
assert(not player.PlayerGui:FindFirstChild("PostMatchRecord"), "Never display a previous match to a new arrival")
profile.lastResult = {
	matchId = "ended-match",
	won = true,
	winnerName = "Castle Guild",
	contribution = 42,
	rank = 2,
	kills = 3,
	deaths = 1,
	assists = 4,
	money = 70,
	seen = true,
}
changed:Fire("profile")
rt:run(0.1)
local board = player.PlayerGui:FindFirstChild("PostMatchRecord")
assert(board and not board.ResetOnSpawn, "Room record survives character loading or respawn")
assert(board and board:FindFirstChild("RecordSummary", true).Text:find("42", 1, true), "Matching record remains after result window was dismissed")
local center = layout.roomCenter(2)
assert(board.Adornee.Position == center + R.Vector3.new(-13, 5, -1), "Record is anchored in the admitted participant's room")
assert(not board.Adornee.CanCollide and not board.Adornee.CanQuery, "Record does not block players or camera rays")
assert(board.AlwaysOnTop and board.Enabled, "Furniture cannot obscure the room record")
player.Character:PivotTo(R.CFrame.new(0, 4, 0))
rt:run(0.3)
assert(not board.Enabled, "Record is hidden outside its guild room even through walls")
player.Character:PivotTo(R.CFrame.new(center + R.Vector3.new(0, 4, 2)))
rt:run(0.3)
assert(board.Enabled, "Record returns when the participant comes back to the room")
local previous = board
changed:Fire("profile")
rt:run(0.1)
assert(player.PlayerGui:FindFirstChild("PostMatchRecord") == previous, "Unchanged profile does not rebuild the room record")
profile.lastResult.reason = "leftEarly"
changed:Fire("profile")
rt:run(0.1)
assert(
	not player.PlayerGui:FindFirstChild("PostMatchRecord") and not rt.workspace:FindFirstChild("PostMatchRecordAnchor"),
	"Early departure removes the board and anchor"
)
profile.lastResult.reason = nil
player:SetAttribute("PostMatchRoom", 17)
changed:Fire("profile")
rt:run(0.1)
assert(not player.PlayerGui:FindFirstChild("PostMatchRecord"), "Invalid room cannot show a board")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS post-match room record: matching result, seen result, no stale/early/invalid record, stable display")
