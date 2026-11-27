--!strict
-- 戦闘画面の表示（設計書 5）：残り時間、城主、
-- この試合で入ったお金、撃破・アシスト・占領の告知、復活までの時間、自分の HP、結果画面、雑談ルーム。
-- 文字はすべて Locale（翻訳表）を通す。

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Jobs = require(Shared.Data.Jobs)
local ScreenMath = require(Shared.ScreenMath)
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))
local ChatChannels = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("ChatChannels"))

local Fx = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Fx"))
local Minimap = require(script.Parent.Minimap)
local CameraController = require(script.Parent.CameraController)

local Hud = {}

local L = Locale.t
local player = Players.LocalPlayer
local T = Ui.Theme
local ALLY_COLOR = Color3.fromRGB(80, 170, 255)
local ENEMY_COLOR = Color3.fromRGB(255, 155, 65)
local function relationColor(guildId: any): Color3
	local mine = player:GetAttribute("GuildId")
	return if mine == nil or guildId == nil then T.text elseif guildId == mine then ALLY_COLOR else ENEMY_COLOR
end
local gui: ScreenGui
local resultGui: ScreenGui
local lastPersonalResult: { [string]: any }? = nil
local state: { [string]: any } = {}
local timerLabel: TextLabel
local phaseLabel: TextLabel
local ownerLabel: TextLabel
local topGui: ScreenGui
local feedList: Frame
local banner: TextLabel
local battleStartMark: TextLabel?
local respawnLabel: TextLabel
local hintLabel: TextLabel
local respawnAt = 0
local deathCause = "" -- 倒されたときの一言（誰に倒されたか）。復活までの秒数と一緒に出す
local deathCauseAt = 0
local jobChooser: Frame
local chooserButtons: { [any]: TextButton } = {}
local allyFrame: Frame
local allyRows: Frame
local allyCards: { [number]: { root: Frame, icon: TextLabel, name: TextLabel, dist: TextLabel, barFill: Frame } } = {}
local allyTargets: { [number]: Player? } = {} -- 枠ごとにいま出している味方（押したときにこの味方を見る）
local captureFlashFrame: Frame? = nil
local captureSplash: Frame? = nil
local captureSplashSerial = 0
local spectateBar: Frame
local spectateText: TextLabel

local JOB_ICONS = Jobs.icons

