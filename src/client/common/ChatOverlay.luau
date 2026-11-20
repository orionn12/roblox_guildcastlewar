--!strict
-- 標準チャットを閉じている間の表示専用ログ。受信・フィルター済みの文だけを使う。
local Players = game:GetService("Players")
local Chat = game:GetService("TextChatService")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Presentation = require(Shared.ChatPresentation)
local Ui = require(script.Parent.Ui)
local ClientSettings = require(script.Parent.ClientSettings)
local Overlay = {}
local started = false
local entries: { { text: string, color: Color3, rows: number, message: any?, argsByLanguage: { [string]: any }? } } = {}
local seen: { [string]: boolean } = {}
local ids: { string } = {}
local refresh = function() end
local amount = ""
local amountLabel: TextLabel? = nil
local white = Color3.fromRGB(255, 255, 255)
local green = Color3.fromRGB(110, 240, 135)
local yellow = Color3.fromRGB(255, 222, 90)

function Overlay.setMoney(text: string)
	amount = text
	if amountLabel then
		amountLabel.Text = text
	end
end

-- 文の横幅を測る。測れない環境では文字数から見積もる。
local function measure(text: string, size: number, font: Enum.Font, width: number): number
	local ok, bounds = pcall(function()
		return game:GetService("TextService"):GetTextSize(text, size, font, Vector2.new(10000, size * 2))
	end)
	if ok and typeof(bounds) == "Vector2" and bounds.X > 0 then
		return bounds.X
	end
	local length = utf8.len(text) or #text
	return math.min(length * size, width * 3)
end

local function append(text: string, kind: string, message: any?, argsByLanguage: { [string]: any }?)
	if text == "" or not text:match("%S") then
		return
	end
	table.insert(entries, {
		text = text:gsub("[\r\n]", " "),
		message = message,
		argsByLanguage = argsByLanguage,
		color = if kind == "notice" then yellow elseif kind == "public" then white else green,
		-- 11/18ユーザー指示：短いお知らせは1行に詰め、会話と離れて見えないようにする（行数は表示時に測る）。
		rows = if kind == "notice" then 2 else 1,
	})
	if #entries > 8 then
		table.remove(entries, 1)
	end
end

-- CrossChatのサーバーフィルター済み本文と運営のお知らせも同じ受信順へ入れる。
function Overlay.add(text: string, kind: string)
	append(text, kind)
	refresh()
end

-- お知らせは表示済みの文ではなくキー/引数で残す。会話本文は翻訳しない。
function Overlay.notice(message: any)
	local stored = if typeof(message) == "table"
		then { key = message.key, args = if typeof(message.args) == "table" then table.clone(message.args) else nil }
		else message
	append(Locale.msg(stored), "notice", stored)
	refresh()
end

function Overlay.receive(message: TextChatMessage)
	if message.Status ~= Enum.TextChatMessageStatus.Success or not message.TextSource then
		return
	end
	local kind = Presentation.kind(message.TextChannel)
	if not kind and message.TextChannel and message.TextChannel:GetAttribute("AllianceId") then
		kind = "guild"
	end
	if kind ~= "public" and kind ~= "team" and kind ~= "guild" then
		return
	end
	local text = message.Text
	if text == "" or not text:match("%S") then
		return
	end
	local id = message.MessageId
	if id ~= "" then
		if seen[id] then
			return
		end
		seen[id] = true
		table.insert(ids, id)
		if #ids > 100 then
			local oldest = table.remove(ids, 1)
			if oldest then
				seen[oldest] = nil
			end
		end
	end
	local player = Players:GetPlayerByUserId(message.TextSource.UserId)
	local name = if player then player.DisplayName else tostring(message.TextSource.UserId)
	append(name .. ": " .. text, kind)
	refresh()
end

