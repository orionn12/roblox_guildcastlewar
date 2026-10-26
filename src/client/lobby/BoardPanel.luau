--!strict
-- 掲示板（設計書 4.8）：あなたのフラッグ、募集中のフラッグ、ギルドランキング、進行中の大戦（途中参加）。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))

local State = require(script.Parent.State)
local TravelScreen = require(game:GetService("ReplicatedStorage").ClientCommon.TravelScreen)

local BoardPanel = {}

local T = Ui.Theme
local L = Locale.t

local function section(parent: Instance, title: string, order: number)
	Ui.text(parent, title, { Font = T.bold, TextSize = 18, TextColor3 = T.accent, LayoutOrder = order, Size = UDim2.new(1, 0, 0, 26) })
end

local function sideLabel(parent: Instance, text: string, color: Color3)
	Ui.text(parent, text, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.new(0, 110, 0, 30),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = color,
		TextSize = 13,
		Font = T.bold,
	})
end

local function sideButton(parent: Instance, text: string, onClick: () -> ())
	Ui.button(parent, text, onClick, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.new(0, 110, 0, 40),
		BackgroundColor3 = T.accent2,
	})
end

local showWeekly = false
local requestingSortie = false

local function supportsPlusPurchase(): boolean
	local ok, tenFoot = pcall(function()
		return game:GetService("GuiService"):IsTenFootInterface()
	end)
	if ok and tenFoot then
		return false
	end
	if game:GetService("UserInputService").VREnabled then
		return false
	end
	return true
end

