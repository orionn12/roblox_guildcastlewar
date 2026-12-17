--!strict
-- ロビープレイスのクライアント起動。
-- 上部のバー（お金・ポイント・ギルド・参加中のフラッグ）と施設のボタン、施設の ProximityPrompt、
-- 最初の職業選び、初回の案内、前回の大戦の結果、かかしの練習場での技ボタン。文字はすべて Locale を通す。

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Config = require(Shared.Config)
local ClientCommon = game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon")
local Ui = require(ClientCommon.Ui)
local WorldLocalizer = require(ClientCommon.WorldLocalizer)
local Controls = require(ClientCommon.Controls)
local Fx = require(ClientCommon.Fx)
local ClientSettings = require(ClientCommon.ClientSettings)
local GiftCelebration = require(script.GiftCelebration)
local CameraController = require(game:GetService("ReplicatedStorage"):WaitForChild("BattleClientModules").CameraController)

local State = require(script.State)
local Sortie = require(script.Sortie)
local LoadoutPanel = require(script.LoadoutPanel)
local GachaPanel = require(script.GachaPanel)
local ExchangePanel = require(script.ExchangePanel)
local GuildPanel = require(script.GuildPanel)
local ProfilePanel = require(script.ProfilePanel)
local RoomPanel = require(script.RoomPanel)
local Illustration = require(ClientCommon.Illustration)
local JournalPanel = require(script.JournalPanel)
local SettingsPanel = require(ClientCommon.SettingsPanel)

-- 保存した言語が届くまで最大6秒待ってから画面を作る（11/19 ユーザー実機）。
Ui.setupLanguage(6)
require(ClientCommon.TravelScreen).start()
Ui.setupScreen()
require(ClientCommon.FriendInviteClient).start()
require(ClientCommon.SeatControls).start()
WorldLocalizer.start()
CameraController.start()
require(ClientCommon.WorldEffects).start()
require(ClientCommon.WaterMotion).start()
require(ClientCommon.CrossChat).start()
require(ClientCommon.ChatChannels).start()
require(ClientCommon.VoiceClient).start(true) -- 大広間の声の聞こえる距離（11/6）
require(ClientCommon.GuildInviteClient).start()
require(ClientCommon.Music).start("lobby")
require(script.PrivateDebug).start()
require(script.AdminRoomClient).start()
require(ClientCommon.StealthView).start()

local T = Ui.Theme
local L = Locale.t
local screen = Ui.screen("LobbyUi", 5)
local player = Players.LocalPlayer

local OPENERS: { [string]: (ScreenGui) -> () } = {
	feedback = require(ClientCommon.OperationsPanel).feedback,
	board = Sortie.start,
	loadout = LoadoutPanel.open,
	gacha = GachaPanel.open,
	exchange = ExchangePanel.open,
	guild = GuildPanel.open,
	profile = ProfilePanel.open,
	rooms = RoomPanel.open,
	ranking = function(gui)
		JournalPanel.open(gui, "ranking")
	end,
	quests = function(gui)
		JournalPanel.open(gui, "quests")
	end,
	settings = SettingsPanel.open,
}

require(Shared.Net).event("PaidGachaResult").OnClientEvent:Connect(function(results)
	require(script.GachaReveal).show(screen, results)
	State.refresh()
end)

local starterOpen = false

local function open(name: string)
	local fn = OPENERS[name]
	if not fn or starterOpen then
		return
	end
	if name == "guild" then
		State.markNoticeRead()
	end
	-- 開いている窓は閉じる（窓ごとの後片付けも走らせる）
	Ui.closePanels(screen)
	fn(screen)
end

