--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local net = rt.requireInstance(shared.Net)
net.setup()
local p = rt:addPlayer("RespawnPad")
p:LoadCharacterAsync()
local ctx = rt:createClient(p)
ctx.uis.GamepadEnabled, ctx.uis.KeyboardEnabled, ctx.uis.MouseEnabled = true, false, false
local common = rt.game.ReplicatedStorage.ClientCommon
local ui = rt:require(ctx, common.Ui)
ui.setupScreen()
rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.Hud).start()
local gui = ctx.values.game:GetService("GuiService")
local navigation = rt:require(ctx, common.GamepadNavigation)
local sets = { { index = 1, job = "warrior" }, { index = 2, job = "archer" }, { index = 3, job = "mage" } }
p.Character.Humanoid.Health = 0
net.event("Feed"):FireClient(p, { t = "respawn", at = rt.workspace:GetServerTimeNow() + 20, sets = sets, activeSet = 1 })
rt:run(0.4)
local chooser = ctx.playerGui.Hud:FindFirstChild("JobChooser", true)
assert(chooser.Visible and gui.SelectedObject == chooser.Set_1, "death automatically focuses an equipment set without pressing Y")
assert(navigation.blocked(), "respawn navigation prevents movement and skill bindings from consuming menu input")
assert(
	not ctx.playerGui.Hud:FindFirstChild("SpectatePrevBtn", true) and not ctx.playerGui.Hud:FindFirstChild("SpectateNextBtn", true),
	"manual spectator switching arrows are removed"
)
for i = 1, 3 do
	local button = chooser["Set_" .. i]
	local previous, following = chooser["Set_" .. (if i > 1 then i - 1 else 3)], chooser["Set_" .. (if i < 3 then i + 1 else 1)]
	assert(button.NextSelectionLeft == previous and button.NextSelectionUp == previous, "left and up select the previous equipment set")
	assert(button.NextSelectionRight == following and button.NextSelectionDown == following, "right and down select the next equipment set")
end
local chosen = {}
net.event("ChangeJob").OnServerEvent:Connect(function(_, index)
	table.insert(chosen, index)
end)
gui.SelectedObject = chooser.Set_1.NextSelectionRight
rt:click(gui.SelectedObject)
assert(chosen[1] == 2, "activating the highlighted set sends its slot index")
-- A fresh death/state update destroys old buttons, so focus must recover inside the chooser.
net.event("Feed"):FireClient(p, { t = "respawn", at = rt.workspace:GetServerTimeNow() + 20, sets = sets, activeSet = 2 })
rt:run(0.4)
assert(gui.SelectedObject and gui.SelectedObject:IsDescendantOf(chooser), "rebuilding sets never leaves focus on a destroyed button")
p.Character.Humanoid.Health = 100
rt:run(0.3)
assert(not chooser.Visible and not navigation.blocked(), "respawn hides the modal scope and restores combat input")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS respawn gamepad focus, four-direction links, slot activation, repeated death and input release")
