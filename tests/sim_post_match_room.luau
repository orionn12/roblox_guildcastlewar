--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage").Shared
local config = rt.requireInstance(shared.Config)
config.Match.CountdownSeconds, config.Match.DurationSeconds, config.Match.ResultSeconds, config.Match.RoomSecondsInTest = 0.2, 3, 0.1, 30
rt.requireInstance(shared.Net).setup()
local scripts = rt.game:GetService("ServerScriptService")
local match = rt.requireInstance(scripts.Battle.MatchService)
local combat = rt.requireInstance(scripts.Common.CombatService)
match.start()
local a, b = rt:addPlayer("Red"), rt:addPlayer("Blue")
rt:run(2)
assert(a:GetAttribute("GuildId") ~= b:GetAttribute("GuildId"), "players are opposing teams")
b.Character.Humanoid.Health = 0
rt:run(5)
assert(match.getPhase() == "rooms", "match opens the shared gathering")
assert(rt.workspace:FindFirstChild("Lobby") and not rt.workspace:FindFirstChild("GuildRooms"), "one common courtyard replaces isolated guild rooms")
local distance = (a.Character:GetPivot().Position - b.Character:GetPivot().Position).Magnitude
assert(distance > 8 and distance < 250, "opponents share a hall with separated gathering points")
assert(rt.workspace.Lobby:GetAttribute("CastleInterior") and rt.workspace.Lobby:FindFirstChild("RedCarpet"), "試合後も同じ城内ロビー")
assert(not rt.workspace.Lobby:FindFirstChild("NextMatchEntrance", true), "旧再戦入口を撤去")
for _, p in { a, b } do
	assert(p:GetAttribute("SocialRoom") and p.Character.Humanoid.Health > 0, "dead participants revive in the gathering")
	assert(not combat.entityOf(p), "gathering participants have no combat entity")
end
local hp = a.Character.Humanoid.Health
rt:fireServer("UseSkill", b, 1, { dir = roblox.Vector3.new(0, 0, -1) })
rt:run(1)
assert(a.Character.Humanoid.Health == hp, "skills cannot hurt gathering participants")
local common = rt.game.ServerScriptService.Common
local communication = rt.requireInstance(common.Communication)
communication.start()
local channels = rt.game:GetService("TextChatService").TextChannels
assert(channels.Public:GetAttribute("ChatDestination") == "public", "public remains available after match")
assert(communication.allyId(a) ~= communication.allyId(b), "opponents do not become allies in post-match lobby")
assert(not communication.canDeliver("team", a, b), "post-match opponent cannot receive allied chat")
local store = rt.requireInstance(common.PlayerStore)
local result = store.get(a).lastResult
assert(result and result.board and result.ranking, "lobby result retains standings and member statistics")
for _, rows in { result.board, result.ranking } do
	for _, row in rows do
		for _, value in row do
			assert(typeof(value) ~= "Color3" and typeof(value) ~= "Instance", "saved results contain DataStore-compatible values")
		end
	end
end
-- 11/11 Claude（A/B実機v155/v156）：ロビーの結果画面で臨時ギルドが「A」とだけ出ていた。戦場の画面と同じ「臨時ギルドA」にする
local ctx = rt:createClient(a)
local panel = rt:require(ctx, rt.game:GetService("ReplicatedStorage").ClientCommon.MatchResultPanel)
local screen = roblox.Instance.new("ScreenGui")
screen.Parent = ctx.playerGui
panel.open(screen, {
	won = false,
	winnerName = "A",
	ranking = { { id = "tmp_A", name = "A", temporary = true, points = 30 }, { id = "G1", name = "テスト用", temporary = false, points = 0 } },
})
local texts = {}
for _, item in screen:GetDescendants() do
	if item:IsA("TextLabel") then
		table.insert(texts, item.Text)
	end
end
local joined = table.concat(texts, "\n")
assert(string.find(joined, "臨時ギルドA", 1, true), "結果画面の順位・城主は臨時ギルドAと出す\n" .. joined)
assert(not string.find(joined, "臨時ギルドテスト用", 1, true) and string.find(joined, "テスト用", 1, true), "通常のギルド名はそのまま")
screen:Destroy()
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS post-match lobby revival, no combat, distinct public/allied text and temporary names in the lobby result")
