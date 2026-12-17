--!strict
local Runtime = require("./sim/Runtime")
local process = require("@lune/process")
local rt = Runtime.new({ live = true, jobId = "gift-rewards" })
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local rep = rt.game.ReplicatedStorage
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
local quests = rt.requireInstance(rep.Shared.Quests)
local function client(player)
	local ctx = rt:createClient(player, { touch = process.args[1] == "phone" })
	ctx.uis.GamepadEnabled = process.args[1] == "pad"
	if process.args[1] == "pad" then
		ctx.uis.KeyboardEnabled, ctx.uis.MouseEnabled = false, false
	end
	rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
	rt:run(1)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	return ctx, ctx.playerGui.LobbyUi
end
local newcomer = rt:addPlayer("Newcomer")
rt:run(1)
local ctx, screen = client(newcomer)
rt:click(screen:FindFirstChild("Starter_mage", true))
rt:run(0.5)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(screen:FindFirstChild("GiftChest", true) and screen:FindFirstChild("GiftConfetti", true), "welcome gift has chest and celebration")
assert(
	screen:FindFirstChild("CelebrationGlow", true) and not screen:FindFirstChild("GiftRay", true),
	"お祝いの光は線ではなくにじみで表示する"
)
assert(not screen:FindFirstChild("TutorialDeploy", true), "gift comes before welcome instructions")
if process.args[1] == "pad" then
	assert(
		ctx.values.game:GetService("GuiService").SelectedObject == screen:FindFirstChild("GiftAccept", true),
		"controller focus moves to the gift acceptance button"
	)
end
local originalGold = store.get(newcomer).gold.free
local settings = rt.requireInstance(rep.Shared.Settings).default()
settings.language = "en"
ctx.values.game:GetService("Players").LocalPlayer:SetAttribute("Settings", require("@lune/serde").encode("json", settings))
rt:run(0.2)
assert(screen:FindFirstChild("GiftAccept", true).Text == "Accept gift", "late saved English updates the open gift acceptance button")
assert(screen:FindFirstChild("GiftAmount", true).Text:find("GOLD", 1, true), "late saved English updates the open gift amount")
assert(screen:FindFirstChild("GiftMessage", true).Text == "A welcome gift: gold for 15 gacha pulls!", "late saved English updates the open welcome message")
rt:click(screen:FindFirstChild("GiftAccept", true))
rt:run(0.5)
assert(store.get(newcomer).starterGiftSeen and store.get(newcomer).gold.free == originalGold, "acknowledgement is saved without awarding starter gold twice")
assert(screen:FindFirstChild("TutorialDeploy", true), "welcome instructions follow the gift")
local returning = rt:addPlayer("Returning")
rt:run(0.5)
local awarded = 0
store.update(returning, function(d)
	store.chooseStarter(d, "warrior")
	d.tutorialDone, d.starterGiftSeen = true, true
	d.quests, awarded = quests.apply(d.quests, rt.baseTime, "gift-match", { matches = 1, contribution = 100 })
	d.gold.free += awarded
end)
local earned = store.get(returning).gold.free
local returnCtx, returnScreen = client(returning)
assert(awarded == 200 and returnScreen:FindFirstChild("GiftAccept", true), "return to lobby displays completed quest gifts")
assert(returnScreen:FindFirstChild("GiftAmount", true).Text:find("200", 1, true), "gift displays the awarded amount")
returnCtx.values.game:GetService("Players").LocalPlayer:SetAttribute("Settings", require("@lune/serde").encode("json", settings))
rt:run(0.2)
local giftWindow = returnScreen:FindFirstChild("GiftCelebration", true)
assert(giftWindow:FindFirstChild("PanelTitle", true).Text == "QUEST COMPLETE!", "late English updates the quest title")
assert(returnScreen:FindFirstChild("GiftMessage", true).Text == "A special gift for your achievements!", "late English updates quest message")
assert(not returnScreen:FindFirstChild("GiftDetail", true).Text:find("[\227-\233]"), "late English updates quest counts")
assert(store.get(returning).gold.free == earned and store.get(returning).quests.pendingGold == 200, "language refresh does not acknowledge or award gifts")
assert(not rt:invokeServer("LobbyRequest", returning, "questGiftSeen", "forged").ok, "forged acknowledgement is rejected")
assert(store.get(returning).quests.pendingGold == 200, "invalid acknowledgement keeps the pending presentation")
local save = store.save
store.save = function(player, ...)
	if player == returning then
		return false
	end
	return save(player, ...)
end
rt:click(returnScreen:FindFirstChild("GiftAccept", true))
rt:run(0.5)
assert(
	returnScreen:FindFirstChild("GiftAccept", true) and store.get(returning).quests.pendingGold == 200,
	"failed persistence keeps the gift available for retry"
)
assert(store.get(returning).gold.free == earned, "failed acknowledgement cannot alter currency")
store.save = save
rt:click(returnScreen:FindFirstChild("GiftAccept", true))
rt:run(0.5)
assert(store.get(returning).quests.pendingGold == 0 and store.get(returning).gold.free == earned, "quest acknowledgement never awards currency again")
assert(not rt:invokeServer("LobbyRequest", returning, "questGiftSeen", "gift-match").ok, "duplicate acknowledgement is rejected")
assert(not returnScreen:FindFirstChild("GiftCelebration", true), "accepted quest gift closes")
local state = rt:require(returnCtx, rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient.State)
state.refresh()
rt:run(0.2)
assert(not returnScreen:FindFirstChild("GiftCelebration", true), "profile refresh does not replay an acknowledged gift")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS welcome gift ordering, saved acknowledgement, quest return celebration, forged/duplicate rejection and no duplicate gold", process.args[1])
