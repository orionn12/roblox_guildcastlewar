--!strict
local Rep = game:GetService("ReplicatedStorage")
local Net = require(Rep.Shared.Net)
local Locale = require(Rep.Shared.Locale)
local Catalog = require(Rep.Shared.ShowcaseCatalog)
local Ui = require(script.Parent.Ui)
local Panel = {}
function Panel.statistics(screen: ScreenGui, daysAgo: number?)
	Ui.closePanels(screen)
	local _, body = Ui.panel(screen, Locale.t("ops.statistics"))
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	local offset = math.clamp(daysAgo or 0, 0, 6)
	local requestedDay = os.date("!%Y%m%d", os.time() + 9 * 3600 - offset * 86400)
	local result = Net.func("Operations"):InvokeServer("statistics", requestedDay)
	if not result.ok then
		Ui.toast("common.busy", "error")
		return
	end
	Ui.text(
		list,
		Locale.t("ops.statisticsGuide", { day = result.day, n = result.localPlayers }),
		{ LayoutOrder = 0, Size = UDim2.new(1, -8, 0, 90), TextWrapped = true }
	)
	local keys = {}
	-- 守備兵戦と象徴の割れ方は一覧の下に埋めず、4項目を先頭で比較できるようにする。
	local summaryKeys = { "guard.defended", "guard.defeated", "symbol.capture.direct", "symbol.capture.erosion" }
	local summary = Ui.frame(list, { Name = "BattleStatisticsSummary", LayoutOrder = -3, Size = UDim2.new(1, -8, 0, 108) })
	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.CellSize, grid.CellPadding, grid.Parent = UDim2.new(0.5, -4, 0, 50), UDim2.fromOffset(8, 8), summary
	for i, key in summaryKeys do
		Ui.text(summary, Locale.t("stats." .. key) .. "  :  " .. tostring(result.counts[key] or 0), {
			Name = "Statistic_" .. key,
			LayoutOrder = i,
			TextSize = 20,
			TextWrapped = true,
		})
	end
	Ui.button(list, Locale.t("ops.previousDay"), function()
		Panel.statistics(screen, offset + 1)
	end, { LayoutOrder = -2 })
	Ui.button(list, Locale.t("ops.nextDay"), function()
		Panel.statistics(screen, offset - 1)
	end, { LayoutOrder = -1 })
	for key in result.counts do
		if not table.find(summaryKeys, key) then
			table.insert(keys, key)
		end
	end
	table.sort(keys)
	for i, key in keys do
		local label = Locale.t("stats." .. key)
		if label == "stats." .. key then
			local job = key:match("^deployed%.(.+)$") or key:match("^job%.(.+)$")
			local hour = key:match("^hour%.(%d%d)%.playerMinutes$")
			local country = key:match("^country%.(.+)$")
			if job then
				label = Locale.t("stats.job", { job = Locale.jobName(job) })
			elseif hour then
				label = Locale.t("stats.hour", { hour = hour })
			elseif country then
				label = Locale.t("stats.country", { country = country })
			else
				label = key
			end
		end
		Ui.text(
			list,
			label .. "  :  " .. tostring(result.counts[key]),
			{ Name = "Statistic_" .. key, LayoutOrder = i, Size = UDim2.new(1, -8, 0, 42), TextSize = 22, TextWrapped = true }
		)
	end
end
local L = Locale.t
local function request(action: string, payload: any?): any
	local ok, result = pcall(function()
		return Net.func("Operations"):InvokeServer(action, payload)
	end)
	if not ok or typeof(result) ~= "table" then
		Ui.toast("ops.saveFailed", "error")
		return { ok = false }
	end
	if result.message then
		Ui.toast(if result.ok and result.temporary then "ops.temporary" else result.message, if result.ok then "good" else "error")
	end
	return result
end
local function input(parent: Instance, placeholder: string, height: number): TextBox
	local box = Instance.new("TextBox")
	box.Name, box.Size = "OperationsInput", UDim2.new(1, -8, 0, height)
	box.Text, box.PlaceholderText, box.ClearTextOnFocus, box.MultiLine = "", placeholder, false, true
	box.TextWrapped, box.TextSize, box.Font = true, 20, Enum.Font.Gotham
	box.TextColor3, box.BackgroundColor3 = Ui.Theme.text, Ui.Theme.panel2
	box.TextXAlignment, box.TextYAlignment = Enum.TextXAlignment.Left, Enum.TextYAlignment.Top
	box.Parent = parent
	Ui.corner(box, 8)
	return box
