--!strict
-- 黒帯・復活ピン・操作配置・標準味方チャット送信を確認する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local p = rt:addPlayer("TouchActions")
p:LoadCharacterAsync()
p:SetAttribute("AllyChatId", "match:allies")
rt.requireInstance(rt.game.ServerScriptService.Common.Communication).start(false)
local ctx = rt:createClient(p, { touch = true })
local ui = rt:require(ctx, rep.ClientCommon.Ui)
ui.setupScreen()
rt:require(ctx, rep.ClientCommon.ChatChannels).start()
local modules = rt.game.StarterPlayer.StarterPlayerScripts.BattleClient
rt:require(ctx, modules.CameraController).start()
for _, size in { roblox.Vector2.new(844, 390), roblox.Vector2.new(1920, 1080), roblox.Vector2.new(1024, 768) } do
	rt.workspace.CurrentCamera.ViewportSize = size
	rt:run(0.1)
	assert(not ctx.playerGui:FindFirstChild("CameraBounds"), "横長/標準/タブレットで黒マスクを生成しない")
end
rt:require(ctx, modules.Hud).start()
rt:require(ctx, modules.Minimap).start()
net.event("MapLayout")
	:FireClient(
		p,
		{ width = 7, height = 9, cellSize = 32, startDepth = 40, plazaDepth = 32, edges = {}, cells = {}, entrances = {}, symbol = { x = 4, y = 9 } }
	)
rt:run(0.2)
local map = ctx.playerGui.Minimap.MapFrame
local touchTarget = map:FindFirstChildWhichIsA("TextButton", true)
assert(touchTarget, "地図からピンを選べる")
local pinsSent = 0
net.event("PlacePin").OnServerEvent:Connect(function()
	pinsSent += 1
end)
rt:pressKey(roblox.Enum.KeyCode.G)
rt:pressKey(roblox.Enum.KeyCode.H)
rt:run(0.05)
assert(pinsSent == 2, "G/Hから攻撃・危険ピンを送れる")
rt:require(ctx, modules.QuickChat).start()
local gear = ctx.playerGui.BattleSettings.SettingsButton
rt:require(ctx, rep.ClientCommon.Controls).start()
rt:click(gear)
rt:run(0.1)
assert(
	ctx.playerGui.BattleSettingsPanel.DisplayOrder > ctx.playerGui.SkillBar.DisplayOrder,
	"戦場の設定は技ボタンの上に表示して入力を受ける"
)
ui.closePanels(ctx.playerGui.BattleSettingsPanel)
local help = ctx.playerGui.HudTop.HelpButton
assert(gear.Position.X.Offset <= help.Position.X.Offset - help.Size.X.Offset - 3, "設定はヘルプの左")
local layout = rt:require(ctx, rep.ClientCommon.BattleHudLayout)
-- A change in window width can leave the map size unchanged. Both buttons
-- must move when the match status switches between compact and full size.
local view = rt.workspace.CurrentCamera
for _, size in { roblox.Vector2.new(705, 338), roblox.Vector2.new(1280, 720), roblox.Vector2.new(1024, 768) } do
	view.ViewportSize = size
	-- Lune stores the property without dispatching Roblox's resize event.
	view:GetPropertyChangedSignal("ViewportSize"):Fire()
	rt:run(0.1)
	assert(help.Position.X.Offset == layout.helpPosition().X.Offset, "ヘルプの位置が画面幅に追従しない")
	assert(gear.Position.X.Offset == layout.settingsPosition().X.Offset, "画面幅の変更で設定が城主名に残る")
	assert(
		gear.Size.X.Offset == help.Size.X.Offset and gear.Position.X.Offset + 3 <= help.Position.X.Offset - help.Size.X.Offset,
		"設定とヘルプの間隔"
	)
end
local invite = layout.invitePosition()
assert(invite.X.Offset <= map.Position.X.Offset - map.Size.X.Offset - 8, "招待の右端は地図の左端より左")
local toggle = ctx.playerGui.ChatOverlay.ChatComposer.QuickChatButton
assert(toggle.Parent.Name == "ChatComposer" and toggle.Position.X.Scale == 1, "#408: 定型文は一行チャットの右端")
rt:run(2.5)
local function send()
	rt:click(toggle)
	rt:run(0.05)
	rt:click(ctx.playerGui.QuickChat.QuickMenu.Quick1)
	rt:run(0.1)
end
local errorsShown = 0
local toast = ui.toast
ui.toast = function(message, kind)
	if kind == "error" then
		errorsShown += 1
	end
	toast(message, kind)
end
rt.onChatSend = function()
	return { Status = roblox.Enum.TextChatMessageStatus.Sending }
end
send()
assert(errorsShown == 0, "送信中は失敗通知を出さない")
rt.onChatSend = nil
assert(
	#rt.chatSends == 1 and rt.chatSends[1].channel:GetAttribute("ChatDestination") == "team" and rt.chatSends[1].text == "集まれ！",
	"通常の味方チャットへ定型文を送る"
)
assert(#rt:remoteFired("QuickChat") == 0, "専用の未フィルター配信は使わない")
send()
assert(#rt.chatSends == 1, "定型文の連打を抑える")
rt:run(2.1)
rt.onChatSend = function()
	error("通信障害の検査")
end
send()
rt.onChatSend = nil
rt:run(2.1)
send()
assert(#rt.chatSends == 3, "失敗後も送信処理が固まらず再送できる")
assert(
	rt.game:GetService("TextChatService").ChatInputBarConfiguration.TargetTextChannel:GetAttribute("ChatDestination") == "team",
	"味方タブを送信先へ"
)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 全画面・ピン復活・ボタン配置・標準味方チャットと障害回復")
