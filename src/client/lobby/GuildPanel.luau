--!strict
-- ギルド受付（設計書 4.7、11.1b）：
-- 3つまで所属可能、選択中のギルド切り替え、加入募集掲示板、ギルド作成・コード申請・脱退、
-- 役職（マスター・サブマスター）、ギルドマーク編集、お知らせ、解散・改名。

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Progression = require(Shared.Progression)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))

local State = require(script.Parent.State)

local GuildPanel = {}

local T = Ui.Theme
local L = Locale.t

local GUILD_SYMBOLS: { [number]: string } = {}
for id, definition in Progression.MarkSymbols do
	GUILD_SYMBOLS[id] = definition.icon
end
local function symbolName(id: number): string
	local key = "guild.symbol." .. tostring(id)
	return if id <= 16 then L(key) else L("guild.symbolExtra", { n = id })
end

local currentTab: "myGuilds" | "board" | "joinCreate" | "create" = "myGuilds"
local selectedGuildIndex: number = 1
local expandedMembers: { [string]: boolean } = {}

local function textBox(parent: Instance, placeholder: string, order: number): TextBox
	local b = Instance.new("TextBox")
	b.PlaceholderText = placeholder
	b.Text = ""
	b.ClearTextOnFocus = false
	b.Font = T.font
	b.TextSize = 16
	b.TextColor3 = T.text
	b.PlaceholderColor3 = T.subtext
	b.BackgroundColor3 = T.panel2
	b.Size = UDim2.new(1, 0, 0, 40)
	b.LayoutOrder = order
	b.Parent = parent
	Ui.corner(b, 8)
	Ui.padding(b, 6)
	return b
end

local function smallButton(parent: Instance, text: string, color: Color3, onClick: () -> ())
	Ui.button(parent, text, onClick, { Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = color, TextSize = 16, TextWrapped = true })
end

local function section(parent: Instance, text: string, order: number)
	Ui.text(parent, text, { Font = T.bold, TextColor3 = T.accent, LayoutOrder = order })
end