end
-- メッセージは「意見・要望」の1つだけ（11/8 ユーザー決定：個別の返信はしないので、問い合わせの区分はなくした。8.6）
function Panel.feedback(screen: ScreenGui)
	Ui.closePanels(screen)
	local _, body = Ui.panel(screen, L("ops.feedback"))
	local list = Ui.scroll(body)
	Ui.list(list, 10)
	Ui.text(list, L("ops.noReply"), { Name = "FeedbackNoReply", Size = UDim2.new(1, -8, 0, 65), TextWrapped = true })
	Ui.text(list, L("ops.privacy"), { Size = UDim2.new(1, -8, 0, 90), TextWrapped = true })
	local kinds, index = { "bug", "request", "other" }, 1
	local kindButton: TextButton
	kindButton = Ui.button(list, L("ops.kind." .. kinds[index]), function()
		index = index % #kinds + 1
		kindButton.Text = L("ops.kind." .. kinds[index])
	end, { Name = "FeedbackKind" })
	local box = input(list, L("ops.feedbackHint"), 160)
	local busy = false
	Ui.button(list, L("ops.send"), function()
		if busy then
			return
		end
		busy = true
		local result = request("submit", { kind = kinds[index], text = box.Text })
		if result.ok then
			box.Text = ""
		end
		busy = false
	end, { Name = "FeedbackSend" })
