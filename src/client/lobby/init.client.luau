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

Ui.setupLanguage()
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
	Font = T.bold,
	TextTruncate = Enum.TextTruncate.AtEnd,
})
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
	local width = Ui.viewportSize(workspace.CurrentCamera :: Camera).X
	local touch = Ui.isTouch()
	local columns = if touch then (if width < 600 then 4 else 5) else (if width < 600 then 5 else 10)
	-- 左右の移動スティック/ジャンプの領域を空け、中央に小さい施設アイコンを並べる。
	local tuning = Config.Presentation.LobbyMenu
	local reserve = if touch then math.min(tuning.TouchControlReserve, width * 0.28) else 10
	local available = width - reserve * 2
	local maxSide = if touch then tuning.TouchMaxSide elseif Ui.isGamepad() then 112 else 88
	local side = math.floor(math.min(maxSide, (available - (columns - 1) * 6) / columns))
	bar.Size = UDim2.fromOffset(columns * (side + 6) - 6, math.ceil(10 / columns) * (side + 6) - 6)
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

-- 初めての人への目的の案内は、上部の帯のすぐ下の左に細く出す（画面の真ん中をふさがない）
local mission = Ui.text(screen, L("lobby.mission"), {
	Name = "MissionGuide",
	AnchorPoint = Vector2.new(0, 0),
	Position = UDim2.new(0, 12, 0, 4),
	Size = UDim2.new(0.6, 0, 0, 30),
	TextWrapped = true,
	TextScaled = true,
	TextSize = 15,
	TextColor3 = T.accent,
	BackgroundColor3 = T.bg,
	BackgroundTransparency = 0.15,
})
Ui.corner(mission, 8)
Ui.padding(mission, 4)
local missionLimit = Instance.new("UITextSizeConstraint")
missionLimit.MaxTextSize = 15
missionLimit.Parent = mission
local operatorNotice = Ui.text(screen, "", {
	Name = "OperationsNotice",
	Position = UDim2.fromOffset(12, 68),
	Size = UDim2.new(0.8, 0, 0, 100),
	TextWrapped = true,
	TextSize = 22,
	Font = T.bold,
	TextColor3 = T.text,
	BackgroundColor3 = T.bg,
	BackgroundTransparency = 0.12,
	Visible = false,
})
Ui.corner(operatorNotice, 8)
Ui.padding(operatorNotice, 8)
local function fitHeader()
	local input = game:GetService("UserInputService")
	local phone = input.TouchEnabled and not input.KeyboardEnabled and not input.GamepadEnabled
	top.Size = UDim2.new(1, -168, 0, if phone then 36 else 44)
	limit.MaxSize = Vector2.new(if phone then 620 else 980, if phone then 36 else 44)
	statusLabel.TextSize = if phone then 14 else 24
	local viewport = Ui.viewportSize(workspace.CurrentCamera)
	local fontSize = if phone then 15 else 25
	local available = math.max(150, viewport.X - (if phone then 205 else 290))
	local measured = Vector2.new(available - 20, if phone then 34 else 60)
	pcall(function()
		measured = game:GetService("TextService"):GetTextSize(mission.Text, fontSize, T.bold, Vector2.new(available - 20, 1000))
	end)
	mission.Size = UDim2.fromOffset(math.min(available, measured.X + 20), measured.Y + 12)
	mission.TextScaled = false
	missionLimit.MaxTextSize = if phone then 15 else 25
	mission.TextSize = if phone then 15 else 25
	mission.Font = T.bold
	operatorNotice.Position = UDim2.fromOffset(12, mission.Size.Y.Offset + 14)
	operatorNotice.Size = UDim2.new(0, available, 0, if phone then 76 else 112)
	operatorNotice.TextSize = if phone then 16 else 24
	local language = Locale.language()
	local custom = game.ReplicatedStorage:GetAttribute(if language == "ja" then "OperationsNoticeJa" else "OperationsNoticeEn")
	local message = if typeof(custom) == "string" then custom else Config.OperationsNotice[language]
	operatorNotice.Text = L("lobby.operationsNotice", { message = message })
	operatorNotice.Visible = message:match("%S") ~= nil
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
	local p = State.profile
	if not p then
		return
	end
	refreshRoute(p)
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
	local parts = {
		L("status.gold", { n = g.free + g.paid }),
		L("status.points", { n = p.points }),
		if p.guild then L("status.guild", { name = p.guild.name }) else L("status.noGuild"),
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
			title = L("gift.starterTitle"),
			message = L("gift.starterMessage"),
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
		title = L("gift.questTitle"),
		message = L("gift.questMessage"),
		amount = gift.amount,
		detail = L("gift.questDetail", { daily = gift.daily, weekly = gift.weekly }),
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

local battleScreens = { Hud = true, HudTop = true, Result = true, Minimap = true, StudioDebugUi = true, QuickChat = true, SymbolPointer = true }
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