local function renderMember(list: Instance, g: { [string]: any }, m: { [string]: any }, order: number)
	local myId = Players.LocalPlayer.UserId
	local myRole = g.myRole
	local leader = myRole == "master" or myRole == "sub"
	local box = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T.panel, LayoutOrder = order })
	Ui.corner(box, 6)
	Ui.padding(box, 6)
	Ui.list(box, 4)

	local manageable = m.userId ~= myId
		and leader
		and (
			(m.role == "master" and myRole == "sub" and g.canPromote)
			or (m.role ~= "master" and (myRole == "master" or m.role == "member" or m.role == "recruiter"))
		)
	local public = m.publicProfile or {}
	local online = public.online == true or Players:GetPlayerByUserId(m.userId) ~= nil
	local elapsed = math.max(0, State.serverNow() - (public.lastSeenAt or 0))
	local when = if not public.lastSeenAt or public.lastSeenAt <= 0
		then L("guild.seenUnknown")
		elseif elapsed >= 30 * 86400 then L("guild.seenLong")
		elseif elapsed >= 86400 then L("guild.seenDays", { n = math.floor(elapsed / 86400) })
		elseif elapsed >= 3600 then L("guild.seenHours", { n = math.floor(elapsed / 3600) })
		else L("guild.seenMinutes", { n = math.floor(elapsed / 60) })
	local titleRow = Ui.frame(box, { Name = "GuildMemberHeader", Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = 1 })
	local reserve = if manageable then 68 else 0
	Ui.text(titleRow, `{m.name}  {L("guild.role." .. m.role)}`, {
		Name = "GuildMemberName",
		Size = UDim2.new(0.52, -reserve / 2 - 4, 1, 0),
		TextSize = 13,
		Font = T.bold,
		TextWrapped = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local status = Ui.text(titleRow, if online then L("guild.memberOnline") else L("guild.memberOfflineSince", { when = when }), {
		Name = "GuildMemberStatus",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -reserve - 4, 0, 0),
		Size = UDim2.new(0.48, -reserve / 2 - 4, 1, 0),
		TextSize = 12,
		TextScaled = true,
		TextWrapped = false,
		TextColor3 = if online then T.good else T.subtext,
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	local limit = Instance.new("UITextSizeConstraint")
	limit.MinTextSize, limit.MaxTextSize, limit.Parent = 8, 12, status
	if type(public.message) == "string" and public.message ~= "" then
		local preview = Ui.button(box, public.message, function()
			local screen = box:FindFirstAncestorOfClass("ScreenGui") :: ScreenGui
			local _, body = Ui.panel(screen, L("profile.messageTitle"))
			Ui.text(body, m.name .. "\n\n" .. public.message, { Size = UDim2.fromScale(1, 1), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top })
		end, {
			Name = "GuildMemberMessage",
			Size = UDim2.new(1, 0, 0, 28),
			LayoutOrder = 2,
			TextSize = 12,
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextWrapped = false,
		})
		preview:SetAttribute("FullText", public.message)
	end
	if not manageable then
		return
	end
	local memberKey = g.id .. ":" .. tostring(m.userId)
	local toggle: TextButton? = nil
	local row: Frame
	toggle = Ui.button(titleRow, L(if expandedMembers[memberKey] then "guild.actionsClose" else "guild.actionsOpen"), function()
		local opened = not expandedMembers[memberKey]
		expandedMembers[memberKey] = opened
		row.Visible = opened
		if toggle then
			toggle.Text = L(if opened then "guild.actionsClose" else "guild.actionsOpen")
		end
	end, {
		Name = "GuildMemberToggle_" .. tostring(m.userId),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(64, 44),
		TextSize = 12,
	})
	row = Ui.frame(box, {
		Visible = expandedMembers[memberKey] == true,
		Name = "GuildMemberActions",
		LayoutOrder = 3,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	})
	Ui.list(row, 6)
	local function act(payload: { [string]: any })
		payload.userId = m.userId
		payload.guildId = g.id
		State.request("manageMember", payload)
	end
	if m.role == "master" then
		if myRole == "sub" and g.canPromote then
			smallButton(row, L("guild.promoteMaster"), T.good, function()
				act({ action = "promote" })
			end)
		end
		return
	end
	if m.role == "member" or m.role == "recruiter" then
		smallButton(row, L(if m.approve then "guild.approvalRemove" else "guild.approvalGive"), T.accent2, function()
			act({ action = "perm", perm = "approve", value = not m.approve })
		end)
	end
	if myRole == "master" then
		if m.role == "member" or m.role == "recruiter" then
			smallButton(row, L("guild.makeSub"), T.accent2, function()
				act({ action = "sub" })
			end)
		elseif m.role == "sub" then
			smallButton(row, L("guild.removeSub"), T.panel2, function()
				act({ action = "unsub" })
			end)
		end
		-- マスターを譲る・外すは自分では戻せないので、名前を出して確かめる
		smallButton(row, L("guild.transfer"), T.accent, function()
			Ui.confirm({ key = "guild.transferAsk", args = { name = m.name } }, "guild.transferYes", "common.cancel", function()
				act({ action = "transfer" })
			end)
		end)
	end
	if myRole == "master" or (myRole == "sub" and (m.role == "member" or m.role == "recruiter")) then
		smallButton(row, L("guild.kick"), T.bad, function()
			Ui.confirm({ key = "guild.kickAsk", args = { name = m.name } }, "guild.kickYes", "common.cancel", function()
				act({ action = "kick" })
			end)
		end)
	end
end

local function renderGuildDetail(list: Instance, g: { [string]: any }, nextOrder: () -> number, profile: any)
	local leader = g.myRole == "master" or g.myRole == "sub"
	local isMain = g.id == profile.guildId

	local head = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 68), BackgroundColor3 = Ui.rgb(g.color), LayoutOrder = nextOrder() })
	Ui.corner(head, 8)
	local markInfo = g.mark or { symbol = 1, bg = 1, color = g.colorIndex or 1 }
	local markIcon = GUILD_SYMBOLS[markInfo.symbol] or "🛡️"
	Ui.text(head, `{markIcon} {g.name}`, {
		Position = UDim2.new(0, 12, 0, 4),
		Size = UDim2.new(1, -140, 0, 32),
		TextSize = 22,
		TextScaled = true,
		TextWrapped = false,
		Font = Enum.Font.GothamBlack,
		TextStrokeTransparency = 0.3,
	})
	Ui.text(head, `({L("guild.role." .. g.myRole)})`, {
		Position = UDim2.new(0, 12, 0, 38),
		Size = UDim2.new(1, -140, 0, 22),
		TextStrokeTransparency = 0.4,
		Font = T.bold,
	})

	if isMain then
		local badge = Ui.frame(head, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.new(0, 110, 0, 34),
			BackgroundColor3 = T.good,
		})
		Ui.corner(badge, 6)
		Ui.text(
			badge,
			`★ {L("guild.selected")}`,
			{ Size = UDim2.new(1, 0, 1, 0), Font = T.bold, TextSize = 13, TextScaled = true, TextWrapped = false, TextColor3 = Color3.new(0, 0, 0) }
		)
	else
		Ui.button(head, L("guild.switch"), function()
			State.request("switchGuild", g.id)
		end, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.new(0, 110, 0, 34),
			BackgroundColor3 = T.accent,
			TextColor3 = Color3.new(0, 0, 0),
			TextSize = 13,
		})
	end

	-- お知らせ（設計書 11.5 D-5）
	if g.notice or leader then
		section(list, L("guild.noticeTitle"), nextOrder())
		if g.notice then
			local box = Ui.frame(list, {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundColor3 = T.panel2,
				LayoutOrder = nextOrder(),
			})
			Ui.corner(box, 6)
			Ui.padding(box, 8)
			Ui.text(box, g.notice, {
				Name = "NoticeText",
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextSize = 15,
			})
		end
		if leader then
			local noticeBox = textBox(list, L("guild.noticePlaceholder", { max = Config.Guild.NoticeMax }), nextOrder())
			noticeBox.Name = "NoticeBox"
			noticeBox:SetAttribute("Initial", noticeBox.Text)
			noticeBox.Text = g.notice or ""
			Ui.button(list, L("guild.noticeSave"), function()
				State.request("setGuildNotice", { text = noticeBox.Text, guildId = g.id })
			end, { Name = "NoticeSave", BackgroundColor3 = T.accent2, LayoutOrder = nextOrder() })
		end
	end

	Ui.text(
		list,
		L("guild.code", { code = g.id }),
		{ Font = T.bold, TextColor3 = T.accent, LayoutOrder = nextOrder(), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }
	)
	Ui.text(list, L("guild.memberCount", { n = g.memberCount, cap = g.memberCap }), { LayoutOrder = nextOrder() })
	local s = g.stats or {}
	Ui.text(list, L("guild.stats", { matches = s.matches or 0, wins = s.wins or 0, captures = s.captures or 0, points = s.points or 0 }), {
		LayoutOrder = nextOrder(),
		TextSize = 14,
		TextColor3 = T.subtext,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})

	-- 部屋の参加範囲（マスター・サブマスター）
	section(list, L("guild.scopeTitle"), nextOrder())
	local scopeRow = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, LayoutOrder = nextOrder() })
	Ui.list(scopeRow, 8, true)
	for _, scope in { "open", "members" } do
		local selected = g.scope == scope
		Ui.button(scopeRow, L("guild.scope." .. scope), function()
			if leader then
				State.request("setGuildScope", { scope = scope, guildId = g.id })
			end
		end, {
			Size = UDim2.new(0.48, 0, 1, 0),
			BackgroundColor3 = if selected then T.accent else T.panel2,
			TextColor3 = if selected then Color3.new(0, 0, 0) else T.text,
			AutoButtonColor = leader,
		})
	end
	if not leader then
		Ui.text(list, L("guild.leaderOnly"), { TextSize = 12, TextColor3 = T.subtext, LayoutOrder = nextOrder() })
	end

	-- 加入申請（加入を認める人）
	if g.canApprove and #(g.pending or {}) > 0 then
		section(list, L("guild.requests", { n = #g.pending }), nextOrder())
		for _, req in g.pending do
			local row = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 92), BackgroundColor3 = T.panel, LayoutOrder = nextOrder() })
			Ui.corner(row, 6)
			Ui.text(
				row,
				L("guild.applicationMessage", { name = req.name, text = req.message or "" }),
				{ Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(1, -20, 0, 38), Font = T.bold, TextSize = 13, TextTruncate = Enum.TextTruncate.AtEnd }
			)
			Ui.button(row, L("guild.approve"), function()
				State.request("decideRequest", { userId = req.userId, accept = true, guildId = g.id })
			end, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(0.5, -4, 0, 65), Size = UDim2.new(0.5, -12, 0, 44), BackgroundColor3 = T.good })
			Ui.button(row, L("guild.reject"), function()
				State.request("decideRequest", { userId = req.userId, accept = false, guildId = g.id })
			end, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0, 65), Size = UDim2.new(0.5, -12, 0, 44), BackgroundColor3 = T.bad })
		end
	end

	-- Recruitment copy never reuses private member announcements.
	if leader then
		section(list, L("guild.recruitTitle"), nextOrder())
		local recruitment = textBox(list, L("guild.recruitPlaceholder"), nextOrder())
		recruitment.Name = "RecruitmentMessageBox"
		recruitment.Text = g.recruitMessage or ""
		recruitment:SetAttribute("Initial", recruitment.Text)
		for _, published in { true, false } do
			Ui.button(list, L(if published then "guild.recruitOn" else "guild.recruitOff"), function()
				State.request("setGuildRecruitment", { guildId = g.id, published = published, text = recruitment.Text })
			end, {
				Name = if published then "RecruitmentPublish" else "RecruitmentHide",
				BackgroundColor3 = if g.recruitPublished == published then T.accent2 else T.panel,
				LayoutOrder = nextOrder(),
			})
		end
	end
	section(list, L("guild.chatBoard"), nextOrder())
	for _, post in g.discussion or {} do
		Ui.text(list, `{post.name}: {post.text}`, {
			Name = "GuildDiscussionPost",
			LayoutOrder = nextOrder(),
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextSize = 16,
		})
	end
	local discussion = textBox(list, L("guild.discussionPlaceholder"), nextOrder())
	discussion.Name = "GuildDiscussionBox"
	Ui.button(list, L("guild.postMessage"), function()
		local r = State.request("postGuildDiscussion", { guildId = g.id, text = discussion.Text })
		if r.ok then
			discussion.Text = ""
		end
	end, { Name = "GuildDiscussionSend", LayoutOrder = nextOrder(), BackgroundColor3 = T.accent2 })

	-- メンバー一覧
	section(list, L("guild.members"), nextOrder())
	local memberList = {}
	for _, m in g.members or {} do
		table.insert(memberList, m)
	end
	local roleOrder = { master = 1, sub = 2, recruiter = 3, member = 4 }
	table.sort(memberList, function(a, b)
		local aRole = roleOrder[a.role] or 3
		local bRole = roleOrder[b.role] or 3
		if aRole ~= bRole then
			return aRole < bRole
		end
		local aOnline = if Players:GetPlayerByUserId(a.userId) then 1 else 2
		local bOnline = if Players:GetPlayerByUserId(b.userId) then 1 else 2
		if aOnline ~= bOnline then
			return aOnline < bOnline
		end
		return a.name < b.name
	end)
	for _, m in memberList do
		renderMember(list, g, m, nextOrder())
	end

	local colorGrid: Frame? = nil
	-- ギルドの色（独自画像の使用中は固定）
	if leader and not markInfo.image then
		section(list, L("guild.colorTitle"), nextOrder())
		local grid =
			Ui.frame(list, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = nextOrder() })
		colorGrid = grid
		local layout = Instance.new("UIGridLayout")
		layout.CellSize = UDim2.new(0, 64, 0, 40)
		layout.CellPadding = UDim2.new(0, 6, 0, 6)
		layout.Parent = grid
		task.spawn(function()
			local r = State.request("guildColors", { guildId = g.id })
			if not r.ok then
				return
			end
			for _, c in r.colors do
				Ui.button(grid, if c.index == g.colorIndex then "●" else "", function()
					State.request("setGuildColor", { color = c.index, guildId = g.id })
				end, {
					BackgroundColor3 = Ui.rgb(c.rgb),
					BackgroundTransparency = if c.available then 0 else 0.6,
					TextStrokeTransparency = 0.3,
				})
			end
		end)
	end

	-- ギルドマークの編集（マスターだけ）
	if g.myRole == "master" then
		section(list, L("guild.markTitle"), nextOrder())
		local currentMark = g.mark or { symbol = 1, bg = 1, color = g.colorIndex or 1 }
		local selectedSymbol = Progression.canonicalSymbol(currentMark.symbol)
		local selectedBg = currentMark.bg
		local colorDef = Progression.FlagColors[g.colorIndex or 1]
		local gColor = if colorDef then Ui.rgb(colorDef.rgb) else T.accent

		-- ライブエンブレムプレビューフレーム（C-72）
		local markPreviewFrame = Ui.frame(list, {
			Size = UDim2.new(1, 0, 0, 64),
			BackgroundColor3 = T.panel,
			LayoutOrder = nextOrder(),
		})
		markPreviewFrame.Name = "MarkPreviewFrame"
		Ui.corner(markPreviewFrame, 8)
		Ui.stroke(markPreviewFrame, T.accent, 1.2)
		Ui.padding(markPreviewFrame, 8)

		-- 左側：大きな紋章エンブレムプレート
		local emblemPlate = Ui.frame(markPreviewFrame, {
			Size = UDim2.new(0, 48, 0, 48),
			BackgroundColor3 = gColor,
		})
		emblemPlate.Name = "EmblemPlate"
		Ui.corner(emblemPlate, 8)
		local emblemStroke = Ui.stroke(emblemPlate, Color3.fromRGB(255, 230, 140), 1.5)
		emblemStroke.Transparency = 0.2

		local emblemIcon = Ui.text(emblemPlate, GUILD_SYMBOLS[selectedSymbol] or "🛡️", {
			Size = UDim2.fromScale(1, 1),
			TextSize = 28,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Center,
		})
		emblemIcon.Name = "EmblemIcon"
		require(Shared.GuildMarkVisual).apply(emblemIcon, selectedSymbol)

		-- 右側：ギルド名と選択中図柄の詳細表示
		local previewInfo = Ui.frame(markPreviewFrame, {
			Position = UDim2.fromOffset(56, 0),
			Size = UDim2.new(1, -56, 1, 0),
			BackgroundTransparency = 1,
		})
		Ui.list(previewInfo, 3)

		local guildNameLabel = Ui.text(previewInfo, g.name, {
			Font = T.bold,
			TextSize = 15,
			TextColor3 = T.text,
		})
		guildNameLabel.Name = "GuildNameLabel"

		local markName = symbolName(selectedSymbol)
		local markDesc = Ui.text(previewInfo, L("guild.markDesc", { icon = GUILD_SYMBOLS[selectedSymbol] or "🛡️", name = markName }), {
			Font = T.font,
			TextSize = 13,
			TextColor3 = T.accent,
		})
		markDesc.Name = "MarkDesc"

		local symGrid = Ui.frame(list, {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			LayoutOrder = nextOrder(),
		})
		local symLayout = Instance.new("UIGridLayout")
		symLayout.CellSize = UDim2.new(0, 44, 0, 36)
		symLayout.CellPadding = UDim2.new(0, 4, 0, 4)
		-- 11/10：既定の名前順だと「1, 10, 100, 101…」に並んでいた（実機A）。番号順にする
		symLayout.SortOrder = Enum.SortOrder.LayoutOrder
		symLayout.Parent = symGrid

		local symbolButtons: { [number]: TextButton } = {}
		local symbolStrokes: { [number]: UIStroke } = {}

		local customImageActive = currentMark.image ~= nil
		local function updateSelection(idx: number)
			if customImageActive then
				return
			end
			selectedSymbol = idx
			local char = GUILD_SYMBOLS[idx] or "🛡️"
			emblemIcon.Text = char
			require(Shared.GuildMarkVisual).apply(emblemIcon, idx)
			local name = symbolName(idx)
			markDesc.Text = L("guild.markDesc", { icon = char, name = name })
			for symId, btn in symbolButtons do
				local isSel = symId == selectedSymbol
				btn.BackgroundColor3 = if isSel then T.accent else T.panel
				btn.TextColor3 = if isSel then T.bg else T.text
				local strk = symbolStrokes[symId]
				if strk then
					strk.Transparency = if isSel then 0 else 0.8
				end
			end
		end

		for i = 1, Config.Guild.MarkSymbols do
			local symChar = GUILD_SYMBOLS[i] or "🛡️"
			-- 図柄はすべて最初から選べる（ギルドレベルは撤去。#107）
			local isSelected = selectedSymbol == i
			local btn = Ui.button(symGrid, symChar, function()
				updateSelection(i)
			end, {
				BackgroundColor3 = if isSelected then T.accent else T.panel,
				TextColor3 = if isSelected then T.bg else T.text,
				BackgroundTransparency = 0,
				TextSize = 18,
			})
			btn.Name = `SymbolBtn_{i}`
			btn.LayoutOrder = i
			require(Shared.GuildMarkVisual).apply(btn, i)
			local strk = Ui.stroke(btn, T.accent, 1.5)
			strk.Transparency = if isSelected then 0 else 0.8
			symbolButtons[i] = btn
			symbolStrokes[i] = strk
		end
		-- 自分の画像（Roblox に登録したデカールの番号）をマークにする（設計書 4.7・#108）。読み込めないときは図柄が見える
		Ui.text(list, L("guild.markImageLabel"), {
			TextSize = 12,
			TextColor3 = T.subtext,
			TextWrapped = true,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			LayoutOrder = nextOrder(),
		})
		Ui.text(list, L("guild.customImageOnly"), { LayoutOrder = nextOrder(), TextSize = 13, Size = UDim2.new(1, 0, 0, 48), TextWrapped = true })
		local imageBox = textBox(list, L("guild.markImagePlaceholder"), nextOrder())
		imageBox.Name = "MarkImageBox"
		imageBox.Text = if currentMark.image then tostring(currentMark.image) else ""
		imageBox:SetAttribute("Initial", imageBox.Text)
		local emblemImage = Instance.new("ImageLabel")
		emblemImage.Name = "EmblemImage"
		emblemImage.BackgroundTransparency = 1
		emblemImage.Size = UDim2.fromScale(1, 1)
		emblemImage.ZIndex = emblemIcon.ZIndex + 1
		emblemImage.Parent = emblemPlate
		local function showImage(text: string)
			local id = tonumber(text)
			customImageActive = id ~= nil and id >= 1
			if colorGrid then
				colorGrid.Visible = not customImageActive
			end
			for _, button in symbolButtons do
				button.Active, button.Selectable, button.AutoButtonColor = not customImageActive, not customImageActive, not customImageActive
				button.BackgroundTransparency = if customImageActive then 0.7 else 0
			end
			emblemIcon.Visible = not customImageActive
			emblemImage.Image = if id and id >= 1 and id == math.floor(id) then `rbxthumb://type=Asset&id={id}&w=150&h=150` else ""
		end
		showImage(imageBox.Text)
		imageBox:GetPropertyChangedSignal("Text"):Connect(function()
			showImage(imageBox.Text)
		end)
		Ui.button(list, L("guild.markSave"), function()
			local text = string.gsub(imageBox.Text, "%s", "")
			-- 空なら画像なし。数字でなければ -1 を送り、サーバーの「数字で入れてください」を出す
			local image: number? = if text == "" then nil else (tonumber(text) or -1)
			State.request("setGuildMark", { symbol = selectedSymbol, bg = selectedBg, color = g.colorIndex, image = image, guildId = g.id })
		end, { Name = "SaveMarkButton", BackgroundColor3 = T.accent, LayoutOrder = nextOrder() })
	end

	-- 改名・解散（マスターだけ）
	if g.myRole == "master" then
		section(list, L("guild.manageTitle"), nextOrder())
		local nameBox = textBox(list, L("guild.namePlaceholder", { min = Config.Guild.NameMin, max = Config.Guild.NameMax }), nextOrder())
		nameBox.Name = "RenameBox"
		local serverNow = State.serverNow()
		local ready = g.renameReadyAt or 0
		Ui.button(list, L("guild.rename"), function()
			State.request("renameGuild", { name = nameBox.Text, guildId = g.id })
		end, { Name = "RenameButton", BackgroundColor3 = T.accent2, LayoutOrder = nextOrder() })
		Ui.text(
			list,
			if ready > serverNow
				then L("guild.renameReady", { date = os.date("%Y-%m-%d %H:%M", ready) })
				else L("guild.renameNote", { days = Config.Guild.RenameCooldownDays }),
			{ TextSize = 12, TextColor3 = T.subtext, LayoutOrder = nextOrder() }
		)
		-- 解散は取り返しがつかないので、ギルド名を出して「本当によろしいですか？」と確かめる（設計書 #94）
		Ui.button(list, L("guild.dissolve"), function()
			Ui.confirm({ key = "guild.dissolveConfirm", args = { name = g.name } }, "guild.dissolveYes", "common.cancel", function()
				State.request("dissolveGuild", g.id)
			end)
		end, { Name = "DissolveButton", BackgroundColor3 = T.bad, LayoutOrder = nextOrder() })
		Ui.text(list, L("guild.dissolveNote"), { TextSize = 12, TextColor3 = T.subtext, LayoutOrder = nextOrder() })
	end

	-- 同盟（設計書 4.7・#92）：相手のギルド、依頼を送る・届いた依頼に答える、抜ける・解消する
	do
		section(list, L("alliance.title"), nextOrder())
		local allies = g.allies or {}
		local allianceLeader = g.myRole == "master" or g.myRole == "sub"
		if #allies > 0 then
			local names = { g.name }
			for _, a in allies do
				table.insert(names, a.name)
			end
			Ui.text(list, L("alliance.members", { list = table.concat(names, " / ") }), {
				Name = "AllianceMembers",
				Font = T.bold,
				TextWrapped = true,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				LayoutOrder = nextOrder(),
			})
		else
			Ui.text(list, L("alliance.none"), { TextColor3 = T.subtext, LayoutOrder = nextOrder() })
		end
		Ui.text(list, L("alliance.note"), {
			TextSize = 12,
			TextColor3 = T.subtext,
			TextWrapped = true,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			LayoutOrder = nextOrder(),
		})
		if allianceLeader then
			-- 届いている依頼
			local invites = g.allianceInvites or {}
			if #invites > 0 and #allies == 0 then
				Ui.text(list, L("alliance.invites"), { Font = T.bold, TextColor3 = T.accent, LayoutOrder = nextOrder() })
				for _, inv in invites do
					local row = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 76), BackgroundColor3 = T.panel, LayoutOrder = nextOrder() })
					row.Name = "AllianceInvite"
					Ui.corner(row, 6)
					Ui.text(row, L("alliance.inviteFrom", { name = inv.name }), {
						Position = UDim2.new(0, 10, 0, 0),
						Size = UDim2.new(1, -200, 1, 0),
						TextTruncate = Enum.TextTruncate.AtEnd,
					})
					Ui.button(row, L("alliance.accept"), function()
						Ui.confirm({ key = "alliance.acceptAsk", args = { name = inv.name } }, "alliance.accept", "common.cancel", function()
							State.request("allianceAccept", { guildId = g.id, from = inv.id })
						end)
					end, {
						Name = "AllianceAccept",
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.new(1, -96, 0.5, 0),
						Size = UDim2.new(0, 88, 0, 30),
						BackgroundColor3 = T.good,
						TextSize = 13,
					})
					Ui.button(row, L("alliance.decline"), function()
						State.request("allianceDecline", { guildId = g.id, from = inv.id })
					end, {
						Name = "AllianceDecline",
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.new(1, -4, 0.5, 0),
						Size = UDim2.new(0, 88, 0, 30),
						BackgroundColor3 = T.panel2,
						TextSize = 13,
					})
				end
			end
			-- 依頼を送る（3ギルドまで）
			if #allies < 2 then
				local codeInput = textBox(list, L("alliance.invitePlaceholder"), nextOrder())
				codeInput.Name = "AllianceCodeBox"
				Ui.button(list, L("alliance.invite"), function()
					State.request("allianceInvite", { guildId = g.id, target = codeInput.Text })
				end, { Name = "AllianceInviteButton", BackgroundColor3 = T.accent2, LayoutOrder = nextOrder() })
			end
			-- 抜ける・解消する
			if #allies > 0 then
				Ui.button(list, L("alliance.leave"), function()
					Ui.confirm("alliance.leaveAsk", "alliance.leave", "common.cancel", function()
						State.request("allianceLeave", { guildId = g.id })
					end)
				end, { Name = "AllianceLeaveButton", BackgroundColor3 = T.bad, LayoutOrder = nextOrder() })
				for _, ally in allies do
					Ui.button(list, L("alliance.kick", { name = ally.name }), function()
						Ui.confirm({ key = "alliance.kickAsk", args = { name = ally.name } }, "alliance.kickConfirm", "common.cancel", function()
							State.request("allianceKick", { guildId = g.id, target = ally.id })
						end)
					end, { Name = "AllianceKick_" .. ally.id, BackgroundColor3 = T.bad, LayoutOrder = nextOrder() })
				end
			end
		end
	end

	-- ギルド脱退ボタン（どのギルドを抜けるか名前を出して確かめる。また入るには申請が要る）
	Ui.button(list, L("guild.leave"), function()
		Ui.confirm({ key = "guild.leaveAsk", args = { name = g.name } }, "guild.leaveYes", "common.cancel", function()
			State.request("leaveGuild", g.id)
		end)
	end, { Name = "LeaveButton", BackgroundColor3 = T.bad, LayoutOrder = 1000 })
