--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local player = rt:addPlayer("StartAndCapture")
player:LoadCharacterAsync()
player:SetAttribute("GuildId", "OUR_GUILD")
local ctx = rt:createClient(player)
local sounds = {}
local sfx = rt:require(ctx, rep.ClientCommon.Sfx)
local fx = rt:require(ctx, rep.ClientCommon.Fx)
sfx.play = function(name)
	table.insert(sounds, name)
end
fx.play = function(name)
	table.insert(sounds, name)
end
rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.Hud).start()
net.event("Feed"):FireClient(player, { t = "announce", key = "announce.start" })
rt:run(0.05)
local mark = ctx.playerGui:FindFirstChild("BattleStartMark", true)
assert(mark and mark.Visible and mark.Text == "⚔️", "戦闘開始に交差剣を表示する")
assert(not mark.Active and not mark.Selectable, "開始マークは操作を奪わない")
assert(#sounds == 2 and sounds[1] == "battleStart" and sounds[2] == "thud", "開始は重ねた金属音で通知する")
local count = #sounds
-- 11/28ユーザー（#440）：城取得は画面中央に大きく出し、音も鳴らす（前の電子音ではない）。
local splash = ctx.playerGui:FindFirstChild("CaptureSplash", true)
for _, case in { { "OUR_GUILD", "captureWin", "城を奪った！" }, { "THEIR_GUILD", "captureLoss", "Guild Name が城を落とした！" } } do
	net.event("Feed"):FireClient(player, { t = "capture", guildId = case[1], guild = "Guild Name", by = "Soldier" })
	rt:run(0.05)
	assert(sounds[count + 1] == case[2] and #sounds == count + 2, "城取得の音を重ねて鳴らす: " .. case[2])
	assert(not table.find(sounds, "rbxasset://sounds/electronicpingshort.wav", count + 1), "前の電子音は使わない")
	count = #sounds
	assert(splash and splash.Visible and splash.Title.Text == case[3], "城取得を画面中央に大きく出す: " .. splash.Title.Text)
	assert(splash.Sub.Text:find("Guild Name", 1, true) and splash.Note.Visible == (case[1] ~= "OUR_GUILD"), "新しい城主と、戻された人への案内")
	assert(not splash.Active, "城取得の表示は操作を奪わない")
	assert(not mark.Visible, "城取得のバナーに開始マークを残さない")
end
rt:run(4.5)
assert(not splash.Visible, "城取得の表示は数秒で消える")
net.event("Feed"):FireClient(player, { t = "announce", key = "announce.start" })
rt:run(3)
assert(not mark.Visible, "開始マークは一時表示する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 戦闘開始の交差剣・金属音、城取得の大きな表示と音（#440）、操作を奪わない")
