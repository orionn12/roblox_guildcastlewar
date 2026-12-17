--!strict
local R = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local p = rt:addPlayer("RespawnPad")
p:LoadCharacterAsync()
local ctx = rt:createClient(p)
ctx.uis.GamepadEnabled, ctx.uis.KeyboardEnabled = true, false
local ui = rt:require(ctx, rep.ClientCommon.Ui)
ui.setupScreen()
local mode = rt:require(ctx, rep.ClientCommon.InputMode)
mode.observe({ UserInputType = R.Enum.UserInputType.Gamepad1, KeyCode = R.Enum.KeyCode.ButtonA })
local nav = rt:require(ctx, rep.ClientCommon.GamepadNavigation)
nav.start()
local client = rt.game.StarterPlayer.StarterPlayerScripts.BattleClient
rt:require(ctx, client.Hud).start()
rt:require(ctx, client.SymbolPointer).start()
local symbol = R.Instance.new("Part")
symbol.Name, symbol.Parent = "Keepheart", rt.workspace
net.event("BattleState"):FireClient(p, { phase = "running", symbolHp = 1775, symbolMax = 3550 })
net.event("Feed"):FireClient(p, {
	t = "respawn",
	at = rt.workspace:GetServerTimeNow() + 10,
	sets = { { index = 1, job = "warrior" }, { index = 2, job = "mage" }, { index = 3, job = "healer" } },
})
p.Character.Humanoid.Health = 0
rt:run(0.1)
local chooser = ctx.playerGui:FindFirstChild("JobChooser", true)
local gs = ctx.values.game:GetService("GuiService")
assert(chooser and chooser.Visible and chooser:FindFirstChild("Set_3"), "死亡時に3セットを選べる")
gs.SelectedObject = chooser.Set_2
assert(ui.inputBlocked(), "死亡時の選択中は移動を止める")
p.Character.Humanoid.Health = 300
rt:run(0.1)
assert(not chooser.Visible and gs.SelectedObject == nil and not ui.inputBlocked(), "復活後は選択と移動ロックを終了")
local other = ui.frame(ctx.playerGui.Hud, { Name = "OtherModal" })
local button = ui.button(other, "Other", function() end)
ui.modal(other)
gs.SelectedObject = button
rt:run(0.1)
assert(gs.SelectedObject == button, "復活後も他の窓の選択を奪わない")
local bar = ctx.playerGui:FindFirstChild("SymbolHealth")
assert(bar and bar.Enabled and bar.Adornee == symbol and not bar.Active, "象徴に操作を奪わないHPバー")
assert(not bar.ResetOnSpawn, "復活しても象徴のHPバーを破棄しない")
assert(
	bar.StudsOffsetWorldSpace == R.Vector3.zero and bar.StudsOffset.Y > symbol.Size.Y / 2 and bar.StudsOffset.Y <= symbol.Size.Y / 2 + 1,
	"象徴のHPはキャラと同じく結晶の真上（#432・#446）"
)
assert(math.abs(bar:FindFirstChild("Fill", true).Size.X.Scale - 0.5) < 0.001, "サーバーの象徴HPに同期")
net.event("BattleState"):FireClient(p, { phase = "rooms", symbolHp = 3550, symbolMax = 3550 })
rt:run(0.1)
assert(not bar.Enabled, "試合終了後は象徴バーを消す")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 復活後パッド操作復帰・別窓の選択維持・象徴頭上HP同期")
