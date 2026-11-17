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
local Controls = require(script.Parent.Controls)
local Overlay = {}
local started = false
local entries: { { text: string, color: Color3, rows: number } } = {}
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

local function append(text: string, kind: string)
	if text == "" or not text:match("%S") then
		return
	end
	table.insert(entries, {
		text = text:gsub("[\r\n]", " "),
		color = if kind == "notice" then yellow elseif kind == "public" then white else green,
		rows = if kind == "notice" then 2 else 1,
	})
	if #entries > 7 then
		table.remove(entries, 1)
	end
end

-- CrossChatのサーバーフィルター済み本文と運営のお知らせも同じ受信順へ入れる。
function Overlay.add(text: string, kind: string)
	append(text, kind)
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
	for i = 1, 7 do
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
	local open = Ui.button(gui, "💬", function()
		pcall(function()
			StarterGui:SetCore("ChatActive", true)
		end)
	end, { Name = "OpenNativeChat", AnchorPoint = Vector2.new(1, 1), Size = UDim2.fromOffset(48, 48), TextSize = 22 })
	Ui.corner(open, 24)
	local money = Ui.text(gui, "", {
		Name = "ChatMoney",
		AnchorPoint = Vector2.new(0, 1),
		Size = UDim2.fromOffset(124, 48),
		Active = false,
		Selectable = false,
		RichText = false,
		BackgroundTransparency = 1,
		TextColor3 = Ui.Theme.good,
		TextStrokeTransparency = 0.35,
		TextScaled = true,
		TextWrapped = false,
		TextSize = 18,
	})
	amountLabel = money
	local lastNotice = ""
	refresh = function()
		open.Text = Locale.t("chat.open")
		open.TextSize = if Ui.isGamepad() then 22 else 16
		local lobby = workspace:FindFirstChild("Lobby") ~= nil and Players.LocalPlayer:GetAttribute("StudioBattle") ~= true
		local phone = Ui.isTouch()
		local size = Ui.viewportSize(workspace.CurrentCamera)
		-- 大画面は25pxの文字を28pxの行へ。7行でも既存の味方一覧（Y=274）に重ならない。
		local lineHeight = if phone then 22 else 28
		local y = if lobby then 44 else 72
		local mission = Ui.playerGui():FindFirstChild("MissionGuide", true) :: TextLabel?
		if lobby and mission then
			y = math.max(y, mission.Position.Y.Offset + mission.Size.Y.Offset + 8)
		end
		local width = math.min(if phone then 340 else 580, size.X - (if phone then 190 else 250))
		log.Position = UDim2.fromOffset(12, y)
		log.Size = UDim2.fromOffset(width, 7 * lineHeight)
		local language = Locale.language()
		local custom = ReplicatedStorage:GetAttribute(if language == "ja" then "OperationsNoticeJa" else "OperationsNoticeEn")
		local notice = if lobby then (if typeof(custom) == "string" then custom else Config.OperationsNotice[language]) else ""
		if notice ~= lastNotice then
			lastNotice = notice
			if notice and notice:match("%S") then
				append(Locale.t("lobby.operationsNotice", { message = notice }), "notice")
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
			label.TextSize = if phone then 15 elseif Ui.isGamepad() then 25 else 20
			label.TextWrapped = rows > 1
			label.Visible = true
			nextY += lineHeight * rows
			index += 1
		end
		local first, usedRows = #entries + 1, 0
		for i = #entries, 1, -1 do
			if usedRows + entries[i].rows > 7 then
				break
			end
			usedRows += entries[i].rows
			first = i
		end
		for i = first, #entries do
			line(entries[i].text, entries[i].color, entries[i].rows)
		end

		local x = -(Controls.touchClusterWidth() + Config.Presentation.BattleUi.QuickChatGap)
		local bottom = if phone then -66 else -68
		if lobby then
			local bar = Ui.playerGui():FindFirstChild("LobbyBar", true) :: Frame?
			bottom = -math.max(130, if bar then bar.Size.Y.Offset + 24 else 130)
		end
		open.Position = UDim2.new(1, x, 1, bottom)
		money.Position = UDim2.new(1, x + 8, 1, bottom)
		money.Text = amount
		local ok, active = pcall(function()
			return StarterGui:GetCore("ChatActive")
		end)
		log.Visible = not (ok and active == true)
	end
	Chat.MessageReceived:Connect(Overlay.receive)
	require(Shared.Net).event("Notify").OnClientEvent:Connect(function(message: any)
		local text = if typeof(message) == "table" and typeof(message.key) == "string"
			then Locale.t(message.key, message.args)
			elseif typeof(message) == "string" then Locale.t(message)
			else ""
		Overlay.add(text, "notice")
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