-- 上部のバー：画面の一番上の帯（Roblox のメニューボタンの横）に、お金・ギルドと「出撃」・設定を並べる
-- （2026-10-08 ユーザー指示：画面の中ほどに見えていたので上部へ）
local topScreen = Ui.topbarScreen("LobbyTopUi", 5)
local top = Ui.frame(topScreen, {
	Name = "StatusBar",
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 6, 0.5, 0),
	Size = UDim2.new(1, -168, 0, 36),
	BackgroundColor3 = T.bg,
	BackgroundTransparency = 0.25,
})
Ui.corner(top, 8)
local statusLabel = Ui.text(top, L("common.loadingShort"), {
	Position = UDim2.new(0, 10, 0, 0),
	Size = UDim2.new(1, -56, 1, 0),
	TextSize = 14,
	TextScaled = true,
	TextWrapped = false,
	Font = T.bold,
	TextTruncate = Enum.TextTruncate.AtEnd,
})
local statusTextLimit = Instance.new("UITextSizeConstraint")
statusTextLimit.MinTextSize = 10
statusTextLimit.MaxTextSize = 14
statusTextLimit.Parent = statusLabel
local limit = Instance.new("UISizeConstraint")
limit.MaxSize = Vector2.new(620, 36)
limit.Parent = top
-- 設定（⚙）は上部のバーの右端
SettingsPanel.button(screen, top, {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -4, 0.5, 0),
	Size = UDim2.fromOffset(40, 28),
	TextSize = 18,
})

local plus = Ui.button(screen, "", function()
	Ui.closePanels(screen)
	JournalPanel.open(screen, "quests", true)
end, { Name = "LobbyRobloxPlus", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 4), Size = UDim2.fromOffset(132, 30), TextSize = 14 })
local plusLabel = Ui.text(plus, L("board.plusJoinShort"), {
	Name = "PlusJoinLabel",
	Position = UDim2.fromOffset(3, 1),
	Size = UDim2.new(1, -6, 0, 16),
	TextScaled = true,
	TextWrapped = false,
	TextXAlignment = Enum.TextXAlignment.Center,
})
-- 設定で言語を変えたら付け直す（11/19 ユーザー実機）。
ClientSettings.Changed:Connect(function()
	plusLabel.Text = L("board.plusJoinShort")
end)
Ui.text(plus, "💰×1.2", {
	Name = "PlusGoldMultiplier",
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -2, 1, 0),
	Size = UDim2.fromOffset(58, 12),
	TextSize = 11,
	TextScaled = true,
	TextXAlignment = Enum.TextXAlignment.Right,
})
local function fitPlus()
	local ok, console = pcall(function()
		return game:GetService("GuiService"):IsTenFootInterface()
	end)
	plus.Visible = ok and not console and not game:GetService("UserInputService").VREnabled and not (State.profile and State.profile.hasRobloxPlus)
end
fitPlus()
game:GetService("UserInputService").LastInputTypeChanged:Connect(fitPlus)

-- 施設のボタン（スマホで施設まで歩かなくても開けるように）
local bar = Ui.frame(screen, {
	Name = "LobbyBar",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -10),
	Size = UDim2.new(1, -20, 0, 48),
	BackgroundTransparency = 1,
})
local barLayout = Instance.new("UIGridLayout")
barLayout.CellPadding = UDim2.fromOffset(6, 6)
barLayout.SortOrder = Enum.SortOrder.LayoutOrder
barLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
barLayout.Parent = bar
local function fitBar()
	local viewport = Ui.viewportSize(workspace.CurrentCamera)
	local tuning = Config.Presentation.LobbyMenu
	local maxSide = if Ui.layoutTouch() then tuning.TouchMaxSide elseif Ui.isGamepad() then 92 else 76
	local minSide = if Ui.layoutTouch() then 44 else 40
	-- 11/18ユーザー指示：招待を上のバーの横へ上げ、Plusの下から右下までを2列で埋める。
	-- 高さが足りず押せる大きさを保てない画面だけ3列・4列へ戻す。
	local top = 4 + (if plus.Visible then plus.Size.Y.Offset + 6 else 0)
	local height = viewport.Y - 58 - top - 12
	local columns, rows, side = 2, 5, 0
	for _, count in { 2, 3, 4 } do
		columns, rows = count, math.ceil(10 / count)
		side = math.floor(math.min(maxSide, (height + 6) / rows - 6, (viewport.X * 0.38 - 12) / columns))
		if side >= minSide then
			break
		end
	end
	bar.AnchorPoint = Vector2.new(1, 1)
	bar.Position = UDim2.new(1, -12, 1, -12)
	bar.Size = UDim2.fromOffset(columns * (side + 6) - 6, rows * (side + 6) - 6)
	barLayout.CellSize = UDim2.fromOffset(side, side)
