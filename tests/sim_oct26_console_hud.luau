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
		status.Position.X.Scale <= 0.95 and status.Position.Y.Offset >= 0 and status.Position.Y.Offset <= 8 and status.AnchorPoint.Y == 0,
		"12/4（#466）: console timer and castle owner sit at the top of the safe screen (no gap left for the default health bar)"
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
assert(layout.invitePosition().X.Offset <= layout.mapPosition().X.Offset - 150 - 8, "招待は地図の左側に離して置く")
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
assert(player.PlayerGui.BattleMoney.ChatMoney.Text == locale.t("hud.money", { amount = 7 }), "only the personal reward is displayed as money")
assert(not hud:FindFirstChild("GuildScoresTitle", true) and not hud:FindFirstChild("GuildPoints", true), "戦場の戦功表示を撤去")
-- 12/4ユーザー（#466）：Robloxの標準の体力のバー（ダメージで右上に出て、地図と時間を押し下げていた）は戦場で使わない
local battleInit = require("@lune/fs").readFile("src/client/battle/init.client.luau")
assert(battleInit:find("SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)", 1, true), "戦場では標準の体力のバーを出さない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS console HUD safe margins and PC gamepad layout")
