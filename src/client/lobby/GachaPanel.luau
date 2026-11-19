--!strict
-- ガチャ（設計書 6）：お金（ゲーム内通貨）で引く。排出内容と確率（合計 100%）を購入前に必ず見せる。
-- 重複はポイントになる。お金のパックの購入は、販売が許されている人にだけボタンを出す。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))

local State = require(script.Parent.State)
local GachaReveal = require(script.Parent.GachaReveal)

local GachaPanel = {}

local T = Ui.Theme
local L = Locale.t

local function itemName(id: string): string
	return Locale.itemName(id) .. " (" .. Locale.itemSystem(id) .. ")"
end

function GachaPanel.open(screen: ScreenGui)
	local conn: RBXScriptConnection? = nil
	local _, body = Ui.panel(screen, L("facility.gacha"), function()
		if conn then
			conn:Disconnect()
		end
	end)
	local list = Ui.scroll(body)
	Ui.list(list, 8)

	local goldLabel = Ui.text(list, "", { Font = T.bold, TextSize = 18, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, if Ui.isGamepad() then 40 else 28) })
	Ui.text(
		list,
		L("gacha.note"),
		{ TextSize = 13, TextColor3 = T.subtext, LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }
	)
	local row = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 50), BackgroundTransparency = 1, LayoutOrder = 3 })
	Ui.list(row, 8, true)
	local resultBox = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T.panel, LayoutOrder = 4 })
	Ui.corner(resultBox, 8)
	Ui.padding(resultBox, 8)
	Ui.list(resultBox, 4)
	Ui.text(resultBox, L("gacha.resultHere"), { TextColor3 = T.subtext, TextSize = 13 })

	local function roll(n: number)
		local r = State.request("rollGacha", n)
		-- 引いている間に窓が閉じられていたら描かない（引いた結果は持ち物に入っている）
		if not r.ok or not resultBox.Parent then
			return
		end
		Ui.clear(resultBox)
		-- 受け取りの演出（全画面）。結果の一覧は窓にも残す
		GachaReveal.show(screen, r.results)

		for _, res in r.results do
			local name = itemName(res.id)
			local text = if res.duplicate then `{name}  {L("gacha.pointBadge", { n = res.points })}` else `{name}  {L("gacha.new")}`
			Ui.text(resultBox, text, {
				Name = "GachaResultRow",
				TextColor3 = if res.duplicate then T.subtext else T.text,
				TextSize = 14,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
			})
		end
	end
	local cost = Config.Gacha.PullCost
	Ui.button(row, L("gacha.pull1", { cost = cost }), function()
		roll(1)
	end, { Size = UDim2.new(0.48, 0, 1, 0), BackgroundColor3 = T.accent2 })
	Ui.button(row, L("gacha.pull11", { cost = cost * 10 }), function()
		roll(11)
	end, { Size = UDim2.new(0.48, 0, 1, 0), BackgroundColor3 = T.accent, TextColor3 = Color3.new(0, 0, 0) })

	-- 無料と同じガチャを直接1回購入（地域制限/照会失敗時は非表示）。
	local buyBox =
		Ui.frame(list, { Name = "PaidShop", Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 5 })
	Ui.list(buyBox, 6)

	-- 排出内容と確率
	Ui.button(list, L("gacha.rates"), function()
		local info = State.request("gachaInfo")
		if not info.ok or not list.Parent then
			return
		end
		local window, content = Ui.panel(screen, L("gacha.rates"))
		window.Name = "GachaRatesWindow"
		local probBox = Ui.scroll(content, { Name = "GachaRatesList" })
		probBox.Size = UDim2.new(1, 0, 1, -52)
		local function scroll(direction: number)
			local maximum = math.max(0, probBox.AbsoluteCanvasSize.Y - probBox.AbsoluteSize.Y)
			probBox.CanvasPosition = Vector2.new(0, math.clamp(probBox.CanvasPosition.Y + direction * math.max(80, probBox.AbsoluteSize.Y * 0.8), 0, maximum))
		end
		Ui.button(content, L("gacha.scrollUp"), function()
			scroll(-1)
		end, { Name = "GachaRatesPrevious", Position = UDim2.new(0, 0, 1, -44), Size = UDim2.new(0.48, 0, 0, 44) })
		Ui.button(content, L("gacha.scrollDown"), function()
			scroll(1)
		end, { Name = "GachaRatesNext", Position = UDim2.new(0.52, 0, 1, -44), Size = UDim2.new(0.48, 0, 0, 44) })
		Ui.list(probBox, 8)
		table.sort(info.pool, function(a, b)
			local sa, sb = Locale.itemSystem(a.id), Locale.itemSystem(b.id)
			return if sa == sb then a.id < b.id else sa < sb
		end)
		local total = 0
		for index, e in info.pool do
			total += e.percent
			local name = itemName(e.id)
			Ui.text(probBox, `{name}  {string.format("%.5f", e.percent)}%`, {
				Name = "RateItem_" .. e.id,
				TextSize = if Ui.isGamepad() then 18 else 15,
				TextWrapped = true,
				Size = UDim2.new(1, -12, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextColor3 = T.text,
				LayoutOrder = index * 2,
			})
		end
		Ui.text(probBox, L("gacha.ratesTotal", { total = string.format("%.2f", total), n = #info.pool, points = info.duplicatePoints }), {
			TextSize = 18,
			Font = T.bold,
			LayoutOrder = 0,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
		})
		Ui.text(probBox, L("gacha.roundedOdds"), {
			TextSize = 13,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
		})
	end, { Name = "GachaRatesButton", LayoutOrder = 6, Size = UDim2.new(1, 0, 0, 52), TextSize = 22 })

	local function refresh()
		local p = State.getProfile()
		local g = p.gold or { free = 0, paid = 0 }
		goldLabel.Text = L("gacha.gold", { total = g.free + g.paid, free = g.free, paid = g.paid, points = p.points or 0 })
		Ui.clear(buyBox)
		if Config.PaidGachaEnabled and p.canBuyGold then
			Ui.text(buyBox, L("gacha.buyNote"), { TextSize = 13, TextColor3 = T.subtext, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
			local r = Ui.frame(buyBox, { Name = "PaidProducts", Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1 })
			Ui.list(r, 8, true)
			for _, key in { "GachaOnce", "GachaEleven" } do
				local product = (Config.Products :: any)[key]
				if product.productId == 0 then
					continue
				end
				local button = Ui.button(r, L("gacha.buyDirectCheck"), function()
					State.request("buyGold", key)
				end, { Name = if key == "GachaOnce" then "PaidDrawButton" else "PaidElevenButton", Size = UDim2.new(0.5, -4, 1, 0) })
				task.spawn(function()
					local ok, info = pcall(function()
						return (game:GetService("MarketplaceService") :: any):GetProductInfoAsync(product.productId, Enum.InfoType.Product)
					end)
					if button.Parent and ok and typeof(info) == "table" and typeof(info.PriceInRobux) == "number" then
						button.Text = L(if product.draws == 11 then "gacha.buyDirect11" else "gacha.buyDirect", { robux = info.PriceInRobux })
					end
				end)
			end
		end
	end
	refresh()
	conn = State.Changed:Connect(function(what)
		if what == "profile" then
			refresh()
		end
	end)
end

return GachaPanel
