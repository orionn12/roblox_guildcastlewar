--!strict
-- 本番相当の予約・固定名簿・別チーム復帰・部外者排除。金銭と抽選の権利も検査する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new({ live = true, jobId = "castle-return" })
rt:mountProject("lobby.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local common = rt.game.ServerScriptService.Common
local store = rt.requireInstance(common.PlayerStore)
local post = rt.requireInstance(common.PostMatchLobby)
local bridge = rt.requireInstance(common.MatchBridge)
local a, b, outsider = rt:addPlayer("A"), rt:addPlayer("B"), rt:addPlayer("Outsider")
store.load(a)
store.load(b)
store.load(outsider)
local teams = {
	{ id = "al_1", name = "Alliance Flag", color = { 150, 60, 60 }, room = 1, flagGuildId = "g1" },
	{ id = "tmp_A", name = "Temporary A", color = { 60, 80, 150 }, room = 9 },
}
local info = post.create("match-return", { [tostring(a.UserId)] = "al_1", [tostring(b.UserId)] = "tmp_A" }, teams)
assert(info and bridge.getPostLobby(info.privateServerId).matchId == "match-return", "移動前に名簿をMemoryStoreへ保存")
post.setForTest(info)
assert(post.admit(a) and post.admit(b), "参加者は入室できる")
assert(a.Team ~= b.Team and a:GetAttribute("GuildId") == "al_1", "同盟・野良の元陣営を保持")
assert(not post.admit(outsider), "フレンド追従も名簿外は拒否")
assert(outsider.Parent == nil, "名簿外のプレイヤーを予約ロビーに残さない")
assert(a:GetAttribute("PostMatchLobby") and a:GetAttribute("SocialRoom"), "試合後ロビーと味方全体の所属を設定")
assert(a:GetAttribute("PostMatchRoom") == 1 and b:GetAttribute("PostMatchRoom") == 9, "Server admission assigns each participant's record room")
assert(a:GetAttribute("PostMatchId") == "match-return", "Room record is bound to this admitted match")
local psid = info.privateServerId
post.setForTest(nil)
assert(post.send({ a, b }, info), "参加者を同じ予約ロビーへ移動")
assert(bridge.getPostLobby(psid).members[tostring(a.UserId)] == "al_1", "入室後も固定名簿を維持")
bridge.removeBattle("") -- Studioの空IDはMemoryStoreに送らない

local buyer = rt:addPlayer("Buyer")
store.load(buyer)
local config = rt.requireInstance(shared.Config)
config.Products.GachaOnce.productId = 123
local monetization = rt.requireInstance(rt.game.ServerScriptService.Lobby.Monetization)
monetization.start()
local wallet = store.get(buyer).gold.free
local receipt = { PlayerId = buyer.UserId, ProductId = 123, PurchaseId = "direct-one" }
local function awards(): number
	local data = store.get(buyer)
	local n = data.points / config.Gacha.DuplicatePoints
	for _ in data.items do
		n += 1
	end
	return n
end
local n = awards()
assert(rt.services.MarketplaceService.ProcessReceipt(receipt) == roblox.Enum.ProductPurchaseDecision.PurchaseGranted, "購入結果を保存して確定")
assert(awards() == n + 1 and store.get(buyer).gold.free == wallet and store.get(buyer).gold.paid == 0, "購入は通貨を付けず直接1抽選")
assert(
	rt.services.MarketplaceService.ProcessReceipt(receipt) == roblox.Enum.ProductPurchaseDecision.PurchaseGranted and awards() == n + 1,
	"再送で結果を重複付与しない"
)
config.Products.GachaEleven.productId = 124
local beforeBundle = awards()
local bundle = { PlayerId = buyer.UserId, ProductId = 124, PurchaseId = "direct-eleven" }
assert(rt.services.MarketplaceService.ProcessReceipt(bundle) == roblox.Enum.ProductPurchaseDecision.PurchaseGranted, "bundle receipt granted durably")
assert(awards() == beforeBundle + 11, "bundle grants exactly eleven draws, including duplicate points")
assert(rt.services.MarketplaceService.ProcessReceipt(bundle) == roblox.Enum.ProductPurchaseDecision.PurchaseGranted, "bundle receipt granted durably")
assert(awards() == beforeBundle + 11, "bundle receipt replay never grants again")
local restricted = rt:addPlayer("Restricted")
store.load(restricted)
rt.options.paidRandomRestricted = true
assert(not monetization.canBuy(restricted), "制限対象には販売しない")
receipt.PlayerId, receipt.PurchaseId = restricted.UserId, "restricted-receipt"
assert(
	rt.services.MarketplaceService.ProcessReceipt(receipt) == roblox.Enum.ProductPurchaseDecision.NotProcessedYet and #store.get(restricted).receipts == 0,
	"制限変更時は結果を抽選せず未確定として保持"
)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS reserved castle lobby roster/team/rejection; direct paid draw/persistence/dedup/policy")
