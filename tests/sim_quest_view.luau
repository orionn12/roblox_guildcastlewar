--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local p = rt:addPlayer("QuestView")
rt:run(1)
local profile = rt:invokeServer("LobbyRequest", p, "getState").profile
assert(#profile.quests == 6, "ロビーから日替わり3件/週替わり3件が届く")
local ctx = rt:createClient(p)
local starter = rt.game:GetService("StarterPlayer").StarterPlayerScripts.LobbyClient
local rep = rt.game:GetService("ReplicatedStorage")
local state = rt:require(ctx, starter.State)
state.profile = profile
state.board = {}
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local screen = ui.screen("QuestView")
rt:require(ctx, starter.JournalPanel).open(screen, "quests")
local row = screen:FindFirstChild("Quest_daily_match", true)
assert(row and row.Text:find("0/1", 1, true), "正しい部品に未達成の値")
profile.quests[1].progress, profile.quests[1].completed = 1, true
state.Changed:Fire("profile")
rt:run(0.2)
row = screen:FindFirstChild("Quest_daily_match", true)
assert(row.Text:find("1/1", 1, true) and row.Text:find("報酬受取済み", 1, true), "開いたままでも達成表示が更新")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ クエストのロビー配信・部品の正しい値・開いたままの更新 OK")