end

local function renderBoard(list: Instance, nextOrder: () -> number, profile: any)
	section(list, L("guild.boardTitle"), nextOrder())

	local searchBar = Ui.frame(list, {
		Size = UDim2.new(1, 0, 0, if Ui.isGamepad() then 44 else 36),
		BackgroundColor3 = T.panel,
		LayoutOrder = nextOrder(),
	})
	Ui.corner(searchBar, 6)

	local searchInput = Instance.new("TextBox")
	searchInput.Name = "GuildSearchInput"
	searchInput.Size = UDim2.new(1, if Ui.isGamepad() then -330 else -200, 1, 0)
	searchInput.Position = UDim2.new(0, 8, 0, 0)
	searchInput.BackgroundTransparency = 1
	searchInput.TextColor3 = T.text
	searchInput.PlaceholderColor3 = T.subtext
	searchInput.PlaceholderText = L("guild.searchPlaceholder")
	searchInput.Text = ""
	searchInput.TextSize = 13
	searchInput.Font = T.font
	searchInput.TextXAlignment = Enum.TextXAlignment.Left
	searchInput.ClearTextOnFocus = false
	searchInput.Parent = searchBar

	local cardsContainer = Ui.frame(list, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(),
	})
	local cardsLayout = Instance.new("UIListLayout")
	cardsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	cardsLayout.Padding = UDim.new(0, 6)
	cardsLayout.Parent = cardsContainer

	local cardOrder = 0
	local function nextCardOrder()
		cardOrder += 1
		return cardOrder
	end

	local currentQuery = ""
	local function loadBoard(query: string?)
		if not cardsContainer.Parent then
			return -- 申請の返事を待っている間に窓が閉じられた
		end
		Ui.clear(cardsContainer)
		cardOrder = 0

		local curProfile = State.getProfile()
		local myGids: { string } = curProfile.guildIds or profile.guildIds or {}
		local myPendings: { string } = curProfile.pendingGuilds or profile.pendingGuilds or {}
		local isFull = (#myGids + #myPendings) >= Config.Guild.MaxGuildsPerPlayer

		local loadingLabel = Ui.text(cardsContainer, L("common.loading"), { LayoutOrder = nextCardOrder(), TextSize = 14, TextColor3 = T.subtext })

		task.spawn(function()
			local res = State.request("getRecruitmentBoard", { query = query or "", limit = 30 })
			if loadingLabel.Parent then
				loadingLabel:Destroy()
			end
			if not res.ok or not res.board or #res.board == 0 then
				Ui.text(cardsContainer, L("guild.boardEmpty"), { LayoutOrder = nextCardOrder(), TextSize = 14, TextColor3 = T.subtext })
				return
			end
			for _, e in res.board do
				local card = Ui.frame(cardsContainer, {
					Size = UDim2.new(1, 0, 0, 74),
					BackgroundColor3 = T.panel,
					LayoutOrder = nextCardOrder(),
				})
				Ui.corner(card, 8)
				Ui.padding(card, 8)

				local markInfo = e.mark or { symbol = 1, bg = 1, color = 1 }
				local symChar = GUILD_SYMBOLS[markInfo.symbol] or "🛡️"

				Ui.text(card, `{symChar} {e.name}`, {
					Position = UDim2.new(0, 0, 0, 0),
					Size = UDim2.new(1, -120, 0, 24),
					Font = T.bold,
					TextSize = 16,
				})
				Ui.text(card, `{L("guild.memberCount", { n = e.memberCount, cap = e.memberCap })}  |  {L("guild.cardCode", { code = e.id })}`, {
					Position = UDim2.new(0, 0, 0, 26),
					Size = UDim2.new(1, -120, 0, 18),
					TextSize = 12,
					TextColor3 = T.subtext,
				})
				if e.notice and e.notice ~= "" then
					Ui.text(card, e.notice, {
						Position = UDim2.new(0, 0, 0, 44),
						Size = UDim2.new(1, -120, 0, 18),
						TextSize = 12,
						TextColor3 = T.accent2,
					})
				end

				local isMember = table.find(myGids, e.id) ~= nil
				local isPending = table.find(myPendings, e.id) ~= nil

				if isMember then
					local btn = Ui.frame(card, {
						Name = "MemberBadge",
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.new(1, 0, 0.5, 0),
						Size = UDim2.new(0, 100, 0, 36),
						BackgroundColor3 = T.panel2,
					})
					Ui.corner(btn, 6)
					Ui.stroke(btn, T.accent, 1)
					Ui.text(btn, L("guild.memberBadge"), { Size = UDim2.new(1, 0, 1, 0), TextSize = 12, TextColor3 = T.accent, Font = T.bold })
				elseif isPending then
					local btn = Ui.button(card, L("guild.cancelJoin"), function()
						local r = State.request("cancelRequest", e.id)
						if r.ok then
							loadBoard(currentQuery)
						end
					end, {
						Name = "CancelJoinBtn",
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.new(1, 0, 0.5, 0),
						Size = UDim2.new(0, 100, 0, 36),
						BackgroundColor3 = Color3.fromRGB(60, 40, 50),
						TextColor3 = Color3.fromRGB(255, 140, 140),
						Font = T.bold,
						TextSize = 12,
					})
					Ui.corner(btn, 6)
					Ui.stroke(btn, Color3.fromRGB(120, 60, 70), 1)
				elseif isFull then
					local btn = Ui.frame(card, {
						Name = "FullBadge",
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.new(1, 0, 0.5, 0),
						Size = UDim2.new(0, 100, 0, 36),
						BackgroundColor3 = T.panel2,
					})
					Ui.corner(btn, 6)
					Ui.text(
						btn,
						L("guild.maxGuilds", { max = Config.Guild.MaxGuildsPerPlayer }),
						{ Size = UDim2.new(1, 0, 1, 0), TextSize = 11, TextColor3 = T.subtext }
					)
				else
					local btn = Ui.button(card, L("guild.requestJoin"), function()
						local _, form = Ui.panel(list:FindFirstAncestorOfClass("ScreenGui") :: ScreenGui, L("guild.requestJoin"))
						Ui.list(form, 8)
						local message = textBox(form, L("guild.messagePlaceholder"), 1)
						message.Name = "BoardJoinMessage"
						Ui.button(form, L("guild.requestJoin"), function()
							local r = State.request("joinGuild", { code = e.id, message = message.Text })
							if r.ok then
								message.Text = ""
								loadBoard(currentQuery)
							end
						end, { Name = "BoardJoinSubmit", LayoutOrder = 2 })
					end, {
						Name = "RequestJoinBtn",
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.new(1, 0, 0.5, 0),
						Size = UDim2.new(0, 100, 0, 36),
						BackgroundColor3 = T.accent2,
						TextColor3 = T.text,
						Font = T.bold,
						TextSize = 13,
					})
					Ui.corner(btn, 6)
				end
			end
		end)
	end

	Ui.button(searchBar, L("guild.searchButton"), function()
		currentQuery = searchInput.Text
		loadBoard(currentQuery)
	end, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, if Ui.isGamepad() then -224 else -132, 0.5, 0),
		Size = UDim2.new(0, if Ui.isGamepad() then 100 else 60, 0, if Ui.isGamepad() then 36 else 28),
		BackgroundColor3 = T.accent,
		TextSize = 12,
	})

	Ui.button(searchBar, L("guild.searchClear"), function()
		searchInput.Text = ""
		currentQuery = ""
		loadBoard("")
	end, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, if Ui.isGamepad() then -116 else -70, 0.5, 0),
		Size = UDim2.new(0, if Ui.isGamepad() then 104 else 58, 0, if Ui.isGamepad() then 36 else 28),
		BackgroundColor3 = T.panel2,
		TextSize = 12,
	})

	Ui.button(searchBar, L("guild.refresh"), function()
		loadBoard(currentQuery)
	end, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.new(0, if Ui.isGamepad() then 108 else 62, 0, if Ui.isGamepad() then 36 else 28),
		BackgroundColor3 = T.accent2,
		TextSize = 12,
	})

	searchInput.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			currentQuery = searchInput.Text
			loadBoard(currentQuery)
		end
	end)

	loadBoard("")
