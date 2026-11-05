--!strict
-- 味方フレームのHP・戦闘不能・所属変更をPC/タッチで確認する。
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local replicated = rt.game:GetService("ReplicatedStorage")
rt.requireInstance(replicated.Shared.Net).setup()
local me = rt:addPlayer("Me")
me:LoadCharacterAsync()
me:SetAttribute("GuildId", "ally")
local touch = process.args[1] == "phone"
local ctx = rt:createClient(me, { touch = touch })
local hud = rt:require(ctx, rt.game:GetService("StarterPlayer").StarterPlayerScripts.BattleClient.Hud)
hud.start()
local allies = {}
for i = 1, 6 do
	local p = rt:addPlayer("Ally" .. i)
	p:LoadCharacterAsync()
	p:SetAttribute("GuildId", "ally")
	p:SetAttribute("Job", "gunner")
	table.insert(allies, p)
end
local enemy = rt:addPlayer("Enemy")
enemy:LoadCharacterAsync()
enemy:SetAttribute("GuildId", "enemy")
rt:run(0.5)
local frame = ctx.playerGui.Hud:FindFirstChild("AllyFrames", true)
assert(frame and frame.Visible, "味方がいると表示する")
local selector = rt:require(ctx, replicated.ClientCommon.Ui).screen("ChatDestinationUi", 4)
local destinations = rt:require(ctx, replicated.ClientCommon.Ui).frame(selector, { Name = "Destinations", Visible = true })
rt:run(0.5)
assert(frame.Visible == touch, "PCの会話先選択中は味方一覧を隠し、スマホの離れた一覧は残す")
destinations.Visible = false
rt:run(0.5)
assert(frame.Visible, "会話先を閉じたら味方一覧を戻す")
destinations.Visible, selector.Enabled = true, false
rt:run(0.5)
assert(frame.Visible, "無効な会話UIは味方一覧を隠さない")
selector:Destroy()
local function text(value: string): TextLabel?
	for _, d in frame:GetDescendants() do
		if d:IsA("TextLabel") and d.Text == value and d.Parent.Visible then
			return d
		end
	end
	return nil
end
assert(text("Enemy") == nil and text("Me") == nil, "敵と自分を味方枠へ混ぜない")
assert(text("Ally1") and text("Ally5") and not text("Ally6"), "最大5人を表示する")
-- 実際の投影はStudioで確認。ここでは画面外への投影を明示し、距離更新経路を通す。
local onScreen = false
rt.worldToViewport = function()
	return roblox.Vector3.new(2000, 100, 1), onScreen
end
rt.workspace.CurrentCamera.ViewportSize = roblox.Vector2.new(844, 390)
local position = roblox.Vector3.new(0, 5, 0)
local target = roblox.Vector3.new(100, 5, 0)
me.Character.HumanoidRootPart.Anchored = true
me.Character.HumanoidRootPart.CFrame = roblox.CFrame.new(position)
allies[1].Character.HumanoidRootPart.Anchored = true
allies[1].Character.HumanoidRootPart.CFrame = roblox.CFrame.new(target)
local clients = rt.game:GetService("StarterPlayer").StarterPlayerScripts.BattleClient
rt:require(ctx, clients.Minimap).start()
rt:require(ctx, clients.SymbolPointer).start()
local net = rt.requireInstance(replicated.Shared.Net)
-- Distinct values catch accidental cross-wiring between timer, symbol, personal HP and income.
local mine = me.Character:FindFirstChildOfClass("Humanoid")
mine.MaxHealth = 240
mine.Health = 73.2
net.event("Feed"):FireClient(me, { t = "money", total = 321 })
net.event("BattleState"):FireClient(me, {
	phase = "running",
	endsAt = rt.workspace:GetServerTimeNow() + 125,
	symbolHp = 37,
	symbolMax = 200,
	owner = "enemy",
	ownerName = "EnemyCastle",
	guilds = {
		{ id = "ally", name = "FriendlyGuild", players = 7, points = 112 },
		{ id = "enemy", name = "EnemyCastle", players = 2, points = 345 },
	},
})
rt:run(0.1)
local selfBar = ctx.playerGui.SelfHpBar
assert(selfBar.Adornee == me.Character.Head and selfBar.Enabled, "自分の頭へHPを表示する")
assert(selfBar.HpBar:FindFirstChildOfClass("TextLabel").Text == "74 / 240", "自分の実HPを切り上げ表示する")
assert(math.abs(selfBar.HpBar:FindFirstChildOfClass("Frame").Size.X.Scale - 0.305) < 0.001, "自分のHPバーの割合")
local timer = ctx.playerGui:FindFirstChild("Timer", true)
assert(timer.Text == "2:04", "サーバー時刻から残り時間を表示する")
local function contains(parent: Instance, value: string): boolean
	for _, item in parent:GetDescendants() do
		if item:IsA("TextLabel") and string.find(item.Text, value, 1, true) then
			return true
		end
	end
	return false
