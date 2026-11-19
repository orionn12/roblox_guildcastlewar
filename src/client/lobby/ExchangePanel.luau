--!strict
-- ポイント交換所（設計書 6）：重複で貯まったポイントで、特殊装備・特殊職・ガチャ装備の指定交換。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Catalog = require(Shared.SystemCatalog)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))

local State = require(script.Parent.State)

local ExchangePanel = {}

local T = Ui.Theme
local L = Locale.t

local function nameOf(e: { [string]: any }): string
	if e.kind == "job" then
		return L("exchange.specialJob", { name = Locale.jobName(string.sub(e.id, 5)) })
	end
	return Locale.itemName(e.id) .. " (" .. Locale.itemSystem(e.id) .. ")"
end

function ExchangePanel.open(screen: ScreenGui)
	local conn: RBXScriptConnection? = nil
	local _, body = Ui.panel(screen, L("facility.exchange"), function()
		if conn then
			conn:Disconnect()
		end
	end)
	local pointsHeight = if Ui.isGamepad() then 40 else 28
	local pointsLabel = Ui.text(body, "", { Font = T.bold, TextSize = 18, Size = UDim2.new(1, 0, 0, pointsHeight) })
	local list = Ui.scroll(body, { Position = UDim2.new(0, 0, 0, pointsHeight + 6), Size = UDim2.new(1, 0, 1, -pointsHeight - 6) })
	Ui.list(list, 6)
	local page, selectedSystem = "categories", ""

	local function render()
		-- 確認の窓やサーバーの返事を待っている間に、この窓が閉じられていたら描かない
		if not list.Parent then
			return
		end
		local p = State.getProfile()
		pointsLabel.Text = L("exchange.points", { n = p.points or 0 })
		local info = State.request("exchangeInfo")
		if not info.ok or not list.Parent then
			return
		end
		Ui.clear(list)
		if page == "categories" then
			Ui.button(list, L("exchange.chooseSkill"), function()
				page = "systems"
				render()
			end, { Name = "ExchangeChooseSkill", LayoutOrder = 0, Size = UDim2.new(1, -8, 0, 72), TextSize = 24 })
		elseif page == "systems" then
			Ui.button(list, L("exchange.backCategories"), function()
				page = "categories"
				render()
			end, { Name = "ExchangeBackCategories", LayoutOrder = 0 })
			Ui.text(list, L("exchange.chooseWeapon"), { LayoutOrder = 1, TextSize = 22 })
			local systems: { [string]: boolean } = {}
			for _, e in info.catalog do
				local item = Catalog[e.id]
				if item then
					systems[item.system] = true
				end
			end
			local names = {}
			for system in systems do
				table.insert(names, system)
			end
			table.sort(names)
			for i, system in names do
				Ui.button(list, L("system." .. system), function()
					selectedSystem, page = system, "items"
					render()
				end, { Name = "ExchangeSystem_" .. system, LayoutOrder = i + 1, Size = UDim2.new(1, -8, 0, 56), TextSize = 22 })
			end
			return
		else
			Ui.button(list, L("exchange.backWeapons"), function()
				page = "systems"
				render()
			end, { Name = "ExchangeBackWeapons", LayoutOrder = 0 })
		end
		-- 交換専用（特殊）を先に
		table.sort(info.catalog, function(a, b)
			if a.cost ~= b.cost then
				return a.cost > b.cost
			end
			return a.id < b.id
		end)
		for i, e in info.catalog do
			local item = Catalog[e.id]
			if (page == "categories" and e.kind ~= "job") or (page == "items" and (not item or item.system ~= selectedSystem)) then
				continue
			end
			local row = Ui.frame(list, { Size = UDim2.new(1, -8, 0, 48), BackgroundColor3 = T.panel, LayoutOrder = i })
			Ui.corner(row, 8)
			Ui.text(row, `[{L("exchange.kind." .. e.kind)}] {nameOf(e)}`, {
				Position = UDim2.new(0, 10, 0, 0),
				Size = UDim2.new(1, if Ui.isGamepad() then -180 else -150, 1, 0),
				Font = T.bold,
				TextTruncate = Enum.TextTruncate.AtEnd,
			})
			if e.owned then
				Ui.text(row, L("exchange.owned"), {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -10, 0.5, 0),
					Size = UDim2.new(0, 120, 0, 30),
					TextXAlignment = Enum.TextXAlignment.Center,
					TextColor3 = T.subtext,
				})
			else
				local enough = (p.points or 0) >= e.cost
				Ui.button(row, L("exchange.for", { n = e.cost }), function()
					local function trade()
						local r = State.request("exchange", e.id)
						if r.ok then
							render()
						end
					end
					-- ポイントが足りるときは、品物と使うポイントを出して確かめる（足りないときはサーバーの知らせだけ）
					if enough then
						Ui.confirm({ key = "exchange.ask", args = { item = nameOf(e), n = e.cost } }, "exchange.yes", "common.cancel", trade)
					else
						trade()
					end
				end, {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -6, 0.5, 0),
					Size = UDim2.new(0, if Ui.isGamepad() then 160 else 130, 0, 38),
					BackgroundColor3 = if enough then T.accent else T.panel2,
					TextColor3 = if enough then Color3.new(0, 0, 0) else T.subtext,
				})
			end
		end
	end
	task.spawn(render)
	conn = State.Changed:Connect(function(what)
		if what == "profile" then
			pointsLabel.Text = L("exchange.points", { n = State.getProfile().points or 0 })
		end
	end)
end

return ExchangePanel