local function render(list: ScrollingFrame)
	Ui.clear(list)
	local board = State.getBoard()
	local profile = State.getProfile()
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	-- 本日のボーナス
	section(list, L("board.dailyBonusTitle"), nextOrder())
	local bonusBox = Ui.frame(list, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = nextOrder(),
		BackgroundColor3 = T.panel,
	})
	Ui.corner(bonusBox, 8)
	Ui.padding(bonusBox, 8)
	Ui.list(bonusBox, 4)
	local battleText = if profile.dailyBattleAvailable ~= false then L("board.dailyBattleAvailable") else L("board.dailyBattleClaimed")
	local battleColor = if profile.dailyBattleAvailable ~= false then T.good else T.subtext
	Ui.text(bonusBox, battleText, {
		Font = T.bold,
		TextSize = 13,
		TextColor3 = battleColor,
		Size = UDim2.new(1, 0, 0, 18),
	})
	for _, quest in profile.quests or {} do
		Ui.text(
			bonusBox,
			L(quest.key)
				.. "  "
				.. tostring(quest.progress)
				.. "/"
				.. tostring(quest.target)
				.. "  "
				.. L(if quest.completed then "quest.completed" else "quest.reward", { amount = quest.reward }),
			{
				Name = "Quest_" .. quest.id,
				TextSize = 13,
				TextWrapped = true,
				TextColor3 = if quest.completed then T.subtext else T.text,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
			}
		)
	end
	-- ギルドで出撃するとお得（設計書 5章・6章 #105）
	Ui.text(bonusBox, L("board.guildBonus"), {
		Name = "GuildBonusNote",
		TextSize = 12,
		TextColor3 = T.subtext,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})

	-- 出撃待ちの募集画面は廃止（会社 Q-9）。最初の1人から出撃できる。
	Ui.text(
		bonusBox,
		L("board.plusBonus"),
		{ Name = "PlusBonusNote", TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0), TextSize = 14, TextColor3 = T.accent }
	)
	if profile.hasRobloxPlus then
		Ui.text(bonusBox, L("board.plusSubscribed"), { TextColor3 = T.good, Size = UDim2.new(1, 0, 0, 26) })
	elseif supportsPlusPurchase() then
		Ui.button(bonusBox, L("board.plusJoin"), function()
			local ok = pcall(function()
				(game:GetService("MarketplaceService") :: any):PromptRobloxSubscriptionPurchase(game:GetService("Players").LocalPlayer)
			end)
			if not ok then
				Ui.toast("board.plusUnavailable", "info")
			end
		end, { Name = "RobloxPlusJoin", Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = T.accent2 })
	end
	Ui.button(list, L("board.sortie"), function()
		if requestingSortie then
			return
		end
		requestingSortie = true
		TravelScreen.show()
		local result = State.request("sortie")
		if not result.ok then
			TravelScreen.clear()
		end
		requestingSortie = false
	end, { Name = "SortieButton", Size = UDim2.new(1, 0, 0, 64), BackgroundColor3 = T.accent, TextColor3 = Color3.new(0, 0, 0), LayoutOrder = -100 })

	-- ギルドランキング（累計／今週。設計書 11.5 D-6）
	section(list, L(if showWeekly then "board.rankingWeekly" else "board.ranking"), nextOrder())
	local tabs = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = nextOrder() })
	for i, weekly in { false, true } do
		Ui.button(tabs, L(if weekly then "board.tabWeekly" else "board.tabTotal"), function()
			showWeekly = weekly
			render(list)
		end, {
			Name = if weekly then "TabWeekly" else "TabTotal",
			Position = UDim2.new((i - 1) * 0.5, if i == 2 then 4 else 0, 0, 0),
			Size = UDim2.new(0.5, -4, 1, 0),
			TextSize = 14,
			BackgroundColor3 = if showWeekly == weekly then T.accent else T.panel2,
			TextColor3 = if showWeekly == weekly then Color3.new(0, 0, 0) else T.text,
		})
	end
	local ranking = (if showWeekly then board.weeklyRanking else board.ranking) or {}
	if #ranking == 0 then
		Ui.text(
			list,
			L("board.noRanking"),
			{ TextColor3 = T.subtext, LayoutOrder = nextOrder(), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }
		)
	end
	local myGuild = profile.guild and profile.guild.id
	for i, g in ranking do
		local row = Ui.frame(list, {
			Size = UDim2.new(1, 0, 0, 30),
			LayoutOrder = nextOrder(),
			BackgroundColor3 = if g.id == myGuild then T.panel2 else T.panel,
		})
		Ui.corner(row, 6)
		local medal = tostring(i)
		local rankColor = if i == 1
			then Color3.fromRGB(255, 210, 73)
			elseif i == 2 then Color3.fromRGB(208, 220, 235)
			elseif i == 3 then Color3.fromRGB(208, 139, 83)
			else T.text
		Ui.text(row, medal, { Position = UDim2.fromOffset(18, 0), Size = UDim2.new(0, 32, 1, 0), TextColor3 = rankColor, Font = T.bold, TextSize = 18 })
		local chip = Ui.frame(row, { Size = UDim2.new(0, 8, 1, -10), Position = UDim2.new(0, 6, 0, 5), BackgroundColor3 = Ui.rgb(g.color) })
		Ui.corner(chip, 3)
		-- ギルドランキング：ポイント順（ギルドレベルは撤去。#107）
		-- 同盟を組んでいれば、横に同盟の相手を出す（設計書 4.7）
		local allyText = if g.allies and #g.allies > 0 then "  " .. L("board.rankAllies", { list = table.concat(g.allies, " / ") }) else ""
		Ui.text(row, `{g.name}  {L("board.rankPoints", { n = g.points or 0 })}{allyText}`, {
			Position = UDim2.new(0, 52, 0, 0),
			Size = UDim2.new(1, -152, 1, 0),
			Font = T.bold,
			TextSize = 15,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		Ui.text(row, L("board.points", { n = g.points }), {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 0),
			Size = UDim2.new(0, 100, 1, 0),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = T.accent,
			Font = T.bold,
		})
	end

	-- 進行中の大戦
	section(list, L("board.battles"), nextOrder())
	local battles = board.battles or {}
	if #battles == 0 then
		Ui.text(list, L("board.noBattles"), { TextColor3 = T.subtext, LayoutOrder = nextOrder() })
	end
	for _, b in battles do
		local row = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 70), LayoutOrder = nextOrder(), BackgroundColor3 = T.panel })
		Ui.corner(row, 8)
		local names = {}
		for _, f in b.flags do
			table.insert(names, `{if f.owner then "👑" else ""}{f.name}({f.players})`)
		end
		Ui.text(
			row,
			L("board.battleInfo", { time = Ui.formatTime(b.remaining), n = b.total }),
			{ Position = UDim2.new(0, 10, 0, 4), Size = UDim2.new(1, -130, 0, 22), Font = T.bold }
		)
		Ui.text(row, table.concat(names, "  "), { Position = UDim2.new(0, 10, 0, 28), Size = UDim2.new(1, -130, 0, 36), TextSize = 13, TextColor3 = T.subtext })
		local targets = b.targets or {}
		if #targets > 0 then
			-- 無所属：参加先を選ぶ（傭兵を受け入れるギルド・臨時ギルド A〜E）
			local grid = Ui.frame(list, {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = nextOrder(),
			})
			grid.Name = "BattleTargets"
			local layout = Instance.new("UIGridLayout")
			layout.CellSize = UDim2.new(0.32, 0, 0, 34)
			layout.CellPadding = UDim2.fromOffset(6, 6)
			layout.Parent = grid
			for _, t in targets do
				local label = L("board.teamCount", { name = Locale.flagName(t.name, t.temporary), n = t.players, cap = t.cap })
				Ui.button(grid, label, function()
					State.request("joinBattleAs", { id = b.id, target = t.id })
				end, {
					Name = "Target_" .. t.id,
					TextSize = 12,
					BackgroundColor3 = if t.canJoin then (if t.temporary then T.panel2 else T.accent2) else T.panel,
					TextColor3 = if t.canJoin then T.text else T.subtext,
					AutoButtonColor = t.canJoin,
				})
			end
		elseif b.canJoin then
			sideButton(row, L("board.joinBattle"), function()
				State.request("joinBattle", b.id)
			end)
		else
			sideLabel(row, if b.reason then L(b.reason) else L("board.cannotJoin"), T.subtext)
		end
	end