end

local function renderJoinCreate(list: Instance, nextOrder: () -> number, profile: any, createOnly: boolean?)
	local myPendings: { string } = profile.pendingGuilds or {}
	if #myPendings == 0 and profile.pendingGuild then
		myPendings = { profile.pendingGuild }
	end

	if #myPendings > 0 then
		section(list, L("guild.requests", { n = #myPendings }), nextOrder())
		for _, code in myPendings do
			local row = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = T.panel, LayoutOrder = nextOrder() })
			Ui.corner(row, 8)
			Ui.text(row, L("guild.pending", { code = code }), { Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(1, -130, 1, 0), Font = T.bold })
			Ui.button(row, L("guild.cancelRequest"), function()
				State.request("cancelRequest", code)
			end, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0), Size = UDim2.new(0, 116, 0, 34), BackgroundColor3 = T.panel2 })
		end
	end

	local isFull = #(profile.guildIds or {}) >= Config.Guild.MaxGuildsPerPlayer
	if isFull then
		Ui.text(list, L("guild.maxGuilds", { max = Config.Guild.MaxGuildsPerPlayer }), { LayoutOrder = nextOrder(), TextSize = 14, TextColor3 = T.bad })
		return
	end

	if not createOnly then
		section(list, L("guild.joinTitle"), nextOrder())
		local codeBox = textBox(list, L("guild.codePlaceholder"), nextOrder())
		codeBox.Name = "CodeBox"
		local message = textBox(list, L("guild.messagePlaceholder"), nextOrder())
		message.Name = "JoinMessageBox"
		Ui.button(list, L("guild.requestJoin"), function()
			local r = State.request("joinGuild", { code = codeBox.Text, message = message.Text })
			if r.ok then
				codeBox.Text, message.Text = "", ""
			end
		end, { Name = "JoinGuildButton", BackgroundColor3 = T.accent2, LayoutOrder = nextOrder() })
		return
	end
	section(list, L("guild.createTitle"), nextOrder())
	local nameBox = textBox(list, L("guild.namePlaceholder", { min = Config.Guild.NameMin, max = Config.Guild.NameMax }), nextOrder())
	nameBox.Name = "CreateNameBox"
	Ui.button(list, L("guild.create"), function()
		local name = nameBox.Text
		local screen = list:FindFirstAncestorOfClass("ScreenGui") :: ScreenGui
		Ui.confirm("guild.createAsk", "guild.createYes", "common.cancel", function()
			-- The server profile notification can rebuild the form during InvokeServer.
			local currentName = screen:FindFirstChild("CreateNameBox", true)
			if currentName and currentName:IsA("TextBox") then
				currentName.Text = ""
			end
			-- 11/14 Claude（B実機v168）：成功の緑の通知がお祝いの見出しに重なった。コードはお祝いの中に出す
			local r = State.request("createGuild", { name = name }, { quietSuccess = true })
			if r.ok then
				currentTab = "myGuilds"
				local args = if typeof(r.message) == "table" and typeof(r.message.args) == "table" then r.message.args else {}
				require(script.Parent.GiftCelebration).open(screen, {
					title = function()
						return L("guild.celebrate")
					end,
					illustration = "guild",
					message = function()
						return L("guild.celebrate")
					end,
					detail = if typeof(args.name) == "string" then args.name else name,
					note = if typeof(args.code) == "string"
						then function()
							return L("guild.code", { code = args.code })
						end
						else nil,
					amount = 0,
					accept = function()
						return true
					end,
					closed = function()
						State.refresh()
					end,
				})
			else
				local draft = screen:FindFirstChild("CreateNameBox", true)
				if draft and draft:IsA("TextBox") then
					draft.Text = name
				end
			end
		end)
	end, { Name = "CreateGuildButton", BackgroundColor3 = T.accent, TextColor3 = Color3.new(0, 0, 0), LayoutOrder = nextOrder() })
