--!strict
local Runtime = require("./sim/Runtime")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local net = rt.requireInstance(shared.Net)
net.setup()
local player = rt:addPlayer("ShopViewer")
local ctx = rt:createClient(player, { touch = process.args[1] == "phone" })
if process.args[1] == "pad" then
	ctx.uis.GamepadEnabled = true
	ctx.uis.KeyboardEnabled = false
	ctx.uis.MouseEnabled = false
end
local gacha = rt.requireInstance(shared.Gacha)
net.func("LobbyRequest").OnServerInvoke = function(_, action)
	if action == "gachaInfo" then
		return { ok = true, pool = gacha.probabilities(gacha.pool()), duplicatePoints = 1 }
	elseif action == "exchangeInfo" then
		return { ok = true, catalog = gacha.catalog() }
	end
	error("navigation must not purchase anything: " .. action)
end
local common = rt.game.ReplicatedStorage.ClientCommon
local lobby = rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient
local ui = rt:require(ctx, common.Ui)
local screen = ui.screen("ShopTest")
rt:require(ctx, lobby.GachaPanel).open(screen)
local button = assert(screen:FindFirstChild("GachaRatesButton", true))
assert(button.Selectable, "rates heading can be selected by controller")
rt:click(button)
rt:run(0.2)
local rates = assert(screen:FindFirstChild("GachaRatesList", true))
-- Lune has no GUI layout engine; provide the readonly values Studio computes.
rates.AbsoluteCanvasSize, rates.AbsoluteSize = roblox.Vector2.new(720, 6000), roblox.Vector2.new(720, 400)
local count = 0
for _, child in rates:GetChildren() do
	if string.sub(child.Name, 1, 9) == "RateItem_" then
		count += 1
		assert(child:IsA("TextLabel") and not child.Selectable and child.TextWrapped, "results are plain readable text")
		assert(not rates:FindFirstChild("RateDetail_" .. string.sub(child.Name, 10)), "odds list contains no item descriptions")
	end
end
assert(count == #gacha.pool() and count == 91, "all released items are displayed")
assert(
	screen:FindFirstChild("GachaRatesNext", true).Selectable and screen:FindFirstChild("GachaRatesPrevious", true).Selectable,
	"controller can scroll without selecting an item"
)
rt:click(screen:FindFirstChild("GachaRatesNext", true))
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(rates.CanvasPosition.Y == 320, "controller scroll moves down through the plain list: " .. tostring(rates.CanvasPosition))
rt:click(screen:FindFirstChild("GachaRatesPrevious", true))
assert(rates.CanvasPosition.Y == 0, "controller can return to the start of the list")
ui.closePanels(screen)
rt:require(ctx, lobby.ExchangePanel).open(screen)
rt:run(0.2)
assert(screen:FindFirstChild("ExchangeChooseSkill", true), "exchange starts with categories")
assert(not screen:FindFirstChild("ExchangeSystem_onehand_sword", true), "weapon choices are initially hidden")
rt:click(screen:FindFirstChild("ExchangeChooseSkill", true))
rt:run(0.2)
rt:click(assert(screen:FindFirstChild("ExchangeSystem_onehand_sword", true)))
rt:run(0.2)
assert(screen:FindFirstChild("ExchangeBackWeapons", true), "weapon selection opens item list")
assert(not screen:FindFirstChild("ExchangeChooseSkill", true), "category is replaced by the chosen weapon's list")
rt:click(screen:FindFirstChild("ExchangeBackWeapons", true))
rt:run(0.2)
rt:click(assert(screen:FindFirstChild("ExchangeBackCategories", true)))
rt:run(0.2)
assert(screen:FindFirstChild("ExchangeChooseSkill", true), "back navigation restores categories")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS shop navigation: all 91 current rates as plain text, category/weapon hierarchy, no purchase during navigation")