end
function Panel.inbox(screen: ScreenGui, offset: (number | string)?)
	Ui.closePanels(screen)
	local _, body = Ui.panel(screen, L("ops.inbox"))
	local list = Ui.scroll(body)
	Ui.list(list, 10)
	local result = request("snapshot", offset or 0)
	if not result.ok then
		return
	end
	local page = 1
	local shown = if type(result.offset) == "number" then result.offset else 0
	local function render()
		Ui.clear(list)
		-- 区分は1つだけ。以前に届いた「問い合わせ」も、種類の表示つきで同じ一覧に出す
		local messages = result.feedback
		local pages = math.max(1, math.ceil(#messages / 50))
		page = math.min(page, pages)
		Ui.text(list, L(if result.temporary then "ops.temporary" else "ops.persisted"), { Size = UDim2.new(1, -8, 0, 65), TextWrapped = true })
		-- 7日ずつ、過去へ制限なくさかのぼれる（意見は消さずに残す。8.6）
		if result.all then
			Ui.text(
				list,
				L("ops.rangeAll", { from = result.from or "-", to = result.to or "-", days = result.days or 0, count = #messages }),
				{ Name = "InboxRange" }
			)
		elseif result.from and result.to then
			Ui.text(list, L("ops.range", { from = result.from, to = result.to }), { Name = "InboxRange" })
		end
		if not result.all then
			Ui.button(list, L("ops.allDays"), function()
				Panel.inbox(screen, "all")
			end, { Name = "InboxAll" })
			Ui.button(list, L("ops.olderWeek"), function()
				Panel.inbox(screen, shown + 7)
			end, { Name = "InboxOlder" })
		end
		if result.all or shown > 0 then
			Ui.button(list, L("ops.newerWeek"), function()
				Panel.inbox(screen, if result.all then 0 else math.max(0, shown - 7))
			end, { Name = "InboxNewer" })
		end
		Ui.text(list, L("ops.page", { page = page, pages = pages }))
		if #(result.profileIssues or {}) > 0 then
			Ui.text(list, L("ops.profileIssues"), { TextSize = 22, TextColor3 = Color3.fromRGB(255, 190, 100) })
			for _, issue in result.profileIssues do
				Ui.text(list, os.date("!%m/%d %H:%M", issue.at) .. " UTC\n" .. L("ops.profileIssue", { id = issue.userId }), {
					Name = "ProfileIssue_" .. issue.userId,
					Size = UDim2.new(1, -8, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					TextWrapped = true,
				})
				Ui.button(list, L("ops.resolveProfileIssue", { id = issue.userId }), function()
					local resolved = request("resolveProfileIssue", issue.userId)
					if resolved.ok then
						local refreshed = request("snapshot", if result.all then "all" else shown)
						if refreshed.ok then
							result = refreshed
							render()
						end
					end
				end, { Name = "ResolveProfileIssue_" .. issue.userId })
			end
		end
		if page > 1 then
			Ui.button(list, L("ops.previous"), function()
				page -= 1
				render()
			end)
		end
		if page < pages then
			Ui.button(list, L("ops.next"), function()
				page += 1
				render()
			end)
		end
		for i = (page - 1) * 50 + 1, math.min(page * 50, #messages) do
			local row = messages[i]
			-- 送った人（名前は保存せず、受信箱を開いたときにサーバーがUserIdから引いたもの。8.6）
			local sender = if type(row.senderName) == "string"
				then L("ops.sender", { display = row.senderDisplayName or row.senderName, name = row.senderName, id = row.userId })
				elseif type(row.userId) == "number" then L("ops.senderId", { id = row.userId })
				else nil
			local header = os.date("!%m/%d %H:%M", row.at) .. " UTC / " .. L("ops.kind." .. row.kind)
			Ui.text(list, header .. (if sender then "\n" .. sender else "") .. "\n" .. row.text, {
				Size = UDim2.new(1, -8, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextWrapped = true,
			})
		end
		if #messages == 0 then
			Ui.text(list, L("ops.empty"))
		end
	end
	render()
end
function Panel.showcase(screen: ScreenGui, onSelect: (string) -> ())
	Ui.closePanels(screen)
	local _, body = Ui.panel(screen, L("ops.showcase"))
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	local saved = request("reviews")
	for _, item in Catalog.list do
		local decision = if saved.ok then saved.reviews[item.id] else nil
		local use = Catalog.use(item, Locale.language())
		local caption = Catalog.name(item, Locale.language())
			.. " / "
			.. L("ops.status." .. (if decision then decision.status else "pending"))
			.. (if use ~= "" then " / " .. L("ops.useFor", { place = use }) else "")
		Ui.button(list, caption, function()
			onSelect(item.id)
			Panel.review(screen, item)
		end, { Name = "ShowcaseSelect_" .. item.id })
	end
end
function Panel.review(screen: ScreenGui, item: any)
	Ui.closePanels(screen)
	local sound: Sound? = nil
	local Music = require(script.Parent.Music)
	local function stopPreview()
		if sound then
			sound:Destroy()
			sound = nil
			Music.setAudition(false)
		end
	end
	local _, body = Ui.panel(screen, L("ops.showcase"), stopPreview)
	body.Destroying:Connect(stopPreview)
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	if item.kind == "thumbnail" and item.assetId then
		local picture = Instance.new("ImageLabel")
		picture.Name, picture.Size, picture.BackgroundTransparency = "ThumbnailCandidate", UDim2.new(1, -8, 0, 240), 1
		picture.Image, picture.ScaleType, picture.Parent = "rbxassetid://" .. item.assetId, Enum.ScaleType.Fit, list
	end
	local use = Catalog.use(item, Locale.language())
	local heading = Catalog.name(item, Locale.language()) .. (if use ~= "" then "\n" .. L("ops.useFor", { place = use }) else "")
	Ui.text(
		list,
		heading
			.. "\n"
			.. item.author
			.. " / "
			.. tostring(item.assetId or item.id)
			.. "\n"
			.. (if Locale.language() == "ja" then item.audit else (item.auditEn or item.audit)),
		{
			Size = UDim2.new(1, -8, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextSize = if Ui.isGamepad() then 24 else 21,
			TextWrapped = true,
		}
	)
	local result = request("reviews")
	local review = if result.ok then result.reviews[item.id] else nil
	Ui.text(list, L(if result.temporary then "ops.temporary" else "ops.persisted"), { Size = UDim2.new(1, -8, 0, 65), TextWrapped = true })
	local status = Ui.text(list, L("ops.status." .. (if review then review.status else "pending")))
	local box = input(list, L("ops.comment"), 80)
	box.Text = if review then review.comment else ""
	if item.kind == "audio" then
		Ui.button(list, L("ops.listen"), function()
			if sound then
				stopPreview()
				return
			end
			local sample = Instance.new("Sound")
			sample.SoundId, sample.Volume, sample.Looped = "rbxassetid://" .. item.assetId, 0.4, item.category ~= "sfx"
			local soundService = game:GetService("SoundService")
			sample.Parent = if typeof(soundService) == "Instance" then soundService else workspace
			Music.setAudition(true)
			sample:Play()
			sound = sample
			sample.Ended:Connect(function()
				if sound == sample then
					sound = nil
					Music.setAudition(false)
				end
				sample:Destroy()
			end)
		end, { Name = "ShowcaseListen" })
	end
	for _, state in { "adopt", "reject", "pending" } do
		Ui.button(list, L("ops.status." .. state), function()
			local saved = request("review", { id = item.id, status = state, comment = box.Text })
			if saved.ok then
				status.Text = L("ops.status." .. state)
			end
		end, { Name = "Review_" .. state })
	end
end
return Panel