end

function BoardPanel.open(screen: ScreenGui)
	local conn: RBXScriptConnection? = nil
	local _, body = Ui.panel(screen, L("facility.board"), function()
		if conn then
			conn:Disconnect()
		end
	end)

	local topBar = Ui.frame(body, {
		Size = UDim2.new(1, 0, 0, 32),
		Position = UDim2.new(0, 0, 0, 0),
		BackgroundTransparency = 1,
	})

	local refreshing = false
	local refreshBtn: TextButton? = nil
	refreshBtn = Ui.button(topBar, L("board.refresh"), function()
		if refreshing then
			return
		end
		refreshing = true
		if refreshBtn then
			refreshBtn.Text = L("board.refreshing")
		end
		State.refresh()
		task.delay(1, function()
			refreshing = false
			if refreshBtn and refreshBtn.Parent then
				refreshBtn.Text = L("board.refresh")
			end
		end)
	end, {
		Name = "RefreshButton",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, 150, 0, 30),
		BackgroundColor3 = T.accent,
		Font = T.bold,
		TextSize = 13,
	})

	local list = Ui.scroll(body)
	list.Position = UDim2.new(0, 0, 0, 36)
	list.Size = UDim2.new(1, 0, 1, -36)
	Ui.list(list, 8)
	-- 掲示板の中身・自分の部屋・募集スキルに関係するものが変わったときだけ描き直す。
	-- 出撃までの秒読みと募集の待ち時間を出している間は、1 秒ごとに描き直す
	local refresh = Ui.refresher(list, function()
		local p = State.getProfile()
		local b: { [string]: any } = State.board or {}
		local now = State.serverNow()
		local ticking = b.countdownAt ~= nil or (p.recruitReadyAt or 0) > now
		return Ui.signature({
			board = b,
			job = p.job,
			guildId = p.guildId,
			guild = p.guild and p.guild.id,
			quests = p.quests,
			hasRobloxPlus = p.hasRobloxPlus,
			plusPurchaseSupported = supportsPlusPurchase(),
			dailyBattle = p.dailyBattleAvailable,
			dailyWin = p.dailyWinAvailable,
			recruitReadyAt = p.recruitReadyAt,
			second = if ticking then math.floor(now) else 0,
		})
	end, function()
		render(list)
	end)
	refresh()
	conn = State.Changed:Connect(refresh)
end

return BoardPanel
