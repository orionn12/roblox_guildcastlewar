--!strict
local Runtime = require("./sim/Runtime")
local Enum = require("@lune/roblox").Enum
local console = require("@lune/process").args[1] ~= "pc"
local rt = Runtime.new()
rt:mountProject("battle.project.json")
rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
local player = rt:addPlayer("HudViewer")
player:LoadCharacterAsync()
local ctx = rt:createClient(player)
ctx.uis.GamepadEnabled = true
ctx.values.game:GetService("GuiService").IsTenFootInterface = function()
	return console
end
rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.Hud).start()
local status = player.PlayerGui.HudTop:FindFirstChild("MatchStatus", true)
assert(status, "match status exists")
local timer = status:FindFirstChild("Timer")
assert(timer.TextScaled and not timer.TextWrapped, "Timer fits a single line even when controller text scaling changes")
assert(timer.Size.X.Offset >= 96 and timer.Size.Y.Offset == -6, "Timer has width and vertical inset for all digits")
if console then
	assert(status.Parent.ScreenInsets == Enum.ScreenInsets.CoreUISafeInsets, "console status uses the full safe screen instead of the topbar strip")
	assert(
		status.Position.X.Scale <= 0.95 and status.Position.Y.Offset >= 32 and status.AnchorPoint.Y == 0,
		"console timer and castle owner stay inside the screen margin"
	)
else
	assert(status.Parent.ScreenInsets == Enum.ScreenInsets.TopbarSafeInsets, "PC retains its topbar layout")
	assert(status.Position.X.Scale == 1, "a PC controller does not activate console overscan layout")
end
local help = player.PlayerGui.HudTop:FindFirstChild("HelpButton", true)
local layout = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.BattleHudLayout)
if console then
	assert(help.Position.Y.Scale == 0 and help.AnchorPoint.Y == 0, "Xbox help stays at the top")
	assert(help.Position.Y.Offset == status.Position.Y.Offset, "Help and status share a row")
	assert(layout.invitePosition().Y.Offset >= status.Position.Y.Offset + status.Size.Y.Offset + 12, "Invite is below status")
end
assert(layout.mapTop() >= layout.invitePosition().Y.Offset + 44 + 8, "Invite never overlaps map")
player:SetAttribute("GuildId", "MINE")
local net = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net)
net.event("BattleState"):FireClient(player, {
	phase = "running",
	guilds = {
		{ id = "MINE", name = "Mine", points = 12, players = 1 },
		{ id = "ENEMY", name = "Enemy", points = 34, players = 2 },
	},
})
net.event("Feed"):FireClient(player, { t = "money", total = 7 })
rt:run(0.2)
local hud = player.PlayerGui.Hud
local locale = rt:require(ctx, rt.game.ReplicatedStorage.Shared.Locale)
assert(hud:FindFirstChild("PersonalMatchReward", true).Text == locale.t("hud.money", { amount = 7 }), "only the personal reward is displayed as money")
assert(hud:FindFirstChild("GuildScoresTitle", true).Text == locale.t("hud.guildScores"), "the faction list is explicitly labelled as scores")
local points = {}
for _, object in hud:GetDescendants() do
	if object.Name == "GuildPoints" then
		points[object.Text] = true
	end
end
assert(
	points[locale.t("hud.guildPoints", { amount = 12 })] and points[locale.t("hud.guildPoints", { amount = 34 })],
	"both faction scores retain their points unit"
)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS console HUD safe margins and PC gamepad layout")
