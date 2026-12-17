--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new({ live = true, jobId = "release-visuals" })
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local p = rt:addPlayer("ReleaseTester")
rt:run(2)
local rep, scripts = rt.game.ReplicatedStorage, rt.game.ServerScriptService
local config = rt.requireInstance(rep.Shared.Config)
local store = rt.requireInstance(scripts.Common.PlayerStore)
local monetization = rt.requireInstance(scripts.Common.Monetization)
assert(config.PaidGachaEnabled == false and not monetization.canBuy(p), "new paid gacha purchases are disabled")
assert(not monetization.anyProductConfigured() and not monetization.prompt(p, "GachaOnce"), "no purchase prompt while suspended")
rt:run(2)
rt:invokeServer("LobbyRequest", p, "chooseStarter", "warrior")
local before = store.get(p).gold.free
rt:run(2)
assert(rt:invokeServer("LobbyRequest", p, "rollGacha", 1).ok, "free gacha remains usable")
assert(store.get(p).gold.free == before - config.Gacha.PullCost, "free draw uses the correct free currency")
store.update(p, function(data)
	data.gold = { free = 0, paid = config.Gacha.PullCost }
end)
rt:run(2)
assert(rt:invokeServer("LobbyRequest", p, "rollGacha", 1).ok, "Existing paid balances remain usable under the policy check during beta")
assert(store.get(p).gold.paid == 0 and not monetization.canBuy(p), "Legacy spending does not reopen new purchases")
-- 強化鯖には商品がない。模擬環境の中だけ架空の番号で旧レシート再送を検査。
assert(config.Products.GachaOnce.productId == 0 and config.Products.GachaEleven.productId == 0, "強化鯖に本鯖の商品を含めない")
config.Products.GachaOnce.productId = 12345
local oldReceipt = { PlayerId = p.UserId, ProductId = config.Products.GachaOnce.productId, PurchaseId = "before-sales-suspension" }
assert(rt.services.MarketplaceService.ProcessReceipt(oldReceipt) == R.Enum.ProductPurchaseDecision.PurchaseGranted, "old purchase receipt is still fulfilled")
local receipts = #store.get(p).receipts
assert(
	rt.services.MarketplaceService.ProcessReceipt(oldReceipt) == R.Enum.ProductPurchaseDecision.PurchaseGranted and #store.get(p).receipts == receipts,
	"old receipt never grants twice"
)
local lobby = rt.workspace.Lobby
assert(not lobby:FindFirstChild("StoneFlowerPlanter", true) and lobby:FindFirstChild("FlowerVase", true), "hall decorations removed while vases remain")
assert(not lobby:FindFirstChild("SortieGlow") and not lobby:FindFirstChild("GateCrown"), "old blocky glowing gate removed")
assert(lobby:FindFirstChild("RoyalDoorLeaf") and lobby:FindFirstChild("RoomCoverJoin"), "recessed doors and continuous cover joints exist")
for i = 1, 16 do
	local room = lobby["FlagRoom" .. i]
	assert(room.RoomCarpet.Size.X >= 69 and room.RoomCarpet.Size.Z >= 44, "whole room carpet")
	assert(room.RoomCeiling.Material == lobby.CastleFloor.Material and room.RoomCeiling.Color == lobby.CastleFloor.Color, "cover matches flooring")
	local path = room.RoomCarpetPath
	assert(math.abs(path.CFrame.Position.X) + path.Size.X / 2 <= 94.1, "entrance runner stops before room furniture")
end
local ctx = rt:createClient(p)
local gauge = rt:require(ctx, rep.ClientCommon.SkillGauge)
local g = gauge.create(R.Instance.new("Frame"))
gauge.update(g, 1, true, true, 0)
assert(g.segments[1].piece.Size.Y.Scale < 0.03 and g.segments[1].glow.Color.R > g.segments[1].glow.Color.B, "細い赤のネオン光")
local fullTransparency = g.segments[1].soft.BackgroundTransparency
assert(fullTransparency < 1 and not g.segments[1].soft:IsA("ImageLabel"), "白い粒の画像を使わず柔らかい色の光を出す")
gauge.update(g, 0.5, true, false, 0)
assert(g.segments[1].soft.BackgroundTransparency > fullTransparency, "満タンは途中より柔らかい光が強い")
gauge.update(g, 1, true, true, 0)
local size, color = g.segments[1].piece.Size, g.segments[1].piece.BackgroundColor3
gauge.update(g, 1, true, true, 100)
assert(g.segments[1].piece.Size == size and g.segments[1].piece.BackgroundColor3 == color, "no pulsing or hue cycling")
local chat = rt:require(ctx, rep.ClientCommon.ChatChannels)
chat.start()
local window = rt.game:GetService("TextChatService").ChatWindowConfiguration
assert(window.TextSize >= 22 and window.WidthScale >= 0.4, "desktop chat is enlarged")
assert(rt.game:GetService("TextChatService").TextChannels:FindFirstChild("RBXGeneral") == nil, "obsolete extra Global channel is absent")
local world = rt.requireInstance(scripts.Lobby.LobbyWorld)
for _, kind in { "guild", "private" } do
	local room = world.buildRoom({ kind = kind })
	assert(room.Carpet.Size.X >= 59 and room:FindFirstChild("SofaCushion", true), "both reserved rooms share carpet and lounge layout")
	assert(
		not room:FindFirstChild("Cabinet", true) and not room:FindFirstChild("RoundChest", true) and not room:FindFirstChild("Tankard", true),
		"no intrusive storage or unidentified tableware"
	)
	assert(room:FindFirstChild("VisibleHearthFlame", true), "fire is visibly rendered, not only an invisible emitter")
	assert(room.StoneSurround.Material == room.RoomFloor.Material and room.StoneSurround.Color == room.RoomFloor.Color, "surround uses the same floor palette")
	local board = room:FindFirstChild("GuildRecordBoard")
	if kind == "guild" then
		assert(board and board.RecordScreen.CFrame.Position.X > 0 and board.RecordScreen.CFrame.Position.Z < -30, "screen is in the upper-right")
		assert(
			board.RecordScreen.Color.G < 0.1 and board.RecordScreen.RecordDisplay.RecordTitle.TextColor3.G > 0.9,
			"black screen and green electronic lettering"
		)
	else
		assert(not board and not room:FindFirstChild("GuildBanner", true), "private room has neither record board nor flag")
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS paid sales off/free draws on/old receipts, thin intense gauge, enlarged chat and simplified matching rooms")