end
fitBar()
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitBar)
game:GetService("UserInputService").LastInputTypeChanged:Connect(fitBar)
local barButtons: { [string]: TextButton } = {}
for i, key in { "board", "loadout", "gacha", "exchange", "guild", "rooms", "ranking", "quests", "profile", "feedback" } do
	local btn = Ui.button(bar, "", function()
		open(key)
	end, {
		Name = "Bar_" .. key,
		TextSize = 16,
		LayoutOrder = i,
		BackgroundColor3 = if key == "board" then T.accent2 else T.panel,
	})
	require(ClientCommon.MenuTile).decorate(btn, key == "board")
	local art = Illustration.add(btn, key)
	art.Position = UDim2.fromScale(0.05, 0.01)
	art.Size = UDim2.fromScale(0.9, 0.78)
	Ui.text(btn, L("bar." .. key), {
		Name = "MenuCaption",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -2),
		Size = UDim2.new(1, -4, 0.3, 0),
		BackgroundColor3 = T.bg,
		BackgroundTransparency = 0.18,
		TextColor3 = T.text,
		TextStrokeTransparency = 0.5,
		ZIndex = art.ZIndex + 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 16,
		TextScaled = true,
	})
	if key == "guild" then
		local dot = Ui.frame(btn, {
			Name = "UnreadBadge",
			ZIndex = art.ZIndex + 2,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -8, 0, 8),
			Size = UDim2.fromOffset(12, 12),
			BackgroundColor3 = T.accent,
			Visible = false,
		})
		Ui.corner(dot, 6)
	end
	btn:SetAttribute("Opens", key)
	barButtons[key] = btn
end

-- The former yellow mission strip now belongs to the common message log.
-- 11/18ユーザー指示：上のバーのギルドの印は、戦場の頭上と同じ「角の丸い色の四角＋金の縁＋図柄」にする
-- （以前の立体の旗の絵はバーの外へはみ出していた）。
local flag = Ui.frame(top, {
	Name = "GuildFlag",
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 8, 0.5, 0),
	Size = UDim2.fromOffset(26, 26),
	BackgroundColor3 = T.accent,
	ClipsDescendants = true,
})
local flagCorner = Instance.new("UICorner")
flagCorner.CornerRadius = UDim.new(0.25, 0)
flagCorner.Parent = flag
local flagEdge = Instance.new("UIStroke")
flagEdge.Color = Color3.fromRGB(201, 158, 72)
flagEdge.Thickness = 1.5
flagEdge.Parent = flag
local crest = Ui.text(flag, "", {
	Name = "Crest",
	Size = UDim2.fromScale(1, 1),
	TextScaled = true,
	TextSize = 14,
	TextXAlignment = Enum.TextXAlignment.Center,
	BackgroundTransparency = 1,
})
local function refreshFlag(guild: any)
	flag.Visible = guild ~= nil
	local progression = require(Shared.Progression)
	local mark = guild and guild.mark
	local colors = progression.FlagColors[if mark and mark.color then mark.color else (guild and guild.colorIndex) or 1] or progression.FlagColors[1]
	flag.BackgroundColor3 = Ui.rgb(colors.rgb)
	local symbol = progression.MarkSymbols[if mark then mark.symbol else 1] or progression.MarkSymbols[1]
	crest.Text = if symbol then symbol.icon else ""
	require(Shared.GuildMarkVisual).apply(crest, if mark then mark.symbol else 1)