local function updateAllies()
	if not allyFrame or not allyRows then
		return
	end
	-- Core chat occupies the same left-hand area on desktop/console.
	-- Give input priority while typing; restore the list shortly after the input closes.
	if not Ui.isTouch() and ChatChannels.composing() then
		allyFrame.Visible = false
		return
	end
	local myGuild = player:GetAttribute("GuildId")
	if not myGuild or myGuild == "" then
		allyFrame.Visible = false
		return
	end
	if Ui.isTouch() and respawnAt > workspace:GetServerTimeNow() then
		local c = player.Character
		local h = c and c:FindFirstChildOfClass("Humanoid")
		if not h or h.Health <= 0 then
			allyFrame.Visible = false
			return
		end
	end

	local allies = {}
	for _, p in Players:GetPlayers() do
		if p ~= player and p:GetAttribute("GuildId") == myGuild then
			table.insert(allies, p)
			if #allies >= 5 then
				break
			end
		end
	end

	if #allies == 0 then
		allyFrame.Visible = false
		return
	end

	allyFrame.Visible = true
	local myChar = player.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart") :: BasePart?

	for i = 1, 5 do
		local p = allies[i]
		local card = allyCards[i]
		if not card then
			local root = Ui.frame(allyRows, {
				Size = UDim2.new(1, 0, 0, 24),
				BackgroundColor3 = Color3.fromRGB(18, 18, 26),
				BackgroundTransparency = 0.35,
			})
			Ui.corner(root, 4)
			Ui.button(root, "", function()
				-- 押した時点でこの枠に出している味方（作った時点の並びではない）
				local target = allyTargets[i]
				local tc = target and target.Character
				local tr = tc and tc:FindFirstChild("HumanoidRootPart") :: BasePart?
				if target and tr then
					CameraController.panToward(tr.Position, 1.2)
					local myC = player.Character
					local myR = myC and myC:FindFirstChild("HumanoidRootPart") :: BasePart?
					local distStr = if myR then `{ScreenMath.meters((tr.Position - myR.Position).Magnitude)}m` else ""
					Ui.toast({ key = "hud.allyFocused", args = { name = target.DisplayName, dist = distStr } }, "info")
				end
			end, {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
				ZIndex = 5,
			})
			local icon = Ui.text(root, "", {
				Position = UDim2.new(0, 3, 0, 0),
				Size = UDim2.new(0, 18, 0, 16),
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			local name = Ui.text(root, "", {
				Position = UDim2.new(0, 22, 0, 1),
				Size = UDim2.new(1, -66, 0, 14),
				TextSize = 11,
				Font = T.bold,
				TextTruncate = Enum.TextTruncate.AtEnd,
			})
			local dist = Ui.text(root, "", {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -4, 0, 1),
				Size = UDim2.new(0, 42, 0, 14),
				TextSize = 10,
				TextColor3 = T.subtext,
				TextXAlignment = Enum.TextXAlignment.Right,
			})
			local bar = Ui.frame(root, {
				Position = UDim2.new(0, 4, 0, 16),
				Size = UDim2.new(1, -8, 0, 4),
				BackgroundColor3 = Color3.fromRGB(30, 30, 42),
			})
			Ui.corner(bar, 2)
			local barFill = Ui.frame(bar, {
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = T.good,
			})
			Ui.corner(barFill, 2)
			card = { root = root, icon = icon, name = name, dist = dist, barFill = barFill }
			allyCards[i] = card
		end

		allyTargets[i] = p
		if p then
			card.root.Visible = true
			local job = (p:GetAttribute("Job") :: string?) or "warrior"
			card.icon.Text = JOB_ICONS[job] or "⚔️"
			card.name.Text = p.DisplayName
			local c = p.Character
			local h = c and c:FindFirstChildOfClass("Humanoid") :: Humanoid?
			local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			local alive = h ~= nil and h.Health > 0
			if alive and h then
				local ratio = math.clamp(h.Health / math.max(1, h.MaxHealth), 0, 1)
				card.barFill.Size = UDim2.fromScale(ratio, 1)
				card.barFill.BackgroundColor3 = if ratio > 0.5 then T.good elseif ratio > 0.2 then Color3.fromRGB(240, 180, 40) else T.bad
				card.name.TextColor3 = T.text
				if r and myRoot then
					local m = ScreenMath.meters((r.Position - myRoot.Position).Magnitude)
					card.dist.Text = `{m}m`
					card.dist.TextColor3 = T.subtext
				else
					card.dist.Text = ""
				end
			else
				card.barFill.Size = UDim2.fromScale(0, 1)
				card.name.TextColor3 = T.subtext
				local rAt = p:GetAttribute("RespawnAt") :: number?
				local serverNow = workspace:GetServerTimeNow()
				if rAt and rAt > serverNow then
					local remain = math.max(1, math.ceil(rAt - serverNow))
					card.dist.Text = L("hud.allyRespawn", { sec = remain })
				else
					card.dist.Text = L("hud.allyDead")
				end
				card.dist.TextColor3 = T.bad
			end
		else
			card.root.Visible = false
		end
	end
end

local spectateIndex = 1
local spectateUserId: number? = nil -- 観戦中の味方（並びが変わっても同じ人を追う）

local function getLivingAllies(): { Player }
	local list: { Player } = {}
	local myGuild = player:GetAttribute("GuildId")
	if not myGuild or myGuild == "" then
		return list
	end
	for _, p in Players:GetPlayers() do
		if p ~= player then
			local g = p:GetAttribute("GuildId")
			if g and g ~= "" and g == myGuild then
				local char = p.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid") :: Humanoid?
				local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
				if hum and hum.Health > 0 and root then
					table.insert(list, p)
				end
			end
		end
	end
	return list
end

-- 復活待ちの間の装備セットのボタン（設計書 11.1b E-9：切り替えられるのは 3 つのセットだけ）
local function buildJobChooser(sets: { { index: number, job: string, label: string? } }?, activeSet: number?)
	Ui.clear(jobChooser)
	table.clear(chooserButtons)
	if sets and #sets > 0 then
		for _, s in sets do
			local isSel = s.index == activeSet
			local title = L("loadout.set", { n = s.index })
			local label = title .. "\n" .. Locale.jobName(s.job)
			chooserButtons[s.index] = Ui.button(jobChooser, label, function()
				Net.event("ChangeJob"):FireServer(s.index)
			end, {
				Name = "Set_" .. s.index,
				LayoutOrder = s.index,
				Size = UDim2.fromOffset(if Ui.layoutTouch() then 96 else 114, 40),
				TextSize = 12,
				BackgroundColor3 = if isSel then T.accent else T.panel2,
				TextColor3 = if isSel then Color3.new(0, 0, 0) else T.text,
			})
		end
		for i, s in sets do
			local button = chooserButtons[s.index]
			local previous = chooserButtons[sets[if i > 1 then i - 1 else #sets].index]
			local following = chooserButtons[sets[if i < #sets then i + 1 else 1].index]
			button.NextSelectionLeft, button.NextSelectionUp = previous, previous
			button.NextSelectionRight, button.NextSelectionDown = following, following
		end
	end
end
local hpFill: Frame
local selfHp: BillboardGui
local hpText: TextLabel
local resultPanel: Frame? = nil
local roomPanel: Frame? = nil
local matchMoney = 0

local function flagName(g: { [string]: any }): string
	return Locale.flagName(g.name, g.temporary, nil, g.id)
end

local function showBanner(text: string, color: Color3?)
	if battleStartMark then
		battleStartMark.Visible = false
	end
	banner.Text = text
	banner.TextColor3 = color or T.accent
	banner.TextTransparency = 0
	banner.TextStrokeTransparency = 0.2
	banner.Visible = true
	local tween = TweenService:Create(banner, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 2.2), {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	tween:Play()
end

local function triggerCaptureFlash(color: Color3)
	if not captureFlashFrame then
		return
	end
	captureFlashFrame.BackgroundColor3 = color
	captureFlashFrame.BackgroundTransparency = 0.35
	captureFlashFrame.Visible = true
	local tween = TweenService:Create(captureFlashFrame, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 1,
	})
	tween:Play()
	task.delay(0.85, function()
		if captureFlashFrame and captureFlashFrame.BackgroundTransparency >= 0.99 then
			captureFlashFrame.Visible = false
		end
	end)
end

-- 11/28ユーザー（#440）：城が取られたときは、画面の中央に大きくしっかり出す（約3.5秒）。
local function showCaptureSplash(title: string, sub: string, note: string?, color: Color3)
	local frame = captureSplash
	if not frame then
		return
	end
	captureSplashSerial += 1
	local serial = captureSplashSerial
	if battleStartMark then
		battleStartMark.Visible = false
	end
	banner.Visible = false
	local icon = frame:FindFirstChild("Icon") :: TextLabel
	local titleLabel = frame:FindFirstChild("Title") :: TextLabel
	local subLabel = frame:FindFirstChild("Sub") :: TextLabel
	local noteLabel = frame:FindFirstChild("Note") :: TextLabel
	local stroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	local scale = frame:FindFirstChildOfClass("UIScale") :: UIScale
	titleLabel.Text, subLabel.Text, noteLabel.Text = title, sub, note or ""
	noteLabel.Visible = note ~= nil
	subLabel.Position = UDim2.new(0.5, 0, if note then 0.58 else 0.66, 0)
	titleLabel.TextColor3, stroke.Color = color, color
	local labels = { icon, titleLabel, subLabel, noteLabel }
	frame.BackgroundTransparency = 0.18
	stroke.Transparency = 0
	for _, l in labels do
		l.TextTransparency, l.TextStrokeTransparency = 0, 0.2
	end
	scale.Scale = 1.35
	frame.Visible = true
	TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(3.2, function()
		if serial ~= captureSplashSerial then
			return
		end
		local info = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(frame, info, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(stroke, info, { Transparency = 1 }):Play()
		for _, l in labels do
			TweenService:Create(l, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
		task.delay(0.65, function()
			if serial == captureSplashSerial then
				frame.Visible = false
			end
		end)
	end)
end

local function addFeed(text: string, color: Color3?)
	local l = Ui.text(feedList, text, {
		-- コントローラー表示は文字が大きく、英語の名前（守備兵の職業など）が1行に入らないので2行まで折り返す。
		Size = UDim2.new(1, 0, 0, if Ui.isGamepad() then 56 else 20),
		TextXAlignment = if Ui.layoutTouch() then Enum.TextXAlignment.Left else Enum.TextXAlignment.Right,
		TextSize = 14,
		Font = T.bold,
		TextColor3 = color or T.text,
		TextStrokeTransparency = 0.4,
		TextTruncate = if Ui.isGamepad() then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
	})
	task.delay(7, function()
		if l.Parent then
			l:Destroy()
		end
	end)
	local children = {}
	for _, c in feedList:GetChildren() do
		if c:IsA("TextLabel") then
			table.insert(children, c)
		end
	end
	if #children > 6 then
		children[1]:Destroy()
	end
end

-- 結果画面（最前面。スマホで収まらないときはスクロール）
local function showResult(r: { [string]: any })
	if resultPanel then
		resultPanel:Destroy()
	end
	local frame = Ui.frame(resultGui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.new(0.9, 0, 0.84, 0),
		BackgroundColor3 = T.bg,
		BackgroundTransparency = 0.05,
	})
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(540, 480)
	limit.Parent = frame
	Ui.corner(frame, 12)
	Ui.stroke(frame, T.accent, 2)

	local currentTab = "summary"

	local reopenBtn = resultGui:FindFirstChild("ReopenResultBtn")
	if reopenBtn then
		reopenBtn:Destroy()
	end

	local reopen = Ui.button(resultGui, L("result.reopen"), function()
		if frame and frame.Parent then
			frame.Visible = true
		end
		local b = resultGui:FindFirstChild("ReopenResultBtn") :: TextButton?
		if b then
			b.Visible = false
		end
	end, {
		-- 上の試合の情報（高さ 6〜102）に重ならないよう、その下に出す
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 108),
		Size = UDim2.fromOffset(130, 32),
		BackgroundColor3 = T.accent,
		TextColor3 = T.bg,
		Font = T.bold,
		TextSize = 13,
		Visible = false,
	})
	reopen.Name = "ReopenResultBtn"

	local tabBar = Ui.frame(frame, {
		Position = UDim2.fromOffset(14, 10),
		Size = UDim2.new(1, -66, 0, 32),
		BackgroundTransparency = 1,
	})

	local function hideResult()
		frame.Visible = false
		local b = resultGui:FindFirstChild("ReopenResultBtn") :: TextButton?
		if b then
			b.Visible = true
		end
	end
	frame.Name = "ResultWindow"
	Ui.modal(frame, hideResult)
	local closeBtn = Ui.button(frame, "×", hideResult, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 10),
		Size = UDim2.fromOffset(30, 30),
		BackgroundColor3 = T.panel,
		TextColor3 = T.subtext,
		Font = T.bold,
		TextSize = 14,
	})
	closeBtn.Name = "CloseResultBtn"

	local panel = Ui.scroll(frame, { Position = UDim2.fromOffset(14, 46), Size = UDim2.new(1, -28, 1, -56) })
	Ui.list(panel, 6)

	local summary = state.result or {}
	local rows = summary.board or {}
	-- 同点は同じ順位（1位・2位・2位・4位）。成績表は貢献度の高い順に並んでいる（設計書 5章）
	local ranks: { number } = {}
	for i, b in rows do
		ranks[i] = if i > 1 and rows[i - 1].score == b.score then ranks[i - 1] else i
	end

	local summaryBtn: TextButton
	local detailsBtn: TextButton

	local function updateTabStyles()
		if summaryBtn then
			summaryBtn.BackgroundColor3 = if currentTab == "summary" then T.accent else T.panel
			summaryBtn.TextColor3 = if currentTab == "summary" then T.bg else T.text
			summaryBtn.Font = if currentTab == "summary" then T.bold else T.font
		end
		if detailsBtn then
			detailsBtn.BackgroundColor3 = if currentTab == "details" then T.accent else T.panel
			detailsBtn.TextColor3 = if currentTab == "details" then T.bg else T.text
			detailsBtn.Font = if currentTab == "details" then T.bold else T.font
		end
	end

	local function renderTab()
		Ui.clear(panel)
		if currentTab == "summary" then
			local title = if r.draw then L("result.draw") elseif r.won then L("result.win") else L("result.lose")
			Ui.text(panel, title, {
				TextSize = 28,
				Font = Enum.Font.GothamBlack,
				TextXAlignment = Enum.TextXAlignment.Center,
				Size = UDim2.new(1, 0, 0, if Ui.isGamepad() then 60 else 36),
				TextColor3 = if r.won then T.accent else T.text,
			})
			if summary.winnerName then
				local winnerName = summary.winnerName
				for _, guild in summary.ranking or {} do
					if guild.name == winnerName then
						winnerName = flagName(guild)
						break
					end
				end
				Ui.text(panel, L("result.owner", { name = winnerName }), { TextXAlignment = Enum.TextXAlignment.Center })
			end
			if r.reason == "hold" or r.reason == "time" or r.reason == "forfeit" or r.reason == "idle" then
				Ui.text(
					panel,
					L(
						if r.reason == "hold"
							then "result.reasonHold"
							elseif r.reason == "time" then "result.reasonTime"
							elseif r.reason == "idle" then "result.reasonIdle"
							else "result.reasonForfeit"
					),
					{
						TextXAlignment = Enum.TextXAlignment.Center,
						TextSize = 14,
						TextColor3 = T.subtext,
					}
				)
			end
			for i, g in summary.ranking or {} do
				Ui.text(
					panel,
					L("result.rank", { rank = i, name = Locale.flagName(g.name, g.temporary, nil, g.id), points = g.points }),
					{ Name = "ResultRank_" .. g.id, TextSize = 15, TextColor3 = relationColor(g.id), TextStrokeTransparency = 0.5 }
				)
			end
			Ui.text(panel, L("result.personal", { score = r.contribution, rank = r.rank, kills = r.kills, assists = r.assists or 0, damage = r.damage }), {
				TextSize = 15,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
			})
			Ui.text(panel, L("result.money", { amount = r.money or 0 }), { TextSize = 20, Font = T.bold, TextColor3 = T.good })
			for _, line in r.moneyLines or {} do
				Ui.text(panel, L("result.moneyLine", { label = L(line.key), amount = line.amount }), { TextSize = 13, TextColor3 = T.subtext })
			end
			-- 活躍した人（設計書 5章・#110）
			local anyActive = false
			for i, b in rows do
				if b.active then
					if not anyActive then
						anyActive = true
						Ui.text(panel, L("result.activeTitle"), { Font = T.bold, TextColor3 = T.accent, TextSize = 15 })
					end
					Ui.text(panel, L("result.activeRow", { rank = ranks[i], name = b.name, guild = b.guildName or "", score = b.score }), {
						Name = "ActiveRow",
						TextSize = 13,
						Font = if b.userId == player.UserId then T.bold else T.font,
						TextColor3 = b.color or T.text,
						TextTruncate = Enum.TextTruncate.AtEnd,
					})
				end
			end
			if #rows > 0 then
				Ui.text(panel, L("result.board"), { Font = T.bold, TextColor3 = T.accent, TextSize = 15 })
				local widths = { 0.44, 0.12, 0.12, 0.16, 0.16 }
				local function row(cells: { string }, color: Color3, bold: boolean, highlight: boolean)
					local f = Ui.frame(panel, {
						Size = UDim2.new(1, 0, 0, if Ui.isGamepad() then 32 else 20),
						BackgroundColor3 = T.accent,
						BackgroundTransparency = if highlight then 0.75 else 1,
					})
					local x = 0
					for i, text in cells do
						Ui.text(f, text, {
							Position = UDim2.fromScale(x, 0),
							Size = UDim2.fromScale(widths[i], 1),
							TextSize = 13,
							Font = if bold then T.bold else T.font,
							TextColor3 = if i == 1 then color else T.text,
							TextXAlignment = if i == 1 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Right,
							TextTruncate = Enum.TextTruncate.AtEnd,
						})
						x += widths[i]
					end
				end
				row(string.split(L("result.boardHead"), "|"), T.subtext, true, false)
				for i, b in rows do
					row(
						{ `{ranks[i]}. {b.name}`, tostring(b.kills), tostring(b.assists), tostring(b.damage), tostring(b.score) },
						b.color or T.text,
						false,
						b.userId == player.UserId
					)
				end
			end
		else
			-- 詳細スタッツタブ
			local myRow = nil
			for _, b in rows do
				if b.userId == player.UserId then
					myRow = b
					break
				end
			end

			local myCard = Ui.frame(panel, {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundColor3 = T.panel,
			})
			Ui.corner(myCard, 8)
			Ui.padding(myCard, 10)
			Ui.stroke(myCard, T.accent, 1)
			Ui.list(myCard, 4)

			Ui.text(myCard, L("result.myStatsTitle"), { Font = T.bold, TextColor3 = T.accent, TextSize = 15 })

			local kills = if myRow then myRow.kills else r.kills or 0
			local deaths = if myRow then myRow.deaths else r.deaths or 0
			local assists = if myRow then myRow.assists else r.assists or 0
			local dmg = if myRow then myRow.damage else r.damage or 0
			local taken = if myRow then myRow.damageTaken else r.damageTaken or 0
			local symbol = if myRow then myRow.symbolDamage else r.symbolDamage or 0
			local support = if myRow then myRow.support else r.support or 0

			Ui.text(myCard, L("result.statKDA", { kills = kills, deaths = deaths, assists = assists }), {
				Font = T.bold,
				TextSize = 14,
				TextColor3 = T.text,
			})
			Ui.text(myCard, L("result.statDamages", { damage = dmg, taken = taken, symbol = symbol }), {
				TextSize = 13,
				TextColor3 = T.subtext,
			})
			Ui.text(myCard, L("result.statSupport", { support = support }), {
				TextSize = 13,
				TextColor3 = T.good,
			})

			if #rows > 0 then
				Ui.text(panel, L("result.board"), { Font = T.bold, TextColor3 = T.accent, TextSize = 15 })
				local dWidths = { 0.30, 0.16, 0.14, 0.14, 0.12, 0.14 }
				local function dRow(cells: { string }, color: Color3, bold: boolean, highlight: boolean)
					local f = Ui.frame(panel, {
						Size = UDim2.new(1, 0, 0, if Ui.isGamepad() then 32 else 20),
						BackgroundColor3 = T.accent,
						BackgroundTransparency = if highlight then 0.75 else 1,
					})
					local x = 0
					for i, text in cells do
						Ui.text(f, text, {
							Position = UDim2.fromScale(x, 0),
							Size = UDim2.fromScale(dWidths[i], 1),
							TextSize = 12,
							Font = if bold then T.bold else T.font,
							TextColor3 = if i == 1 then color else T.text,
							TextXAlignment = if i == 1 then Enum.TextXAlignment.Left else Enum.TextXAlignment.Right,
							TextTruncate = Enum.TextTruncate.AtEnd,
						})
						x += dWidths[i]
					end
				end
				dRow(string.split(L("result.detailHead"), "|"), T.subtext, true, false)
				for i, b in rows do
					local kda = `{b.kills}/{b.deaths}/{b.assists}`
					dRow(
						{ `{ranks[i]}. {b.name}`, kda, tostring(b.damage), tostring(b.damageTaken or 0), tostring(b.symbolDamage or 0), tostring(b.score) },
						b.color or T.text,
						false,
						b.userId == player.UserId
					)
				end
			end
		end

		local leaveBtn = Ui.button(panel, L("result.leave"), function()
			Net.event("LeaveRoom"):FireServer()
		end, {
			Size = UDim2.new(1, 0, 0, 36),
			BackgroundColor3 = T.accent2,
			TextColor3 = T.text,
			Font = T.bold,
			TextSize = 14,
		})
		leaveBtn.Name = "LeaveResultBtn"
		Ui.text(panel, L("result.toRooms"), { TextSize = 12, TextColor3 = T.subtext, TextXAlignment = Enum.TextXAlignment.Center })
	end

	summaryBtn = Ui.button(tabBar, L("result.tabSummary"), function()
		currentTab = "summary"
		updateTabStyles()
		renderTab()
	end, {
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(0.5, -4, 1, 0),
		TextSize = 14,
	})
	detailsBtn = Ui.button(tabBar, L("result.tabDetails"), function()
		currentTab = "details"
		updateTabStyles()
		renderTab()
	end, {
		Position = UDim2.new(0.5, 4, 0, 0),
		Size = UDim2.new(0.5, -4, 1, 0),
		TextSize = 14,
	})

	updateTabStyles()
	renderTab()

	resultPanel = frame
end

-- 試合後のギルド雑談ルーム
local function showRoom()
	if resultPanel then
		resultPanel:Destroy()
		resultPanel = nil
	end
	local reopenBtn = resultGui:FindFirstChild("ReopenResultBtn")
	if reopenBtn then
		reopenBtn:Destroy()
	end
	if roomPanel then
		return
	end
	Ui.button(resultGui, L("facility.loadout"), function()
		local common = game:GetService("ReplicatedStorage").ClientCommon
		local equipment = require(common.EquipmentState)
		if equipment.request("getState").ok then
			require(common.LoadoutPanel).open(resultGui, equipment)
		end
	end, {
		Name = "RoomLoadoutButton",
		TextScaled = true,
		TextWrapped = false,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -24, 1, -24),
		Size = UDim2.fromOffset(180, 52),
		TextSize = 20,
	})
	if game:GetService("RunService"):IsStudio() and lastPersonalResult then
		Ui.button(resultGui, L("result.reopen"), function()
			if lastPersonalResult then
				showResult(lastPersonalResult)
			end
		end, { Name = "RoomResultButton", Position = UDim2.new(0, 24, 1, -76), Size = UDim2.fromOffset(180, 52), TextScaled = true, TextWrapped = false })
	end
	-- 2026-10-20 会社：戦場から戻る前からロビーの曲が鳴っていた。本番ではこのあとロビーへ移動するので、
	-- ロビーの曲はロビーに着いてから鳴らす（Studio では同じ場所の雑談ルームに残るので切り替える）
	if game:GetService("RunService"):IsStudio() then
		local Music = require(game:GetService("ReplicatedStorage").ClientCommon.Music)
		Music.start("rooms")
	end
	local frame = Ui.frame(resultGui, {
		Name = "MatchRewardPopup",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 85),
		Size = UDim2.fromOffset(320, 56),
		BackgroundColor3 = T.bg,
	})
	Ui.corner(frame, 10)
	Ui.text(
		frame,
		L("result.money", { amount = matchMoney }),
		{ Size = UDim2.fromScale(1, 1), TextSize = 24, TextColor3 = T.good, TextXAlignment = Enum.TextXAlignment.Center }
	)
	roomPanel = frame
	task.delay(6, function()
		-- The player can already have left the room through its entrance.
		pcall(function()
			frame.Visible = false
		end)
	end)
end

local function onState(s: { [string]: any })
	local prevOwner = state.owner
	local prevPhase = state.phase
	state = s
	if s.phase ~= "rooms" then
		require(game:GetService("ReplicatedStorage").ClientCommon.Music).start("battle")
	end
	local colors: { [string]: Color3 } = {}
	for _, g in s.guilds or {} do
		colors[g.id] = relationColor(g.id)
	end
	Fx.setGuildColors(colors)
	phaseLabel.Text = L("phase." .. tostring(s.phase))
	hintLabel.Visible = s.phase == "waiting" or s.phase == "countdown"
	if s.ownerName then
		local ownerFlag: { [string]: any } = { name = s.ownerName, temporary = false }
		for _, g in s.guilds or {} do
			if g.id == s.owner then
				ownerFlag = g
			end
		end
		ownerLabel.Text = L("hud.owner", { name = flagName(ownerFlag) })
		ownerLabel.TextColor3 = colors[s.owner] or T.text
	else
		ownerLabel.Text = L("hud.ownerNone")
		ownerLabel.TextColor3 = T.subtext
	end
	if prevOwner ~= s.owner then
		Minimap.setOwner(if s.owner then colors[s.owner] else nil)
	end
	if s.phase == "rooms" and game:GetService("RunService"):IsStudio() then
		showRoom()
	elseif prevPhase ~= s.phase and s.phase ~= "ended" then
		if resultPanel then
			resultPanel:Destroy()
			resultPanel = nil
		end
		local equipmentButton = resultGui:FindFirstChild("RoomLoadoutButton")
		if equipmentButton then
			equipmentButton:Destroy()
		end
		Ui.closePanels(resultGui)
		if roomPanel then
			roomPanel:Destroy()
			roomPanel = nil
		end
		if s.phase == "waiting" then
			matchMoney = 0
		end
	end
end

local function onFeed(d: { [string]: any })
	-- 配信データを変更せず、この画面の言語で自動生成の名前だけを表示する。
	d = table.clone(d)
	if d.killer then
		d.killer = Locale.actorName(d.killer, d.killerGuardNumber, d.killerGuardJob)
	end
	if d.victim then
		d.victim = Locale.actorName(d.victim, d.victimGuardNumber, d.victimJob)
	end
	if d.by then
		d.by = Locale.actorName(d.by, d.byGuardNumber, d.byJob)
	end
	if d.guild then
		d.guild = Locale.flagName(d.guild, false, nil, d.guildId)
	end
	if d.killerGuildName then
		d.killerGuildName = Locale.flagName(d.killerGuildName, false, nil, d.killerGuildId)
	end
	if d.t == "kill" then
		if d.killer then
			local myGuild = player:GetAttribute("GuildId")
			local isMe = d.killerId ~= nil and d.killerId == player.UserId
			local isAllyKiller = not isMe and myGuild ~= nil and d.killerGuildId == myGuild
			local isAllyVictim = myGuild ~= nil and d.victimGuildId == myGuild
			local hasAssist = (d.assists or 0) > 0

			local key: string
			local feedColor = relationColor(d.killerGuildId)

			if isMe then
				key = if hasAssist then "feed.killMeAssist" else "feed.killMe"
				feedColor = ALLY_COLOR
			elseif isAllyKiller then
				key = if hasAssist then "feed.killAllyAssist" else "feed.killAlly"
				feedColor = Color3.fromRGB(80, 170, 255)
			elseif isAllyVictim then
				key = if hasAssist then "feed.killEnemyAssist" else "feed.killEnemy"
				feedColor = Color3.fromRGB(255, 155, 65)
			else
				key = if hasAssist then "feed.killAssist" else "feed.kill"
			end

			addFeed(L(key, { killer = d.killer, victim = d.victim, n = d.assists }), feedColor)
			if isMe then
				showBanner(L("banner.kill"), T.accent)
			end
		else
			addFeed(L("feed.died", { victim = d.victim }), relationColor(d.victimGuildId))
		end
		-- C-45: 自分が倒された場合のフィードバックバナー
		-- （スマホでバナーと復活までの秒数・観戦バーが重なるので、バナーではなく秒数の上に出す）
		if d.victimId ~= nil and d.victimId == player.UserId then
			if d.killer then
				local name = d.killer
				if typeof(d.killerUsername) == "string" and d.killerUsername ~= "" and d.killerUsername ~= name then
					name ..= " (@" .. d.killerUsername .. ")"
				end
				deathCause = L("banner.killedByDetails", {
					killer = name,
					guild = d.killerGuildName or L("banner.unknownGuild"),
					job = if typeof(d.killerJob) == "string" and d.killerJob ~= "" then Locale.jobName(d.killerJob) else L("banner.unknownCause"),
					skill = if typeof(d.killerSkill) == "string" and d.killerSkill ~= "" then Locale.itemName(d.killerSkill) else L("banner.unknownCause"),
				})
			else
				deathCause = L("banner.defeated")
			end
			deathCauseAt = os.clock()
		end
	elseif d.t == "assist" then
		addFeed(L("feed.assistMe", { victim = d.victim }), T.good)
	elseif d.t == "capture" then
		-- C-75: 象徴破壊時のドラマチック演出（全画面フラッシュ・自ギルド/敵ギルド識別）
		-- 11/28ユーザー（#440）：画面の中央に大きく出し、城を取った音を鳴らす（前の電子音ではない）。
		local myGuild = player:GetAttribute("GuildId")
		local isMyGuild = (d.guildId and myGuild and d.guildId == myGuild) or (d.guild and d.guild == player:GetAttribute("GuildName"))
		local lost = not isMyGuild and myGuild ~= nil and state.owner ~= nil and state.owner == myGuild
		local guildName = if typeof(d.guildId) == "string" then Locale.flagName(d.guild or "", false, nil, d.guildId) else (d.guild or "")
		local bannerColor = if isMyGuild then ALLY_COLOR else ENEMY_COLOR
		local title = if isMyGuild then L("capture.titleAlly") elseif lost then L("capture.titleLost") else L("capture.titleOther", { guild = guildName })
		showCaptureSplash(title, L("capture.newOwner", { guild = guildName }), if isMyGuild then nil else L("capture.sentBack"), bannerColor)
		addFeed(L("feed.capture", { by = d.by, guild = d.guild }), bannerColor)
		triggerCaptureFlash(bannerColor)
		local sfx = require(game.ReplicatedStorage.ClientCommon.Sfx)
		-- 取った側は勝ちのファンファーレ、それ以外は落ちた響き。どちらも低い一打を重ねる。
		sfx.play(if isMyGuild then "captureWin" else "captureLoss", { steady = true })
		sfx.play("thud", { steady = true, volume = 0.55, pitch = if isMyGuild then 0.7 else 0.55, cut = 0.9 })
	elseif d.t == "announce" then
		local msgText = Locale.msg(if d.args then { key = d.key, args = d.args } else d.key or d.text)
		local bannerColor = if d.key == "announce.time10Sec" then T.bad else T.accent
		showBanner(msgText, bannerColor)
		addFeed(msgText, bannerColor)
		if d.key == "announce.start" then
			if not battleStartMark then
				battleStartMark = Ui.text(banner, "⚔️", {
					Name = "BattleStartMark",
					AnchorPoint = Vector2.new(0.5, 1),
					Position = UDim2.new(0.5, 0, 0, -8),
					Size = UDim2.fromOffset(72, 72),
					TextSize = 60,
					Active = false,
					Selectable = false,
				})
			end
			local mark = battleStartMark :: TextLabel
			mark.Visible = true
			task.delay(2.8, function()
				mark.Visible = false
			end)
			local sfx = require(game.ReplicatedStorage.ClientCommon.Sfx)
			sfx.play("battleStart", { steady = true, waitLoaded = true })
			sfx.play("thud", { steady = true, waitLoaded = true, volume = 0.6, pitch = 0.75, cut = 0.7 })
		else
			Fx.play("rbxasset://sounds/electronicpingshort.wav", 0.7)
		end
	elseif d.t == "respawn" then
		respawnAt = d.at
		buildJobChooser(d.sets, d.activeSet)
	elseif d.t == "setChanged" then
		for idx, b in chooserButtons do
			if typeof(idx) == "number" then
				b.BackgroundColor3 = if idx == d.setIndex then T.accent else T.panel2
				b.TextColor3 = if idx == d.setIndex then Color3.new(0, 0, 0) else T.text
			end
		end
		addFeed(L("feed.setChanged", { n = d.setIndex, job = Locale.jobName(d.job) }), T.accent)
	elseif d.t == "jobChanged" then
		for id, b in chooserButtons do
			if typeof(id) == "string" then
				b.BackgroundColor3 = if id == d.job then T.accent else T.panel2
				b.TextColor3 = if id == d.job then Color3.new(0, 0, 0) else T.text
			end
		end
		addFeed(L("job.changed", { job = Locale.jobName(d.job) }), T.accent)
	elseif d.t == "money" then
		matchMoney = d.total
	elseif d.t == "end" then
		-- The per-player result already shows victory/defeat. Do not overwrite it with the winner's name.
		return
	elseif d.t == "outcome" or d.t == "result" then
		if not resultGui:FindFirstChild("MatchOutcome") then
			local shade = Ui.frame(
				resultGui,
				{ Name = "MatchOutcome", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.35 }
			)
			Ui.text(shade, L(if d.draw then "result.draw" elseif d.won then "result.win" else "result.lose"), {
				Name = "OutcomeTitle",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.9, 0.3),
				TextScaled = true,
				Font = T.bold,
				TextColor3 = if d.won then T.accent else T.text,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		end
		if d.t == "outcome" then
			return
		end
		lastPersonalResult = d
		matchMoney = d.money or matchMoney
		showBanner(L(if d.draw then "result.draw" elseif d.won then "result.win" else "result.lose"), if d.won then T.accent else T.text)
	elseif d.t == "rooms" then
		local outcome = resultGui:FindFirstChild("MatchOutcome")
		if outcome then
			outcome:Destroy()
		end
		if game:GetService("RunService"):IsStudio() then
			showRoom()
		end
	elseif d.t == "toast" then
		-- 象徴の危機・攻め時の知らせ（C-65）など、サーバーからの短い知らせ
		Ui.toast(d.message, d.kind)
	end
end

-- いまの試合の段階（ほかのモジュールから使う）
function Hud.phase(): string?
	return state.phase
end

-- 象徴の残HP割合（0〜1、危機演出用 C-42）
function Hud.symbolRatio(): number
	if state.symbolMax and state.symbolMax > 0 and state.symbolHp then
		return math.clamp(state.symbolHp / state.symbolMax, 0, 1)
	end
	return 1
end

function Hud.symbolHealth(): (number, number)
	return state.symbolHp or 0, state.symbolMax or 0
end

local helpModal: Frame? = nil

local function toggleHelp()
	if helpModal then
		helpModal:Destroy()
		helpModal = nil
		return
	end
	local modal = Ui.frame(gui, {
		Name = "HelpModal",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, if Ui.layoutTouch() then 320 else 440, 0, if Ui.layoutTouch() then 250 else 280),
		BackgroundColor3 = Color3.fromRGB(20, 22, 32),
		ZIndex = 50,
	})
	Ui.corner(modal, 10)
	Ui.stroke(modal, T.accent, 2)
	helpModal = modal
	Ui.modal(modal, toggleHelp)

	local head = Ui.frame(modal, {
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundTransparency = 1,
		ZIndex = 51,
	})
	Ui.text(head, L("help.title"), {
		Position = UDim2.new(0, 12, 0, 0),
		Size = UDim2.new(1, -50, 1, 0),
		Font = T.bold,
		TextSize = 16,
		TextColor3 = T.accent,
		ZIndex = 51,
	})
	Ui.button(head, "×", toggleHelp, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = T.panel2,
		TextColor3 = T.text,
		TextSize = 14,
		ZIndex = 52,
	})

	local bodyText = if Ui.isGamepad()
		then require(game.ReplicatedStorage.ClientCommon.PadHints).text("help.guidePad")
		elseif Ui.isTouch() then L("help.guideTouch")
		else L("help.guidePc")
	Ui.text(modal, bodyText, {
		Position = UDim2.new(0, 14, 0, 42),
		Size = UDim2.new(1, -28, 1, -88),
		TextSize = 13,
		Font = T.font,
		TextColor3 = T.text,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 51,
	})

	Ui.button(modal, L("help.close"), toggleHelp, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(0, 120, 0, 32),
		BackgroundColor3 = T.panel2,
		TextColor3 = T.text,
		TextSize = 13,
		ZIndex = 52,
	})
