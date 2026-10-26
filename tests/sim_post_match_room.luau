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
local chat = rt.game:GetService("TextChatService")
local channels = roblox.Instance.new("Folder")
channels.Name, channels.Parent = "TextChannels", chat
local general = roblox.Instance.new("TextChannel")
general.Name, general.Parent = "RBXGeneral", channels
local teamChannel = roblox.Instance.new("TextChannel")
teamChannel.Name, teamChannel.Parent = "RBXTeam" .. a.Team.TeamColor.Name, channels
local input = roblox.Instance.new("ChatInputBarConfiguration")
input.Parent = chat
local ctx = rt:createClient(a)
local chatSetup = rt:require(ctx, rt.game:GetService("StarterPlayer").StarterPlayerScripts.BattleClient.ChatSetup)
chatSetup.start()
assert(input.TargetTextChannel == general, "gathering defaults to chat with all participants")
a:SetAttribute("SocialRoom", false)
rt:run(0.1)
assert(input.TargetTextChannel == teamChannel, "next battle restores team chat")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 試合後に敵味方が同じ広場へ集合・倒れた参加者復活・戦闘不可 OK")
