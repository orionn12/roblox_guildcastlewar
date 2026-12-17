--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local player = rt:addPlayer("PlusViewer")
rt:run(0.5)
local calls, recipient = 0, nil
rt.services.MarketplaceService.PromptRobloxSubscriptionPurchase = function(_, p)
	calls += 1
	recipient = p
end
local ctx = rt:createClient(player)
local rep = rt.game.ReplicatedStorage
local client = rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient
local state = rt:require(ctx, client.State)
state.profile = rt:invokeServer("LobbyRequest", player, "getState").profile
state.board = {}
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local screen = ui.screen("PlusOfferTest")
rt:require(ctx, client.JournalPanel).open(screen, "quests")
local locale = rt:require(ctx, rep.Shared.Locale)
for _, child in screen:GetDescendants() do
	if child:IsA("TextLabel") then
		assert(
			child.Text ~= locale.t("board.dailyWinAvailable") and child.Text ~= locale.t("board.dailyWinClaimed"),
			"支給されない旧初勝利ボーナスを案内しない"
		)
	end
end
local note = screen:FindFirstChild("PlusBonusNote", true)
local daily = screen:FindFirstChild("DailyFirstBattle", true)
assert(note.Font == ui.Theme.bold and daily.LayoutOrder > note.LayoutOrder, "Plusは太字、初出撃は一番下")
assert(daily.Text == "初出撃ボーナス\n未取得（お金2割増し）", "初出撃は他のクエストと同じ2行")
local join = screen:FindFirstChild("RobloxPlusJoin", true)
assert(join and join.Selectable and screen:FindFirstChild("PlusBonusNote", true), "board offers Plus with its battle benefit")
rt:click(join)
assert(calls == 1 and recipient == player, "only explicit button activation opens the official subscription prompt")
local guiService = ctx.values.game:GetService("GuiService")
local oldTenFoot = guiService.IsTenFootInterface
guiService.IsTenFootInterface = function()
	return true
end
state.Changed:Fire("profile")
rt:run(0.2)
assert(
	not screen:FindFirstChild("RobloxPlusJoin", true) and not screen:FindFirstChild("PlusBonusNote", true),
	"console never offers unsupported subscription purchase"
)
guiService.IsTenFootInterface = oldTenFoot
state.profile.hasRobloxPlus = true
state.Changed:Fire("profile")
rt:run(0.2)
assert(not screen:FindFirstChild("RobloxPlusJoin", true), "membership change updates the open board")
assert(calls == 1, "a membership refresh never launches a purchase prompt")
local config = rt.requireInstance(rep.Shared.Config)
config.PaidGachaEnabled = true -- isolated pricing-preview test, production remains disabled
local preview = rt:require(ctx, rep.Shared.Config)
assert(preview.Products.GachaOnce.productId == 0 and not preview.PaidGachaEnabled, "V2は商品未登録で開始する")
preview.PaidGachaEnabled = true
config.Products.GachaOnce.productId, preview.Products.GachaOnce.productId = 12345, 12345
state.profile.canBuyGold = true
rt.services.MarketplaceService.GetProductInfoAsync = function()
	return { PriceInRobux = 8 }
end
ui.closePanels(screen)
rt:require(ctx, client.GachaPanel).open(screen)
rt:run(0.1)
assert(screen:FindFirstChild("PaidDrawButton", true).Text:find("8 Robux", 1, true), "paid draw displays the current player-specific Roblox price")
ui.closePanels(screen)
rt.services.MarketplaceService.GetProductInfoAsync = function()
	error("pricing unavailable")
end
rt:require(ctx, client.GachaPanel).open(screen)
rt:run(0.1)
assert(screen:FindFirstChild("PaidDrawButton", true).Text:find("価格を確認", 1, true), "missing price never displays a hard-coded incorrect amount")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS Plus benefit text, explicit official subscription prompt and live membership refresh; no actual purchase")