end
local function fitHeader()
	local phone = Ui.layoutTouch()
	-- 右横に招待ボタン（コントローラーでは幅168）を置く余白を残す。
	top.Size = UDim2.new(1, if Ui.isGamepad() then -204 else -168, 0, if phone then 36 else 44)
	limit.MaxSize = Vector2.new(if phone then 620 else 980, if phone then 36 else 44)
	statusLabel.TextSize = if phone then 14 else 24
	statusLabel.TextScaled = phone
	statusLabel.TextWrapped = false
	statusLabel.Position = UDim2.new(0, 42, 0, 0)
	statusLabel.Size = UDim2.new(1, -90, 1, 0)
end
fitHeader()
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fitHeader)
game:GetService("UserInputService").LastInputTypeChanged:Connect(fitHeader)
ClientSettings.Changed:Connect(fitHeader)
game.ReplicatedStorage:GetAttributeChangedSignal("OperationsNoticeJa"):Connect(fitHeader)
game.ReplicatedStorage:GetAttributeChangedSignal("OperationsNoticeEn"):Connect(fitHeader)
local route: Folder? = nil
local function refreshRoute(_profile: any)
	if route then
		route:Destroy()
		route = nil
	end
end

local function refreshStatus()
	fitHeader()
	fitPlus()
	fitBar()
	local p = State.profile
	if not p then
		return
	end
	refreshRoute(p)
	refreshFlag(p.guild)
	for key, btn in barButtons do
		local caption = btn:FindFirstChild("MenuCaption") :: TextLabel?
		if caption then
			caption.Text = L("bar." .. key)
		end
		if key == "guild" then
			btn:SetAttribute("Unread", State.hasUnreadNotice())
			local dot = btn:FindFirstChild("UnreadBadge") :: Frame?
			if dot then
				dot.Visible = State.hasUnreadNotice()
			end
		end
	end
	local g = p.gold or { free = 0, paid = 0 }
	require(ClientCommon.ChatOverlay).setMoney(L("status.gold", { n = g.free + g.paid }))
	local parts = {
		if p.guild then p.guild.name else L("status.noGuild"),
		L("status.gold", { n = g.free + g.paid }),
		L("status.points", { n = p.points }),
	}
	statusLabel.Text = table.concat(parts, "   ")
end

local showTutorial: () -> ()
local giftOpen = false

-- 最初の職業選び（設計書 4.10：5 職から選び、その初期装備一式を受け取る）
local function showStarter()
	if starterOpen then
		return
	end
	starterOpen = true
	Ui.closePanels(screen)
	local _, body, close = Ui.panel(screen, L("starter.title"), function()
		starterOpen = false
	end, false)
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	Ui.text(list, L("starter.intro"), { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 15 })
	for i, jobId in State.getProfile().starterChoices or {} do
		local row = Ui.button(list, "", function()
			local r = State.request("chooseStarter", jobId)
			if r.ok then
				close()
				-- 選んだ直後の更新は職業選びの窓が開いている間に届くので、ここで案内を出す
				local p = State.getProfile()
				if not p.tutorialDone then
					showTutorial()
				end
			end
		end, { Name = "Starter_" .. jobId, Size = UDim2.new(1, -8, 0, 64), LayoutOrder = i + 1, BackgroundColor3 = T.panel2 })
		Ui.text(row, `{Locale.jobName(jobId)}  <{Locale.jobRole(jobId)}>`, {
			Position = UDim2.new(0, 12, 0, 6),
			Size = UDim2.new(1, -24, 0, 22),
			Font = T.bold,
			TextSize = 17,
		})
		Ui.text(row, Locale.jobDesc(jobId), { Position = UDim2.new(0, 12, 0, 32), Size = UDim2.new(1, -24, 0, 24), TextSize = 13, TextColor3 = T.subtext })
	end
	Ui.text(
		list,
		L("starter.note"),
		{ Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 13, TextColor3 = T.subtext, LayoutOrder = 100 }
	)
end

