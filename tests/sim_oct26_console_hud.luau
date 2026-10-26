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
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS console HUD safe margins and PC gamepad layout")