end

function Hud.start()
	-- 入場・カウントダウン中に開戦音を先読みする。
	task.spawn(function()
		local sfx = require(game.ReplicatedStorage.ClientCommon.Sfx)
		local ids = { "rbxassetid://" .. sfx.Library.battleStart.id, "rbxassetid://" .. sfx.Library.thud.id }
		local sounds = {}
		for _, id in ids do
			local sound = Instance.new("Sound")
			sound.Name = "BattleOpeningPreload"
			sound.SoundId = id
			local service = game:GetService("SoundService")
			sound.Parent = if typeof(service) == "Instance" then service else workspace
			table.insert(sounds, sound)
		end
		pcall(function()
			game:GetService("ContentProvider"):PreloadAsync(sounds)
		end)
		for _, sound in sounds do
			sound:Destroy()
		end
	end)
	require(game.ReplicatedStorage.ClientCommon.ChatOverlay).start()
	game:GetService("ProximityPromptService").PromptTriggered:Connect(function(prompt, who)
		if who and who ~= player then
			return
		end
		local action = prompt.Parent and prompt.Parent:GetAttribute("SocialExit")
		if action == "NextMatch" then
			task.spawn(function()
				local ok, reply = pcall(function()
					return Net.func("NextMatch"):InvokeServer()
				end)
				Ui.toast(if ok and reply then reply.message else { key = "common.network" }, if ok and reply and reply.ok then "info" else "error")
			end)
		elseif action == "LeaveRoom" then
			Net.event("LeaveRoom"):FireServer()
		end
	end)
	gui = Ui.screen("Hud", 3)
	resultGui = Ui.screen("Result", 30)

	-- C-75: 象徴破壊時の全画面フラッシュ演出用フレーム
	local flash = Ui.frame(gui, {
		Name = "CaptureFlash",
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0, 0),
		BackgroundColor3 = Color3.fromRGB(255, 220, 80),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 40,
	})
	captureFlashFrame = flash
	local touchLayout = Ui.layoutTouch()
	local splash = Ui.frame(gui, {
		Name = "CaptureSplash",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if touchLayout then 0.4 else 0.36),
		Size = UDim2.new(if touchLayout then 0.62 else 0.5, 0, 0, if touchLayout then 132 else 168),
		BackgroundColor3 = Color3.fromRGB(14, 16, 24),
		BackgroundTransparency = 0.18,
		Visible = false,
		Active = false,
		ZIndex = 41,
	})
	Ui.corner(splash, 12)
	Ui.stroke(splash, ALLY_COLOR, 3)
	local splashMax = Instance.new("UISizeConstraint")
	splashMax.MaxSize, splashMax.MinSize = Vector2.new(620, 200), Vector2.new(260, 100)
	splashMax.Parent = splash
	Instance.new("UIScale").Parent = splash
	Ui.text(splash, "🏰", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(if touchLayout then 52 else 68, if touchLayout then 52 else 68),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 43,
	})
	local function splashLine(name: string, y: number, h: number, size: number, font: Enum.Font)
		local l = Ui.text(splash, "", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, y, 0),
			Size = UDim2.new(0.94, 0, h, 0),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = true,
			TextWrapped = true,
			Font = font,
			ZIndex = 42,
		})
		local limit = Instance.new("UITextSizeConstraint")
		limit.MaxTextSize = size
		limit.Parent = l
	end
	splashLine("Title", 0.22, 0.34, if touchLayout then 30 else 44, Enum.Font.GothamBlack)
	splashLine("Sub", 0.58, 0.18, if touchLayout then 17 else 22, Enum.Font.GothamBold)
	splashLine("Note", 0.78, 0.15, if touchLayout then 14 else 17, Enum.Font.GothamBold)
	captureSplash = splash

	-- C-67: クイック操作ガイドボタン（❓）
	-- 残り時間・城主は、画面の一番上の帯の右端に置く（2026-10-08 ユーザー指示：画面の中央をふさがない）
	topGui = Ui.topbarScreen("HudTop", 3)
	local consoleLayout = require(game:GetService("ReplicatedStorage").ClientCommon.BattleHudLayout).isConsole()
	local helpBtn = Ui.button(topGui, "❓", toggleHelp, {
		Name = "HelpButton",
		AnchorPoint = if consoleLayout then Vector2.new(1, 0) else Vector2.new(1, 0.5),
		Position = require(game.ReplicatedStorage.ClientCommon.BattleHudLayout).helpPosition(),
		Size = require(game.ReplicatedStorage.ClientCommon.BattleHudLayout).helpSize(),
		BackgroundColor3 = T.panel,
		TextColor3 = T.accent,
		TextSize = 14,
		Font = T.bold,
		ZIndex = 15,
	})
	Ui.corner(helpBtn, 6)
	Ui.stroke(helpBtn, Color3.fromRGB(60, 60, 80), 1)

	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.F1 then
			toggleHelp()
		end
	end)
	-- 初めての大戦では、操作ガイドを最初に1回だけ開く（設計書 4.1・#109。サーバーが FirstBattle を付ける）
	local guideShown = false
	local function maybeShowGuide()
		if not guideShown and player:GetAttribute("FirstBattle") == true then
			guideShown = true
			if not helpModal then
				toggleHelp()
			end
		end
	end
	player:GetAttributeChangedSignal("FirstBattle"):Connect(maybeShowGuide)
	task.defer(maybeShowGuide)

	-- 右上：残り時間と城主。象徴のHPは象徴の上のバーで見せるので、ここには出さない（2026-10-08 ユーザー指示）
	local tenFoot = false
	pcall(function()
		tenFoot = game:GetService("GuiService"):IsTenFootInterface()
	end)
	if tenFoot then
		topGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	end
	local top = Ui.frame(topGui, {
		Name = "MatchStatus",
		AnchorPoint = if tenFoot then Vector2.new(1, 0) else Vector2.new(1, 0.5),
		Position = if tenFoot then UDim2.new(0.95, -160, 0, 32) else UDim2.new(1, -166, 0.5, 0),
		Size = UDim2.new(0, 236, 0, 44),
		BackgroundColor3 = T.bg,
		BackgroundTransparency = 0.3,
	})
	Ui.corner(top, 8)
	local layout = require(game.ReplicatedStorage.ClientCommon.BattleHudLayout)
	local function placeTop()
		top.Position = layout.statusPosition()
		top.Size = UDim2.fromOffset(layout.statusWidth(), 44)
		helpBtn.Position = layout.helpPosition()
		helpBtn.Size = layout.helpSize()
	end
	layout.Changed:Connect(placeTop)
	placeTop()
	phaseLabel = Ui.text(
		top,
		"",
		{ Position = UDim2.new(0, 8, 0, 3), Size = UDim2.new(1, -108, 0, 16), TextScaled = true, TextWrapped = false, TextSize = 12, TextColor3 = T.subtext }
	)
	timerLabel = Ui.text(top, "", {
		Name = "Timer",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.new(0, 96, 1, -6),
		TextScaled = true,
		TextWrapped = false,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 26,
		Font = Enum.Font.GothamBlack,
	})
	local timerLimit = Instance.new("UITextSizeConstraint")
	timerLimit.MinTextSize, timerLimit.MaxTextSize, timerLimit.Parent = 20, 26, timerLabel
	ownerLabel = Ui.text(top, "", {
		Position = UDim2.new(0, 8, 0, 20),
		Size = UDim2.new(1, -108, 0, 20),
		TextScaled = true,
		TextWrapped = false,
		TextSize = 14,
		Font = T.bold,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	-- 左上：この試合で入ったお金と戦功

	-- 味方ギルドメンバーのヘルスフレーム（C-49）
	local compactAllies = Ui.layoutTouch()
	allyFrame = Ui.frame(gui, {
		Name = "AllyFrames",
		AnchorPoint = if compactAllies then Vector2.new(0.5, 1) else Vector2.zero,
		Position = if compactAllies then UDim2.new(0.5, -40, 1, -66) else UDim2.new(0, 10, 0, 274),
		Size = if compactAllies then UDim2.new(0, 260, 0, 94) else UDim2.new(0, 180, 0, 0),
		AutomaticSize = if compactAllies then Enum.AutomaticSize.None else Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
	})
	Ui.text(allyFrame, L("hud.alliesTitle"), {
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 12,
		Font = T.bold,
		TextColor3 = T.subtext,
	})
	allyRows = Ui.frame(allyFrame, {
		Position = UDim2.new(0, 0, 0, 18),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	})
	if compactAllies then
		-- 5行の縦積みで移動スティックと画面下端に重ならないよう、2列3段にする。
		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.new(0.5, -2, 0, 24)
		grid.CellPadding = UDim2.fromOffset(4, 2)
		grid.FillDirectionMaxCells = 2
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = allyRows
	else
		Ui.list(allyRows, 2)
	end

	-- 告知：PC は右（ミニマップの下）、スマホは左（技ボタンと重ならないように）
	feedList = Ui.frame(gui, {
		Name = "FeedList",
		-- PC は左下（右下は技ボタン）。スマホは左上
		AnchorPoint = if Ui.layoutTouch() then Vector2.new(0, 0) else Vector2.new(0, 1),
		Position = if Ui.layoutTouch() then UDim2.new(0, 10, 0, 118) else UDim2.new(0, 10, 1, -12),
		Size = UDim2.new(0, if Ui.layoutTouch() then 240 else 280, 0, if Ui.layoutTouch() then 88 elseif Ui.isGamepad() then 210 else 150),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	})
	Ui.list(feedList, 2)

	-- スマホは左の戦功一覧・右のミニマップに重ならない幅に収め、長い文（英語など）は縮めて折り返す
	local touch = Ui.layoutTouch()
	banner = Ui.text(gui, "", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, if touch then 0.44 else 0.3),
		Size = if touch then UDim2.new(0.52, 0, 0, 64) else UDim2.new(0.9, 0, 0, 50),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 34,
		-- 長い告知は枠に収まるよう小さくする（大きさの上限は 34。下の UITextSizeConstraint）
		TextScaled = true,
		TextWrapped = true,
		Font = Enum.Font.GothamBlack,
		Visible = false,
	})
	local bannerLimit = Instance.new("UITextSizeConstraint")
	bannerLimit.MaxTextSize = 34
	bannerLimit.Parent = banner
	-- 出撃前の操作の案内（設計書 4.10：新規プレイヤーの導入）
	-- 下の中央（キャラに重ねない。2026-10-08 に自分の HP を頭の上へ移したので空いた場所）
	hintLabel = Ui.text(
		gui,
		if Ui.isTouch() then L("hint.touch") elseif Ui.isGamepad() then require(game.ReplicatedStorage.ClientCommon.PadHints).text("hint.pad") else L("hint.pc"),
		{
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -16),
			-- コントローラーの英語の案内は3行になるので3行分の高さにする。
			Size = UDim2.new(0.8, 0, 0, if Ui.isGamepad() then 108 else 48),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 15,
			Font = T.bold,
			TextStrokeTransparency = 0.3,
			Visible = false,
		}
	)
	respawnLabel = Ui.text(gui, "", {
		Name = "RespawnLabel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.37),
		Size = UDim2.new(0.84, 0, 0, if Ui.layoutTouch() then 106 else 120),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = if Ui.layoutTouch() then 18 else 24,
		TextWrapped = true,
		TextStrokeTransparency = 0.4,
		Font = T.bold,
		Visible = false,
	})
	respawnLabel.TextScaled = true
	local deathTextLimit = Instance.new("UITextSizeConstraint")
	deathTextLimit.MinTextSize = if Ui.layoutTouch() then 16 else 20
	deathTextLimit.MaxTextSize = if Ui.layoutTouch() then 18 else 24
	deathTextLimit.Parent = respawnLabel
	jobChooser = Ui.frame(gui, {
		Name = "JobChooser",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.45, 34),
		Size = UDim2.new(0.9, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
	})
	local jobLayout = Instance.new("UIGridLayout")
	jobLayout.CellSize = UDim2.fromOffset(if Ui.layoutTouch() then 84 else 104, 36)
	jobLayout.CellPadding = UDim2.fromOffset(6, 6)
	jobLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	jobLayout.Parent = jobChooser
	-- This persistent HUD panel is hidden outside respawn, so the navigation scope is active
	-- only while the set buttons are visible. D-pad selection and A use Roblox's GUI input.
	Ui.modal(jobChooser)

	-- C-77: 倒れた時の生存味方観戦バー（SpectateBar）
	spectateBar = Ui.frame(gui, {
		Name = "SpectateBar",
		AnchorPoint = Vector2.new(0.5, 0),
		-- スマホは右下の技のボタンにかからないよう、味方の枠と同じく少し左へ
		Position = UDim2.new(0.5, if Ui.layoutTouch() then -40 else 0, 0.45, 76),
		Size = UDim2.new(0, if Ui.layoutTouch() then 320 else 380, 0, 34),
		BackgroundColor3 = Color3.fromRGB(20, 22, 32),
		BackgroundTransparency = 0.2,
		Visible = false,
		ZIndex = 25,
	})
	Ui.corner(spectateBar, 8)
	Ui.stroke(spectateBar, T.accent, 1)

	spectateText = Ui.text(spectateBar, "", {
		Name = "SpectateText",
		Position = UDim2.new(0, 8, 0, 0),
		Size = UDim2.new(1, -16, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 13,
		Font = T.bold,
		TextColor3 = T.accent,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 26,
	})

	-- 自分の HP：自分のキャラの頭の上（2026-10-08 ユーザー指示）。ギルドの札のすぐ下
	selfHp = Instance.new("BillboardGui")
	selfHp.Name = "SelfHpBar"
	selfHp.Size = UDim2.fromOffset(if Ui.isGamepad() then 150 else 104, if Ui.isGamepad() then 22 else 13)
	-- ギルドの札と同じ高さに付け、自分の大きさの 1.5 倍だけ画面の上へずらす（見下ろしで札と重ならない）
	selfHp.StudsOffset = Vector3.new(0, 1.2, 0)
	selfHp.SizeOffset = Vector2.new(0, 1.5)
	selfHp.AlwaysOnTop = false
	selfHp.LightInfluence = 0
	selfHp.ResetOnSpawn = false
	selfHp.Parent = gui.Parent
	local hpBar = Ui.frame(selfHp, {
		Name = "HpBar",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(20, 20, 28),
	})
	Ui.corner(hpBar, 8)
	Ui.stroke(hpBar, Color3.fromRGB(10, 8, 6), 1.5)
	hpFill = Ui.frame(hpBar, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.good })
	Ui.corner(hpFill, 8)
	hpText = Ui.text(hpBar, "", {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = if Ui.isGamepad() then 15 else 11,
		Font = T.bold,
		TextStrokeTransparency = 0.3,
		ZIndex = 2,
	})

	Net.event("BattleState").OnClientEvent:Connect(onState)
	Net.event("Feed").OnClientEvent:Connect(onFeed)
	Net.event("Notify").OnClientEvent:Connect(function(message: any, kind: string?)
		Ui.toast(message, kind)
	end)

	local lastAllyUpdate = 0
	RunService.RenderStepped:Connect(function()
		local now = workspace:GetServerTimeNow()
		if now - lastAllyUpdate >= 0.25 then
			lastAllyUpdate = now
			updateAllies()
			hintLabel.Text = if Ui.isGamepad()
				then require(game.ReplicatedStorage.ClientCommon.PadHints).text("hint.pad")
				else L(if Ui.isTouch() then "hint.touch" else "hint.pc")
		end
		if state.endsAt then
			timerLabel.Text = if state.phase == "rooms" then "" else Ui.formatTime(state.endsAt - now)
		end
		require(game.ReplicatedStorage.ClientCommon.ChatOverlay).setMoney(L("hud.money", { amount = matchMoney }))
		local c = player.Character
		local h = c and c:FindFirstChildOfClass("Humanoid")
		local head = c and (c:FindFirstChild("Head") or c:FindFirstChild("HumanoidRootPart")) :: BasePart?
		if selfHp.Adornee ~= head then
			selfHp.Adornee = head
		end
		selfHp.Enabled = head ~= nil and h ~= nil and h.Health > 0
		if h then
			hpFill.Size = UDim2.fromScale(math.clamp(h.Health / math.max(h.MaxHealth, 1), 0, 1), 1)
			hpFill.BackgroundColor3 = if h.Health / h.MaxHealth < 0.3 then T.bad else T.good
			hpText.Text = `{math.ceil(h.Health)} / {h.MaxHealth}`
		end
		local isDead = respawnAt > now and (not h or h.Health <= 0)
		if isDead then
			respawnLabel.Visible = true
			local wait = L("hud.respawn", { sec = math.ceil(respawnAt - now) })
			respawnLabel.Text = if deathCause ~= "" then deathCause .. "\n" .. wait else wait
			jobChooser.Visible = next(chooserButtons) ~= nil

			-- C-77: 生存味方の観戦カメラ追従
			local livingAllies = getLivingAllies()
			if #livingAllies > 0 then
				spectateBar.Visible = true
				-- 見ていた人がまだ生きていれば、その人の位置から数える（倒れたら同じ番号の人へ）
				for i, p in livingAllies do
					if p.UserId == spectateUserId then
						spectateIndex = i
					end
				end
				spectateIndex = ((spectateIndex - 1) % #livingAllies) + 1
				local targetPlayer = livingAllies[spectateIndex]
				spectateUserId = targetPlayer.UserId
				local jobKey = (targetPlayer:GetAttribute("Job") :: string?) or ""
				local jobName = if jobKey ~= "" then Locale.jobName(jobKey) else ""
				spectateText.Text = L("spectate.title", { name = targetPlayer.DisplayName, job = jobName })

				local tChar = targetPlayer.Character
				local tRoot = tChar and tChar:FindFirstChild("HumanoidRootPart") :: BasePart?
				if tRoot then
					CameraController.setSpectateTarget(tRoot.Position)
				else
					CameraController.setSpectateTarget(nil)
				end
			else
				spectateBar.Visible = true
				spectateText.Text = L("spectate.noAllies")
				CameraController.setSpectateTarget(nil)
			end
		else
			-- 復活したら消す（倒された知らせが復活の時刻より先に届いても、すぐには消さない）
			if os.clock() - deathCauseAt > 2 then
				deathCause = ""
			end
			respawnLabel.Visible = false
			local wasChoosing = jobChooser.Visible
			jobChooser.Visible = false
			if wasChoosing then
				require(game.ReplicatedStorage.ClientCommon.GamepadNavigation).releaseSelection(jobChooser)
			end
			spectateBar.Visible = false
			CameraController.setSpectateTarget(nil)
		end
	end)
end

return Hud
