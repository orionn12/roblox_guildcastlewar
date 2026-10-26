--!strict
-- 10Robuxで無料と同じガチャを1回直接引く（設計書6・#146）。
-- ・お金でガチャを引けるので「有料ランダムアイテム」扱い：PolicyService で制限されている人には売らない（取得失敗時も売らない）
-- ・新商品は通貨に換えず、抽選結果と購入記録を一緒に保存する。旧paid残高は移行互換として保持
-- ・レシートは二重に付与しないよう、処理済みの PurchaseId を保存する

local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Common = game:GetService("ServerScriptService"):WaitForChild("Common")
local PlayerStore = require(Common.PlayerStore)
local Metrics = require(Common.Metrics)

local Gacha = require(Shared.Gacha)
local Net = require(Shared.Net)
type Product = { productId: number, robux: number, draws: number? }
local PRODUCTS: { [string]: Product } = Config.Products :: any

local Monetization = {}

local allowed: { [Player]: { value: boolean, untilAt: number } } = {}

local function productByKey(key: string): Product?
	return PRODUCTS[key]
end

local function productById(id: number): Product?
	for _, p in PRODUCTS do
		if p.productId == id and id ~= 0 then
			return p
		end
	end
	return nil
end

-- 販売してよいか（取得に失敗したら売らない）。
-- 結果は覚えておき、失敗したときは POLICY_RETRY_SECONDS 後に、成功したときも POLICY_REFRESH_SECONDS 後に聞き直す
-- （長く遊んでいる間に制限が変わることがあるため）
local POLICY_RETRY_SECONDS = 60
local POLICY_REFRESH_SECONDS = 30 * 60

function Monetization.canReceivePaidItem(player: Player): boolean
	local cached = allowed[player]
	local t = os.clock()
	if cached ~= nil and t < cached.untilAt then
		return cached.value
	end
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	local result = ok and info ~= nil and (info :: any).ArePaidRandomItemsRestricted == false
	allowed[player] = { value = result, untilAt = t + (if ok then POLICY_REFRESH_SECONDS else POLICY_RETRY_SECONDS) }
	return result
end

function Monetization.canBuy(player: Player): boolean
	return Config.PaidGachaEnabled and Monetization.canReceivePaidItem(player)
end

function Monetization.anyProductConfigured(): boolean
	if not Config.PaidGachaEnabled then
		return false
	end
	for _, p in PRODUCTS do
		if p.productId ~= 0 then
			return true
		end
	end
	return false
end

function Monetization.prompt(player: Player, key: string): (boolean, string?)
	if not Config.PaidGachaEnabled then
		return false, "shop.notReady"
	end
	local product = productByKey(key)
	if not product or product.productId == 0 then
		return false, "shop.notReady"
	end
	if not Monetization.canBuy(player) then
		return false, "shop.restricted"
	end
	local ok = pcall(function()
		MarketplaceService:PromptProductPurchase(player, product.productId)
	end)
	if not ok then
		return false, "common.network"
	end
	return true, nil
end

local function processReceipt(receipt: { [string]: any }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = PlayerStore.get(player)
	if not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(receipt.PurchaseId)
	if table.find(data.receipts, purchaseId) then
		return if PlayerStore.save(player, false) then Enum.ProductPurchaseDecision.PurchaseGranted else Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local product = productById(receipt.ProductId)
	if not product then
		warn("[Monetization] 知らない商品:", receipt.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- Existing receipts are fulfilled even while new sales are suspended.
	if not Monetization.canReceivePaidItem(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	data = PlayerStore.get(player)
	if not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- PolicyServiceの待ち時間中の再送・移動をもう一度確認。
	if table.find(data.receipts, purchaseId) then
		return if PlayerStore.save(player, false) then Enum.ProductPurchaseDecision.PurchaseGranted else Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local results: { Gacha.RollResult } = {}
	PlayerStore.update(player, function(d)
		if table.find(d.receipts, purchaseId) then
			return
		end
		local rng = Random.new()
		local product = productById(receipt.ProductId) :: Product
		for _ = 1, product.draws or 1 do
			local r = Gacha.roll(Gacha.pool(), d.items, function()
				return rng:NextNumber()
			end)
			if r.duplicate then
				d.points += r.points
			else
				d.items[r.id] = true
			end
			table.insert(results, r)
		end
		table.insert(d.receipts, purchaseId)
	end)
	if #results == 0 or not PlayerStore.save(player, false) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- 内容とレシートを永続化してから確定。お金は増減させない。
	Net.event("PaidGachaResult"):FireClient(player, results)
	Metrics.event(player, "GachaPull", #results)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function Monetization.start()
	MarketplaceService.ProcessReceipt = processReceipt
	Players.PlayerRemoving:Connect(function(p)
		allowed[p] = nil
	end)
end

return Monetization
