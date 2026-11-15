--!strict
-- 現仕様の系統装備画面。ロビーと試合後のロビーで共用する。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Jobs = require(Shared.Data.SystemJobs)
local Equipment = require(Shared.SystemEquipment)
local Collection = require(Shared.SystemCollection)
local Release = require(Shared.ContentRelease)
local Locale = require(Shared.Locale)
local Ui = require(script.Parent.Ui)
local Illustration = require(script.Parent.Illustration)
local ClientSettings = require(script.Parent.ClientSettings)
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
-- 技ボタンの割り当て（2026-10-20 会社）：パッドの肩のボタン・PCの1〜4/QERF・マウスとタッチは札を押して切り替え
local PAD_KEYS = { Enum.KeyCode.ButtonL1, Enum.KeyCode.ButtonR1, Enum.KeyCode.ButtonL2, Enum.KeyCode.ButtonR2 }
local NUMBER_KEYS = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four }
local LETTER_KEYS = { Enum.KeyCode.Q, Enum.KeyCode.E, Enum.KeyCode.R, Enum.KeyCode.F }
local T = Ui.Theme
local Panel = {}
local L = Locale.t
-- PC uses a larger reading size; controller scaling in Ui.screen enlarges it further.
local function descriptionSize(): number
	return if Ui.isTouch() then 15 elseif Ui.isGamepad() then 18 else 20
