--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local E = R.Enum
local states = {}
R.implementMethod("Humanoid", "ChangeState", function(h, state)
	states[h] = state
end)
local rt = Runtime.new({ live = true })
rt:mountProject("lobby.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
rt.requireInstance(rt.game.ServerScriptService.Common.SeatService).start()
local player = rt:addPlayer("Seated")
local other = rt:addPlayer("Other")
player:LoadCharacterAsync()
other:LoadCharacterAsync()
local h, otherH = player.Character.Humanoid, other.Character.Humanoid
h.UseJumpPower, h.JumpPower, h.Sit, otherH.Sit = true, 0, true, true
local ctx = rt:createClient(player)
local cas = ctx.values.game:GetService("ContextActionService")
local bindings = {}
local bind = cas.BindActionAtPriority
cas.BindActionAtPriority = function(self, name, callback, ...)
	bindings[name] = callback
	return bind(self, name, callback, ...)
end
local common = rt.game.ReplicatedStorage.ClientCommon
local ui = rt:require(ctx, common.Ui)
ui.setupLanguage()
ui.setupScreen()
rt:require(ctx, common.SeatControls).start()
rt:run(0.2)
local button = ctx.playerGui.SeatControls.StandUpButton
assert(button.Visible, "Stand button is visible while seated")
local input = { KeyCode = E.KeyCode.ButtonA, UserInputType = E.UserInputType.Gamepad1, Position = R.Vector3.zero }
local action = bindings.GuildStandUp
assert(action("GuildStandUp", E.UserInputState.Begin, input) == E.ContextActionResult.Sink, "Gamepad A/Cross handles stand")
rt:run(0.2)
assert(not h.Sit and h.JumpPower == 0 and otherH.Sit, "Stand releases only the caller without enabling jump")
assert(states[h] == E.HumanoidStateType.GettingUp and not button.Visible, "GettingUp state and button cleanup")
assert(action("GuildStandUp", E.UserInputState.Begin, input) == E.ContextActionResult.Pass, "Standing character passes normal A input")
h.Sit = true
local screen = ui.screen("SeatTestModal", 30)
local _, _, close = ui.panel(screen, "Menu")
rt:run(0.2)
assert(action("GuildStandUp", E.UserInputState.Begin, input) == E.ContextActionResult.Pass, "Menu confirm retains A input")
assert(h.Sit and not button.Visible, "Menu confirmation cannot also unseat")
close()
rt:run(1)
rt:click(button)
rt:run(0.2)
assert(not h.Sit, "Touch/mouse stand button works")
rt:run(1)
h.Sit = true
input.KeyCode, input.UserInputType = E.KeyCode.Space, E.UserInputType.Keyboard
action("GuildStandUp", E.UserInputState.Begin, input)
rt:run(0.2)
assert(not h.Sit and h.JumpPower == 0, "Space stands without jumping")
rt:run(1)
h.Sit = true
rt:pressKey(E.KeyCode.W)
rt:run(0.2)
assert(not h.Sit and h.JumpPower == 0, "#408: movement unseats without jumping")
rt:run(1)
h.Sit = true
ctx.uis.InputChanged:Fire({ KeyCode = E.KeyCode.Thumbstick1, Position = R.Vector3.new(0.5, 0, 0), UserInputType = E.UserInputType.Gamepad1 })
rt:run(0.2)
assert(not h.Sit, "#408: left stick unseats")
ctx.uis.InputChanged:Fire({ KeyCode = E.KeyCode.Thumbstick1, Position = R.Vector3.zero, UserInputType = E.UserInputType.Gamepad1 })
rt:run(1)
h.Health, h.Sit = 0, true
rt:fireServer("StandUp", player, other)
rt:run(0.2)
assert(h.Sit and otherH.Sit, "Dead player or forged target cannot release someone else's seat")
player:LoadCharacterAsync()
rt:run(0.2)
assert(not button.Visible, "Respawn hides the old seat action")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS seating: A/Cross, Space, touch, zero jump power, modal coexistence, own character only, death/respawn")
