--!strict
-- スマホの操作領域と施設アイコン、技の絵とゲージを確認する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local p = rt:addPlayer("MobileLayout")
rt:run(1)
assert(rt:invokeServer("LobbyRequest", p, "chooseStarter", "warrior").ok, "初期職を選ぶ")
assert(rt:invokeServer("LobbyRequest", p, "tutorialDone").ok, "案内を閉じる")
local ctx = rt:createClient(p, { touch = true })
rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
rt:run(1)
local shortcut = ctx.playerGui.LobbyUi.LobbyRobloxPlus
local purchases = 0
rt.services.MarketplaceService.PromptRobloxSubscriptionPurchase = function()
	purchases += 1
end
assert(shortcut.PlusGoldMultiplier.Text == "💰×1.2", "Plusの右下にお金の倍率")
rt:click(shortcut)
rt:run(0.3)
assert(
	purchases == 0 and ctx.playerGui.LobbyUi:FindFirstChild("RobloxPlusJoin", true),
	"ショートカットは購入ではなくクエストの加入欄を開く"
)
rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Ui).closePanels(ctx.playerGui.LobbyUi)
local bar = ctx.playerGui.LobbyUi.LobbyBar
for _, size in { roblox.Vector2.new(568, 320), roblox.Vector2.new(640, 360), roblox.Vector2.new(844, 390), roblox.Vector2.new(1024, 768) } do
	rt.workspace.CurrentCamera.ViewportSize = size
	rt.workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Fire()
	rt:run(0.1)
	local status = ctx.playerGui.LobbyTopUi.StatusBar:FindFirstChildOfClass("TextLabel")
	assert(status.TextScaled and not status.TextWrapped, "タッチ時の所持金/ポイントは1行の枠へ収める")
	local left = size.X - 12 - bar.Size.X.Offset
	assert(bar.AnchorPoint.X == 1 and left > size.X * 0.6, "#408: 施設を右下へ集める")
	local grid = bar:FindFirstChildOfClass("UIGridLayout")
	assert(grid.CellSize.X.Offset >= 44 and grid.CellSize.X.Offset <= 56, "タッチできる小さいアイコン")
	-- 11/18ユーザー指示：招待は上のバーの横へ移ったので、施設はPlus（高さ30＋上下の間隔10）の下から並べる。
	assert(size.Y - 58 - 12 - bar.Size.Y.Offset >= 40, "施設はPlusの下へ収まる")
	if size.Y >= 360 then
		assert(bar.Size.X.Offset == 2 * grid.CellSize.X.Offset + 6, "11/18: 高さが足りる画面では施設を2列にする")
	end
	local buttons = 0
	for _, child in bar:GetChildren() do
		if child:IsA("TextButton") then
			buttons += 1
		end
	end
	assert(buttons == 10, "全施設が利用できる")
end
local controls = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Controls)
controls.start()
local net = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net)
net.event("SkillResult"):FireClient(p, { t = "loadout", actives = { "staff_fireball", "staff_ice", "gstaff_quake", "staff_purify" } })
rt:run(0.2)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
for i = 1, 4 do
	local button = ctx.playerGui:FindFirstChild("Skill" .. i, true)
	assert(button and button.Disk.Icon.Size.X.Scale * button.Disk.Size.X.Scale >= 0.85, "技の絵はボタンの85%以上を使用")
	assert(button.CircularGauge and #button.CircularGauge:GetChildren() >= 80, "光る円ゲージを維持")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
do
	local battle = rt
	local rep = battle.game.ReplicatedStorage
	local events = battle.requireInstance(rep.Shared.Net)
	events.setup()
	local viewer = p
	viewer:LoadCharacterAsync()
	local client = ctx
	battle:require(client, rep.BattleClientModules.Hud).start()
	local guilds = {}
	for i = 1, 50 do
		table.insert(guilds, { id = tostring(i), name = string.rep("長いギルド名", 8), points = 999999999, players = 1 })
	end
	events.event("BattleState"):FireClient(viewer, { phase = "running", endsAt = 120, guilds = guilds, symbolHp = 50, symbolMax = 100 })
	events.event("Feed"):FireClient(viewer, { t = "money", total = 123456 })
	battle:run(0.3)
	local hud = client.playerGui.Hud
	assert(not hud:FindFirstChild("GuildScores") and not hud:FindFirstChild("GuildScoresTitle"), "50ギルドでも点数表示を生成しない")
	assert(string.find(client.playerGui.BattleMoney.ChatMoney.Text, "123456", 1, true), "お金だけを表示")
	assert(#battle.errors == 0, table.concat(battle.errors, "\n"))
end
print("✓ スマホ4寸法の施設アイコン安全領域と技アイコン/円ゲージ")