end
assert(contains(ctx.playerGui.Hud, "321"), "試合収入は所持金や戦功と混ぜない")
assert(contains(ctx.playerGui.HudTop.MatchStatus, "城主：EnemyCastle"), "城主名を試合情報へ表示する")
local scores = ctx.playerGui.Hud.GuildScores
assert(contains(scores, "112") and contains(scores, "345"), "各ギルドの戦功を正しい行へ表示する")
for _, row in scores:GetChildren() do
	if row:IsA("Frame") then
		if contains(row, "FriendlyGuild") then
			assert(contains(row, "112") and row.LayoutOrder == 2, "味方の戦功と順位")
		elseif contains(row, "EnemyCastle") then
			assert(contains(row, "345") and row.LayoutOrder == 1, "城主の戦功と順位")
		end
	end
end
net.event("MapLayout"):FireClient(me, {
	width = 7,
	height = 9,
	cellSize = 32,
	startDepth = 40,
	plazaDepth = 32,
	edges = {},
	cells = {},
	entrances = {},
	symbol = { x = 4, y = 9 },
})
net.event("BattleState"):FireClient(me, { phase = "running", endsAt = 120, symbolHp = 100, symbolMax = 100, guilds = {} })
local symbol = roblox.Instance.new("Part")
symbol.Name = "Keepheart"
symbol.Anchored = true
symbol.CFrame = roblox.CFrame.new(target)
symbol.Parent = rt.workspace
rt.services.CollectionService:AddTag(symbol, "Keepheart")
net.event("BattleState"):FireClient(me, { phase = "running", endsAt = 120, symbolHp = 37, symbolMax = 200, guilds = {} })
net.event("Pin"):FireClient(me, { id = 1, kind = "attack", pos = target, from = "Ally1", lifetime = 10 })
rt:run(0.5)
local worldBar = symbol.WorldSymbolBar
assert(worldBar.Adornee == symbol and worldBar.Enabled, "象徴自身の上へHPを表示する")
assert(contains(worldBar, "象徴 37 / 200"), "象徴のHPを自分のHPと混ぜない")
assert(math.abs(worldBar:FindFirstChild("WorldSymbolFill", true).Size.X.Scale - 0.185) < 0.001, "象徴の実HP割合")
assert(text("28m"), "味方100スタッドの距離は28m")
local pin = ctx.playerGui.Minimap:FindFirstChild("PinPointer", true)
assert(pin and pin.Visible and pin.Distance.Text == "28m", "画面外のピンも同じ距離を表示する")
local pointer = ctx.playerGui.SymbolPointer:FindFirstChild("Pointer", true)
assert(pointer and pointer.Visible and string.find(pointer.Distance.Text, "28m", 1, true), "象徴も同じ距離を表示する")
onScreen = true
rt:run(0.1)
assert(not pin.Visible and not pointer.Visible, "目標が画面内にある間は画面端の案内を隠す")
onScreen = false
rt:run(0.1)
assert(pin.Visible and pointer.Visible, "目標が画面外へ出たら案内を再表示する")
local hum = allies[1].Character:FindFirstChildOfClass("Humanoid")
hum.Health = hum.MaxHealth * 0.4
rt:run(0.5)
local name = text("Ally1")
assert(name, "味方の名前を表示する")
local bar = name.Parent:FindFirstChildOfClass("Frame"):FindFirstChildOfClass("Frame")
assert(math.abs(bar.Size.X.Scale - 0.4) < 0.001, "味方の実際のHP割合を表示する")
hum.Health = 0
rt:run(0.5)
assert(bar.Size.X.Scale == 0, "戦闘不能時にHPを残さない")
assert(text("💀 倒れた"), "味方の戦闘不能を知らせる")
allies[1]:SetAttribute("GuildId", "enemy")
rt:run(0.5)
assert(not text("Ally1") and text("Ally6"), "所属が変わった味方を除き、次の味方を表示する")
for _, capture in
	{
		{ id = "ally", color = roblox.Color3.fromRGB(80, 170, 255) },
		{ id = "enemy", color = roblox.Color3.fromRGB(255, 155, 65) },
	}
do
	net.event("Feed"):FireClient(me, { t = "capture", guildId = capture.id, guild = "占領団", by = "Actor", color = roblox.Color3.fromRGB(255, 0, 0) })
	rt:run(0.1)
	assert(ctx.playerGui:FindFirstChild("Banner", true).TextColor3 == capture.color, "占領告知もギルド固有色ではなく味方青/敵橙")
end
me:SetAttribute("GuildId", "")
rt:run(0.5)
assert(not frame.Visible, "自分の所属がなくなれば古い味方一覧を隠す")
rt:run(11)
assert(pin.Parent == nil, "寿命が切れたピンの画面端案内を片付ける")
mine.Health = 0
rt:run(0.1)
assert(not selfBar.Enabled, "自分が倒れたら古いHP表示を隠す")
net.event("BattleState"):FireClient(me, {
	phase = "waiting",
	endsAt = rt.workspace:GetServerTimeNow() - 3,
	symbolHp = 200,
	symbolMax = 200,
	guilds = {},
})
rt:run(0.3)
assert(timer.Text == "0:00", "期限を過ぎても残り時間を負にしない")
assert(contains(ctx.playerGui.Hud, "この試合 +0"), "次の待機状態で前試合の収入をリセットする")
assert(not worldBar.Enabled, "待機状態では象徴のHP表示を隠す")
assert(not contains(scores, "EnemyCastle"), "前試合のギルド戦功を残さない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(`PASS 味方HUD：{if touch then "スマホ" else "PC"}・HP・所属更新・距離統一・画面外案内・ピン寿命`)