-- 初回の案内（設計書 4.10：参加の仕方だけを伝える）
local tutorialShown = false
function showTutorial()
	if tutorialShown or starterOpen or giftOpen then
		return
	end
	local profile = State.getProfile()
	if not profile.starterGiftSeen then
		giftOpen = true
		GiftCelebration.open(screen, {
			title = function()
				return L("gift.starterTitle")
			end,
			message = function()
				return L("gift.starterMessage")
			end,
			amount = Config.Gacha.StarterGold,
			accept = function()
				local r = State.request("starterGiftSeen")
				if r.ok then
					State.getProfile().starterGiftSeen = true
				end
				return r.ok == true
			end,
			closed = function(accepted)
				giftOpen = false
				if accepted then
					showTutorial()
				end
			end,
		})
		return
	end
	tutorialShown = true
	local _, body, close = Ui.panel(screen, L("tutorial.title"))
	local list = Ui.scroll(body)
	Ui.list(list, 10)
	Ui.text(list, L("tutorial.lead"), { Font = T.bold, TextSize = 18, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	Ui.text(list, L("tutorial.steps", { flags = Config.Match.MinFlags, players = Config.Match.MinTotalPlayers }), {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 15,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	Ui.text(list, L("tutorial.gift", { pulls = math.floor(Config.Gacha.StarterGold / Config.Gacha.PullCost) }), {
		TextColor3 = T.accent,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	Ui.button(list, L("tutorial.start"), function()
		local result = State.request("tutorialDone")
		if result.ok then
			close()
			open("board")
		end
	end, { Name = "TutorialDeploy", BackgroundColor3 = T.accent, TextColor3 = Color3.new(0, 0, 0) })
end

-- 終了した大戦の結果だけ。途中退出の記録は精算用なので、入り直しても敗北画面を出さない。
local resultShown = false
local resultOpen = false
local function showLastResult()
	local p = State.profile
	if resultShown or not p or not p.lastResult then
		return
	end
	local r = p.lastResult
	if r.reason == "leftEarly" or r.seen or State.serverNow() - (r.at or 0) > 600 then
		return
	end
	resultShown = true
	r.seen = true
	if type(r.matchId) == "string" then
		task.spawn(State.request, "lastResultSeen", r.matchId)
	end
	require(ClientCommon.TravelScreen).clear()
	resultOpen = true
	require(ClientCommon.MatchResultPanel).open(screen, r, function()
		resultOpen = false
		task.defer(State.refresh)
	end)
	local popup = Ui.frame(screen, {
		Name = "LobbyRewardPopup",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 42),
		Size = UDim2.fromOffset(320, 105),
		BackgroundColor3 = T.panel,
	})
	Ui.corner(popup, 8)
	Ui.text(
		popup,
		L("result.money", { amount = r.money or 0 }),
		{ Size = UDim2.fromScale(1, 0.5), TextSize = 24, TextColor3 = T.good, TextXAlignment = Enum.TextXAlignment.Center }
	)
	Ui.button(popup, L("result.reopen"), function()
		require(ClientCommon.MatchResultPanel).open(screen, r)
	end, { Name = "LobbyResultDetails", Position = UDim2.fromScale(0.05, 0.52), Size = UDim2.fromScale(0.9, 0.43) })
	task.delay(12, function()
		if popup.Parent then
			popup:Destroy()
		end
	end)
end

local function showQuestGift(): boolean
	local p = State.profile
	if giftOpen or not p or not p.tutorialDone or player:GetAttribute("StudioBattle") then
		return false
	end
	local gift = p.questGift
	if not gift or not gift.id or gift.amount <= 0 then
		return false
	end
	giftOpen = true
	GiftCelebration.open(screen, {
		title = function()
			return L("gift.questTitle")
		end,
		message = function()
			return L("gift.questMessage")
		end,
		amount = gift.amount,
		detail = function()
			return L("gift.questDetail", { daily = gift.daily, weekly = gift.weekly })
		end,
		accept = function()
			local r = State.request("questGiftSeen", gift.id)
			if r.ok then
				State.getProfile().questGift = nil
			end
			return r.ok == true
		end,
		closed = function(accepted)
			giftOpen = false
			if accepted then
				showLastResult()
			end
		end,
	})
	return true
end

-- ギルドのお知らせが新しくなったら 1 回だけ知らせる（設計書 11.5 D-5）
local noticeSeen = 0
require(Shared.Net).event("TestAccountReset").OnClientEvent:Connect(function(action)
	for _, gui in player.PlayerGui:GetChildren() do
		if gui:IsA("ScreenGui") then
			Ui.closePanels(gui)
		end
	end
	if action == "reset" then
		starterOpen, tutorialShown, resultShown = false, false, false
		giftOpen = false
		noticeSeen = 0
	end
	State.refresh()
end)
State.Changed:Connect(function(what)
	refreshStatus()
	local p = State.profile
	local g = p and p.guild
	if what == "profile" and g and g.notice and (g.noticeAt or 0) > noticeSeen then
		noticeSeen = g.noticeAt
		Ui.toast({ key = "guild.noticeNew", args = { text = g.notice } }, "info")
	end
	if what == "profile" and p then
		if not p.starterChosen then
			showStarter()
		elseif not p.tutorialDone then
			showTutorial()
		else
			if not giftOpen then
				showLastResult()
				if not resultOpen then
					showQuestGift()
				end
			end
		end
	end
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	local rankName = prompt:GetAttribute("RankingGuildName")
	if typeof(rankName) == "string" then
		local _, body = Ui.panel(screen, rankName)
		Ui.text(
			body,
			L("rank.detail", {
				name = rankName,
				period = L(if prompt:GetAttribute("RankingWeekly") then "rank.weekly" else "rank.total", { rank = prompt:GetAttribute("RankingPosition") }),
				points = prompt:GetAttribute("RankingPoints"),
			}),
			{ Size = UDim2.fromScale(1, 1), TextSize = 24, TextYAlignment = Enum.TextYAlignment.Top }
		)
		return
	end
	-- 出撃門（設計書 4.11）：選択中のギルドの戦場へ出撃。無所属なら掲示板を開いて、部屋と参加先を選んでもらう
	local entrance = prompt:GetAttribute("Entrance")
	if typeof(entrance) == "number" then
		open("board")
	else
		local opens = prompt:GetAttribute("Opens")
		if typeof(opens) == "string" then
			open(opens)
		end
	end
end)

-- かかしの練習場：中にいる間だけ技ボタンを出す
Fx.start()
Controls.start()
Controls.setEnabled(false)
player:GetAttributeChangedSignal("InPractice"):Connect(function()
	if player:GetAttribute("StudioBattle") then
		return
	end
	local inside = player:GetAttribute("InPractice") == true
	Controls.setEnabled(inside)
	bar.Visible = not inside
	if inside then
		Ui.toast("practice.enter", "info")
	end
end)

-- カウントダウンなどの表示を 1 秒ごとに更新
local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc >= 1 then
		acc = 0
		refreshStatus()
	end
end)

ClientSettings.Changed:Connect(function()
	refreshStatus()
end)

State.start()

local battleScreens =
	{ Hud = true, HudTop = true, Result = true, Minimap = true, StudioDebugUi = true, BattleSettings = true, BattleSettingsPanel = true, SymbolPointer = true }
local function enterStudioBattle()
	if not player:GetAttribute("StudioBattle") then
		screen.Enabled = true
		topScreen.Enabled = true
		for _, gui in player.PlayerGui:GetChildren() do
			if gui:IsA("ScreenGui") and battleScreens[gui.Name] then
				Ui.closePanels(gui)
				gui.Enabled = false
			end
		end
		Controls.setEnabled(false)
		require(ClientCommon.Music).start("lobby")
		showQuestGift()
		return
	end
	Ui.closePanels(screen)
	screen.Enabled = false
	topScreen.Enabled = false
	Controls.setEnabled(true)
	for _, gui in player.PlayerGui:GetChildren() do
		if gui:IsA("ScreenGui") and battleScreens[gui.Name] then
			gui.Enabled = true
		end
	end
	require(game:GetService("ReplicatedStorage"):WaitForChild("BattleClientModules"):WaitForChild("Bootstrap")).start()
end
player:GetAttributeChangedSignal("StudioBattle"):Connect(enterStudioBattle)
enterStudioBattle()