end
local kinds: { Equipment.Kind } = { "active", "passive" }
-- source: getProfile/Changed/requestと、採用済みcatalog/itemName/itemDescriptionを提供する。
function Panel.open(screen: ScreenGui, source: any)
	local connection: RBXScriptConnection? = nil
	local inputConnection: RBXScriptConnection? = nil
	local picker: Frame? = nil
	local hoveredSlot: number? = nil
	local selectedOverview: { kind: Equipment.Kind, slot: number }? = nil
	local window, body = Ui.panel(screen, L("bar.loadout"), function()
		if connection then
			connection:Disconnect()
		end
		if inputConnection then
			inputConnection:Disconnect()
		end
		if picker then
			picker:Destroy()
			picker = nil
		end
	end)
	window.Size = UDim2.new(0.94, 0, 0.98, 0)
	local overviewParent: Instance = body
	if not Ui.isTouch() then
		overviewParent = Ui.scroll(body, { Name = "SystemOverviewScroll" })
	end
	local list = Ui.frame(overviewParent, { Name = "SystemOverview", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local function ownedItems(profile: any): { [string]: boolean }
		local owned: { [string]: boolean } = {}
		for key, value in profile.items or {} do
			if type(key) == "number" and type(value) == "string" then
				owned[value] = true
			elseif type(key) == "string" and value == true then
				owned[key] = true
			end
		end
		return owned
	end
	local function closePicker()
		if picker then
			picker:Destroy()
			picker = nil
		end
	end
	-- 候補の窓（2026-10-20 会社：持っていない品は出さない。押したらすぐ装備する）
	local function openPicker(kind: Equipment.Kind, slot: number)
		closePicker()
		local profile = source.getProfile()
		local system = Equipment.systemForSlot(profile.job, slot)
		if not system then
			return
		end
		local owned = ownedItems(profile)
		local layer = Ui.frame(body, { Name = "SystemPicker", Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.bg, ZIndex = 30 })
		picker = layer
		Ui.text(layer, L("system." .. system) .. " / " .. L("equipment." .. kind), {
			Size = UDim2.new(1, -110, 0, 40),
			Font = T.bold,
			ZIndex = 31,
		})
		Ui.button(layer, L("common.back"), closePicker, {
			Name = "SystemPickerBack",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(100, 40),
			ZIndex = 31,
		})
		-- 説明の欄：カーソルを乗せた・パッドで選んだ品の説明を出す
		local detailHeight = if Ui.isTouch() then 76 elseif Ui.isGamepad() then 144 else 112
		local detail = Ui.scroll(layer, {
			Name = "SystemPickerDetail",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, detailHeight),
			Selectable = true,
			ZIndex = 31,
		})
		local info = Ui.text(detail, L("loadout.pickHint"), {
			Name = "SystemItemInfo",
			Position = UDim2.fromOffset(0, 0),
			Size = UDim2.new(1, -12, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextSize = descriptionSize(),
			TextYAlignment = Enum.TextYAlignment.Top,
			TextColor3 = T.subtext,
			ZIndex = 31,
		})
		local equipped = (if kind == "active" then profile.loadout.actives else profile.loadout.passives)[slot]
		if equipped and equipped ~= "" then
			info.Text = source.itemName(equipped) .. "  " .. source.itemDescription(equipped)
			info.TextColor3 = T.text
		end
		local choices = Ui.scroll(layer, { Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 1, -52 - detailHeight), ZIndex = 31 })
		local viewport = Ui.viewportSize(workspace.CurrentCamera :: Camera)
		local columns = if viewport.X < viewport.Y then 3 else 5
		local grid = Instance.new("UIGridLayout")
		grid.CellPadding = UDim2.fromOffset(6, 6)
		grid.CellSize = UDim2.new(1 / columns, -6, 0, if Ui.isGamepad() then 112 else 96)
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = choices
		local function equip(item: string)
			local response = source.request("equip", { kind = kind, slot = slot, item = item })
			if response and response.ok then
				closePicker()
			end
		end
		local remove = Ui.button(choices, L("loadout.remove"), function()
			equip("")
		end, { Name = "SystemRemove", ZIndex = 32, LayoutOrder = 0 })
		remove.TextWrapped = true
		local shown = 0
		for index, item in Collection.choices(profile.job, kind, slot, owned, source.catalog) do
			if owned[item.id] == true then
				shown += 1
				-- 2026-10-20 会社：「使える職」は出さず、武器種（系統）だけを出す
				local description = source.itemName(item.id) .. "（" .. L("system." .. item.system) .. "）  " .. source.itemDescription(item.id)
				local card = Ui.button(choices, source.itemName(item.id), function()
					equip(item.id)
				end, {
					Name = "SystemItem_" .. item.id,
					BackgroundColor3 = T.panel2,
					TextYAlignment = Enum.TextYAlignment.Bottom,
					TextScaled = true,
					LayoutOrder = index,
					ZIndex = 32,
				})
				local limit = Instance.new("UITextSizeConstraint")
				limit.MaxTextSize, limit.MinTextSize, limit.Parent = if Ui.isGamepad() then 20 else 16, 9, card
				local art = Illustration.add(card, item.id)
				art.Size, art.Position = UDim2.new(1, 0, 1, -30), UDim2.fromOffset(0, 0)
				local function show()
					info.Text = description
					info.TextColor3 = T.text
				end
				-- マウスを乗せたとき・パッドで選んだとき（模擬環境にない信号は無視する）
				pcall(function()
					card.MouseEnter:Connect(show)
					card.SelectionGained:Connect(show)
				end)
			end
		end
		if shown == 0 then
			info.Text = L("loadout.noOwned")
		end
		Ui.modal(layer, closePicker)
	end
	-- 職業を選ぶ窓（2026-10-20 会社：横に並べず、押すと一覧が出る。職業は今後増える）
	local function openJobPicker()
		closePicker()
		local profile = source.getProfile()
		local layer = Ui.frame(body, { Name = "SystemJobPicker", Size = UDim2.fromScale(1, 1), BackgroundColor3 = T.bg, ZIndex = 30 })
		picker = layer
		Ui.text(layer, L("loadout.chooseJob"), { Size = UDim2.new(1, -110, 0, 40), Font = T.bold, ZIndex = 31 })
		Ui.button(layer, L("common.back"), closePicker, {
			Name = "SystemPickerBack",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(100, 40),
			ZIndex = 31,
		})
		local choices = Ui.scroll(layer, { Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 1, -46), ZIndex = 31 })
		local grid = Instance.new("UIGridLayout")
		grid.CellPadding = UDim2.fromOffset(6, 6)
		grid.CellSize = UDim2.new(0.5, -6, 0, if Ui.isGamepad() then 72 else 60)
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = choices
		local order = 0
		for _, job in Jobs.list do
			if Release.job(job.id) then
				order += 1
				local button = Ui.button(choices, L("systemJob." .. job.id), function()
					closePicker()
					source.request("setJob", job.id)
				end, {
					Name = "SystemJob_" .. job.id,
					TextScaled = true,
					LayoutOrder = order,
					ZIndex = 32,
					BackgroundColor3 = if profile.job == job.id then T.accent2 else T.panel2,
				})
				local limit = Instance.new("UITextSizeConstraint")
				limit.MaxTextSize, limit.MinTextSize, limit.Parent = if Ui.isGamepad() then 24 else 20, 10, button
			end
		end
		Ui.modal(layer, closePicker)
	end
	-- 技の枠 slot を、ボタン button で出せるようにする（もとそのボタンにあった技と入れ替える）
	local refresh: () -> ()
	local function assign(slot: number, button: number)
		local settings = table.clone(ClientSettings.get()) :: any
		local order = table.clone(settings.buttonOrder)
		local current = table.find(order, slot)
		if not current or current == button then
			return
		end
		order[current], order[button] = order[button], order[current]
		settings.buttonOrder = order
		ClientSettings.save(settings)
		for _, node in list:GetDescendants() do
			local index = tonumber(string.match(node.Name, "^SystemButtonChip_(%d)$"))
			if index and node:IsA("TextButton") then
				node.Text = L("loadout.buttonChip", { n = table.find(order, index) or index })
			end
		end
	end
	local function slotOfButton(object: Instance?): number?
		if object and object:IsA("GuiButton") then
			local slot = string.match(object.Name, "^SystemSlot_active(%d)$")
			return if slot then tonumber(slot) else nil
		end
		return nil
	end
	inputConnection = UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if picker or UserInputService:GetFocusedTextBox() then
			return
		end
		local pad = table.find(PAD_KEYS, input.KeyCode)
		if pad then
			local slot = slotOfButton(GuiService.SelectedObject)
			if slot then
				assign(slot, pad)
			end
			return
		end
		local key = table.find(NUMBER_KEYS, input.KeyCode) or table.find(LETTER_KEYS, input.KeyCode)
		if key and hoveredSlot and not processed then
			assign(hoveredSlot, key)
		end
	end)
	local function render()
		closePicker()
		Ui.clear(list)
		if not Ui.isTouch() then
			local minimum = Instance.new("UISizeConstraint")
			minimum.MinSize = Vector2.new(0, if Ui.isGamepad() then 560 else 500)
			minimum.Parent = list
		end
		local profile = source.getProfile()
		if not profile or not Jobs.byId[profile.job] then
			return
		end
		local owned = ownedItems(profile)
		local navigation: { { GuiButton } } = { {}, {}, {}, {}, {} }
		local tabs = Ui.frame(list, { Name = "SystemSetTabs", Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1 })
		for index = 1, 3 do
			Ui.button(tabs, L("loadout.set", { n = index }), function()
				source.request("selectSet", index)
			end, {
				Name = "SystemSet" .. index,
				Position = UDim2.new((index - 1) / 3, 0, 0, 0),
				Size = UDim2.new(1 / 3, -6, 1, 0),
				BackgroundColor3 = if index == profile.activeSet then T.accent2 else T.panel2,
			})
		end
		for _, child in tabs:GetChildren() do
			if child:IsA("GuiButton") then
				table.insert(navigation[1], child)
			end
		end
		-- 職業は「職業：○○ ▼」の欄。押すと一覧が出る
		local jobButton = Ui.button(list, L("loadout.jobField", { job = L("systemJob." .. profile.job) }), openJobPicker, {
			Name = "SystemJobSelect",
			Position = UDim2.fromOffset(0, 46),
			Size = UDim2.new(1, 0, 0, 46),
			TextScaled = true,
			BackgroundColor3 = T.panel2,
		})
		local jobLimit = Instance.new("UITextSizeConstraint")
		jobLimit.MaxTextSize = if Ui.isGamepad() then 24 else 18
		jobLimit.MinTextSize, jobLimit.Parent = 10, jobButton
		table.insert(navigation[2], jobButton)
		local buttonRow =
			Ui.frame(list, { Name = "SystemButtonRow", Position = UDim2.fromOffset(0, 96), Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1 })
		local viewport = Ui.viewportSize(workspace.CurrentCamera :: Camera)
		local columns = if viewport.X < viewport.Y then 2 else 4
		local rows = 8 / columns
		local infoHeight = if Ui.isTouch() then 96 elseif Ui.isGamepad() then 144 else 112
		local grid = Ui.frame(list, {
			Name = "SystemSlotGrid",
			Position = UDim2.fromOffset(0, 138),
			Size = UDim2.new(1, 0, 1, -144 - infoHeight),
			BackgroundTransparency = 1,
		})
		local infoScroll = Ui.scroll(list, {
			Name = "SystemOverviewDetail",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, -6, 0, infoHeight),
			Selectable = true,
		})
		local overviewInfo = Ui.text(infoScroll, L("loadout.pickHint"), {
			Name = "SystemOverviewInfo",
			Size = UDim2.new(1, -12, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextWrapped = true,
			TextSize = descriptionSize(),
			TextYAlignment = Enum.TextYAlignment.Top,
			TextColor3 = T.subtext,
		})
		local loadout = Equipment.normalize(profile.job, profile.loadout, owned, source.catalog)
		for kindIndex, kind in kinds do
			for slot = 1, 4 do
				local index = (kindIndex - 1) * 4 + slot - 1
				local id = (if kind == "active" then loadout.actives else loadout.passives)[slot]
				local button = Ui.button(grid, if id == "" then L("loadout.empty") else source.itemName(id), function()
					openPicker(kind :: Equipment.Kind, slot)
				end, {
					Name = "SystemSlot_" .. kind .. slot,
					Position = UDim2.new((index % columns) / columns, 0, math.floor(index / columns) / rows, 0),
					Size = UDim2.new(1 / columns, -6, 1 / rows, -6),
					TextYAlignment = Enum.TextYAlignment.Bottom,
					TextScaled = true,
				})
				local function showSlot()
					selectedOverview = { kind = kind :: Equipment.Kind, slot = slot }
					overviewInfo.Text = if id == "" then L("loadout.empty") else source.itemName(id) .. "  " .. source.itemDescription(id)
					overviewInfo.TextColor3 = T.text
				end
				button.MouseEnter:Connect(showSlot)
				button.SelectionGained:Connect(showSlot)
				if selectedOverview and selectedOverview.kind == kind and selectedOverview.slot == slot then
					showSlot()
				end
				table.insert(navigation[if kind == "active" then 4 else 5], button)
				local textLimit = Instance.new("UITextSizeConstraint")
				textLimit.MaxTextSize = if Ui.isGamepad() then 24 else 18
				textLimit.MinTextSize, textLimit.Parent = 10, button
				local art = Illustration.add(button, if id ~= "" then id else "loadout")
				art.Position = UDim2.fromOffset(0, 0)
				art.Size = UDim2.new(1, 0, 0.72, 0)
				if kind == "active" then
					-- どのボタンで出るか（押すと次のボタンへ。パッドは肩のボタン、PCは1〜4/QERFでも割り当て）
					local order = ClientSettings.get().buttonOrder
					local onButton = table.find(order, slot) or slot
					local chip = Ui.button(buttonRow, L("loadout.buttonChip", { n = onButton }), function()
						assign(slot, (table.find(ClientSettings.get().buttonOrder, slot) or slot) % 4 + 1)
					end, {
						Name = "SystemButtonChip_" .. slot,
						AnchorPoint = Vector2.new(0, 0),
						Position = UDim2.fromScale((slot - 1) / 4, 0),
						Size = UDim2.new(0.25, -6, 1, 0),
						TextSize = if Ui.isGamepad() then 16 else 13,
						BackgroundColor3 = T.accent2,
					})
					chip.ZIndex = button.ZIndex + 3
					table.insert(navigation[3], chip)
					pcall(function()
						button.MouseEnter:Connect(function()
							hoveredSlot = slot
						end)
						button.MouseLeave:Connect(function()
							if hoveredSlot == slot then
								hoveredSlot = nil
							end
						end)
					end)
				end
				local border = if kind == "active" then T.accent2 else T.accent
				Ui.stroke(button, border, 1)
			end
		end
		for rowIndex, row in navigation do
			for i, button in row do
				button.NextSelectionLeft = row[(i - 2) % #row + 1]
				button.NextSelectionRight = row[i % #row + 1]
				local up, down = navigation[math.max(1, rowIndex - 1)], navigation[math.min(#navigation, rowIndex + 1)]
				button.NextSelectionUp = up[math.min(i, #up)]
				button.NextSelectionDown = if rowIndex == #navigation then infoScroll else down[math.min(i, #down)]
			end
		end
		infoScroll.NextSelectionUp = navigation[5][1]
		infoScroll.NextSelectionDown = navigation[1][1]
	end
	refresh = Ui.refresher(list, function()
		local profile = source.getProfile()
		return Ui.signature({
			job = profile.job,
			items = profile.items,
			loadout = profile.loadout,
			activeSet = profile.activeSet,
			equipmentSets = profile.equipmentSets,
			catalog = source.catalog,
		})
	end, render)
	refresh()
	connection = source.Changed:Connect(function(what: string)
		if what == "profile" then
			refresh()
		end
	end)
end
return Panel