end

local render: (list: ScrollingFrame) -> ()

-- 描き直しても、入力欄で打ちかけた文字は残す（名前の付いた入力欄だけ。最初から入っていた文字のままなら残さない）
local function saveDrafts(list: Instance): { [string]: string }
	local drafts = {}
	for _, d in list:GetDescendants() do
		if d:IsA("TextBox") and d.Name ~= "TextBox" and d.Text ~= (d:GetAttribute("Initial") or "") then
			drafts[d.Name] = d.Text
		end
	end
	return drafts
end

local function restoreDrafts(list: Instance, drafts: { [string]: string })
	for _, d in list:GetDescendants() do
		if d:IsA("TextBox") and drafts[d.Name] ~= nil then
			d.Text = drafts[d.Name]
		end
	end
end

local function renderBody(list: ScrollingFrame)
	Ui.clear(list)
	local profile = State.getProfile()
	local myGuilds: { { [string]: any } } = profile.myGuilds or {}
	if #myGuilds == 0 and profile.guild then
		myGuilds = { profile.guild }
	end

	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	-- 上部タブバー（所属ギルド／募集掲示板／作成・検索）
	local tabRow = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, LayoutOrder = nextOrder() })
	local tabLayout = Ui.list(tabRow, 6, true)
	tabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local tabs: { { id: "myGuilds" | "board" | "joinCreate" | "create", text: string } } = {
		{ id = "myGuilds", text = L("guild.myGuilds", { n = #myGuilds, max = Config.Guild.MaxGuildsPerPlayer }) },
		{ id = "board", text = L("guild.boardTitle") },
		{ id = "joinCreate", text = L("guild.joinTitle") },
		{ id = "create", text = L("guild.createTitle") },
	}

	for _, tab in tabs do
		local active = currentTab == tab.id
		Ui.button(tabRow, tab.text, function()
			currentTab = tab.id
			render(list)
		end, {
			Name = "GuildTab_" .. tab.id,
			TextScaled = true,
			TextWrapped = false,
			Size = UDim2.new(0.235, 0, 1, 0),
			BackgroundColor3 = if active then T.accent else T.panel,
			TextColor3 = if active then Color3.new(0, 0, 0) else T.text,
			Font = if active then T.bold else T.font,
			TextSize = 13,
		})
	end

	if currentTab == "myGuilds" then
		Ui.button(list, L("guild.unguilded"), function()
			State.request("switchGuild", "")
		end, {
			LayoutOrder = nextOrder(),
			BackgroundColor3 = if profile.guildId == "" then T.good else T.panel,
			TextColor3 = if profile.guildId == "" then Color3.new(0, 0, 0) else T.text,
		})
		if #myGuilds == 0 then
			Ui.text(
				list,
				L("guild.intro"),
				{ LayoutOrder = nextOrder(), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 14, TextColor3 = T.subtext }
			)
			renderJoinCreate(list, nextOrder, profile)
			return
		end

		-- 複数ギルド所属時のギルドセレクタタブ
		if #myGuilds > 1 then
			local selectorRow = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, LayoutOrder = nextOrder() })
			Ui.list(selectorRow, 6, true)
			for idx, g in myGuilds do
				local isSel = idx == selectedGuildIndex
				local markInfo = g.mark or { symbol = 1, bg = 1, color = 1 }
				local symChar = GUILD_SYMBOLS[markInfo.symbol] or "🛡️"
				local isMain = g.id == profile.guildId
				local label = `{symChar} {g.name}{if isMain then " ★" else ""}`
				Ui.button(selectorRow, label, function()
					selectedGuildIndex = idx
					render(list)
				end, {
					Size = UDim2.new(1 / #myGuilds - 0.02, 0, 1, 0),
					BackgroundColor3 = if isSel then Ui.rgb(g.color) else T.panel,
					TextColor3 = if isSel then Color3.new(1, 1, 1) else T.text,
					Font = if isSel then T.bold else T.font,
					TextSize = 13,
				})
			end
		end

		local currentGuild = myGuilds[selectedGuildIndex] or myGuilds[1]
		if currentGuild then
			renderGuildDetail(list, currentGuild, nextOrder, profile)
		end
	elseif currentTab == "board" then
		renderBoard(list, nextOrder, profile)
	elseif currentTab == "joinCreate" or currentTab == "create" then
		renderJoinCreate(list, nextOrder, profile, currentTab == "create")
	end
end

function render(list: ScrollingFrame)
	-- 待っている間（サーバーへの問い合わせなど）に窓が閉じられていたら描かない
	if not list.Parent then
		return
	end
	local drafts = saveDrafts(list)
	-- 11/14 Claude（B実機v169）：作り直すとスクロールが上へ戻り、押そうとしたボタンがずれて別のボタンが押された。
	-- ほかの窓（Ui.refresher）と同じく、作り直しても位置を保つ（中身の大きさが決まる次のフレームでもう一度合わせる）
	local pos = list.CanvasPosition
	renderBody(list)
	restoreDrafts(list, drafts)
	list.CanvasPosition = pos
	task.defer(function()
		if list.Parent then
			list.CanvasPosition = pos
		end
	end)
end

-- 画面に関係する情報の「指紋」。変わったときだけ描き直す（加入申請・名前・マーク・役職なども含めて丸ごと比べる）
-- オンラインの人の「最後のログイン」は毎秒「今」になるが、画面には「オンライン」としか出さない。
-- 比べるときはその時刻を外し、届くたびに作り直さない（11/14 Claude）
local function stable(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value do
		copy[k] = stable(v)
	end
	if copy.online == true and copy.lastSeenAt ~= nil then
		copy.lastSeenAt = nil
	end
	return copy
end

local function signature(): string
	local p = State.getProfile()
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode({
			tab = currentTab,
			index = selectedGuildIndex,
			guildId = p.guildId,
			pending = p.pendingGuilds,
			pendingGuild = p.pendingGuild,
			myGuilds = stable(p.myGuilds),
			guild = stable(p.guild),
		})
	end)
	return if ok then encoded else tostring(os.clock())
end

local function anyFocused(list: Instance): boolean
	for _, d in list:GetDescendants() do
		if d:IsA("TextBox") and d:IsFocused() then
			return true
		end
	end
	return false
end

function GuildPanel.open(screen: ScreenGui)
	local conns: { RBXScriptConnection } = {}
	local _, body = Ui.panel(screen, L("facility.guild"), function()
		for _, c in conns do
			c:Disconnect()
		end
	end)
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	State.markNoticeRead()
	render(list)

	local last = signature()
	local waiting = false -- 入力中に変化があった：入力が終わったら描き直す
	local function refresh()
		local now = signature()
		if now == last then
			return
		end
		-- 入力中に描き直すと、文字を打っている欄が消えて入力が途切れる（スマホではキーボードも閉じる）
		if anyFocused(list) then
			waiting = true
			return
		end
		last = now
		render(list)
	end
	table.insert(
		conns,
		State.Changed:Connect(function(what)
			if what == "profile" then
				refresh()
			end
		end)
	)
	table.insert(
		conns,
		UserInputService.TextBoxFocusReleased:Connect(function()
			if waiting then
				waiting = false
				task.defer(refresh)
			end
		end)
	)
end

return GuildPanel