function Overlay.start()
	if started then
		return
	end
	started = true
	local gui = Ui.screen("ChatOverlay", 3)
	local log = Ui.frame(gui, { Name = "ReadOnlyChatLog", BackgroundTransparency = 1, Active = false, Selectable = false })
	local labels = {}
	for i = 1, 8 do
		labels[i] = Ui.text(log, "", {
			Name = "Line" .. i,
			-- 文の上のタップ/クリックは受け止め、背後の技発動へ通さない。選択や操作は付けない。
			Active = true,
			Selectable = false,
			RichText = false,
			BackgroundTransparency = 1,
			TextStrokeTransparency = 0.35,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
	end
	require(script.Parent.ChatComposer).start(gui)
	local moneyGui = Ui.topbarScreen("BattleMoney", 3)
	local money = Ui.text(moneyGui, "", {
		Name = "ChatMoney",
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(124, 28),
		Active = false,
		Selectable = false,
		RichText = false,
		BackgroundTransparency = 1,
		TextColor3 = Ui.Theme.good,
		TextStrokeTransparency = 0.35,
		-- 11/18ユーザー指示：戦場のお金は大きすぎたので、決まった小さめの文字にする。
		TextScaled = false,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 16,
	})
	amountLabel = money
	local lastNotice = ""
	local guideAdded = false
	refresh = function()
		local lobby = workspace:FindFirstChild("Lobby") ~= nil and Players.LocalPlayer:GetAttribute("StudioBattle") ~= true
		local phone = Ui.isTouch()
		local size = Ui.viewportSize(workspace.CurrentCamera)
		-- 純正ボタンの少し下から8行。11/18ユーザー指示で行を詰め、上の帯から少し離す。
		local gamepad = Ui.isGamepad()
		local lineHeight = if phone then 18 elseif gamepad then 27 else 23
		local textSize = if phone then 14 elseif gamepad then 24 else 19
		local y = 10
		local width = math.min(if phone then 340 else 580, size.X - (if phone then 190 else 250))
		log.Position = UDim2.fromOffset(12, y)
		log.Size = UDim2.fromOffset(width, 8 * lineHeight)
		local language = Locale.language()
		if lobby and not guideAdded then
			guideAdded = true
			append(Locale.t("lobby.mission"), "notice", { key = "lobby.mission" })
		end
		local custom = ReplicatedStorage:GetAttribute(if language == "ja" then "OperationsNoticeJa" else "OperationsNoticeEn")
		local notice = if lobby then (if typeof(custom) == "string" then custom else Config.OperationsNotice[language]) else ""
		local argsByLanguage = {}
		for _, lang in { "ja", "en" } do
			local value = ReplicatedStorage:GetAttribute(if lang == "ja" then "OperationsNoticeJa" else "OperationsNoticeEn")
			argsByLanguage[lang] = { message = if typeof(value) == "string" then value else Config.OperationsNotice[lang] }
		end
		local noticeId = if lobby then argsByLanguage.ja.message .. "\0" .. argsByLanguage.en.message else ""
		if noticeId ~= lastNotice then
			lastNotice = noticeId
			if notice and notice:match("%S") then
				append(Locale.t("lobby.operationsNotice", { message = notice }), "notice", { key = "lobby.operationsNotice" }, argsByLanguage)
			end
		end
		local nextY = 0
		local index = 1
		for _, label in labels do
			label.Visible = false
		end
		local function line(text: string, color: Color3, rows: number)
			local label = labels[index]
			label.Text, label.TextColor3 = text, color
			label.Position = UDim2.fromOffset(0, nextY)
			label.Size = UDim2.new(1, 0, 0, lineHeight * rows)
			label.TextSize = textSize
			label.TextWrapped = rows > 1
			label.Visible = true
			nextY += lineHeight * rows
			index += 1
		end
		-- お知らせは幅に収まれば1行、収まらなければ2行で折り返す。
		for _, entry in entries do
			if entry.color == yellow then
				if entry.message then
					local message = if entry.argsByLanguage then { key = entry.message.key, args = entry.argsByLanguage[language] } else entry.message
					entry.text = Locale.msg(message):gsub("[\r\n]", " ")
				end
				entry.rows = if measure(entry.text, textSize, labels[1].Font, width) > width then 2 else 1
			end
		end
		local first, usedRows = #entries + 1, 0
		for i = #entries, 1, -1 do
			if usedRows + entries[i].rows > 8 then
				break
			end
			usedRows += entries[i].rows
			first = i
		end
		for i = first, #entries do
			line(entries[i].text, entries[i].color, entries[i].rows)
		end

		money.Position = UDim2.new(0, 8, 0.5, 0)
		money.Visible = not lobby
		money.Size = UDim2.fromOffset(if size.X < 700 then 100 else 150, 28)
		money.TextSize = if phone then 15 elseif gamepad then 22 else 18
		money.Text = amount
		local ok, active = pcall(function()
			return StarterGui:GetCore("ChatActive")
		end)
		log.Visible = not (ok and active == true)
	end
	Chat.MessageReceived:Connect(Overlay.receive)
	require(Shared.Net).event("Notify").OnClientEvent:Connect(function(message: any)
		Overlay.notice(message)
	end)
	ClientSettings.Changed:Connect(refresh)
	task.spawn(function()
		while gui.Parent do
			refresh()
			task.wait(0.2)
		end
	end)
end

return Overlay
