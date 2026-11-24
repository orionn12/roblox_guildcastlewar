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
for _, guild in { "OUR_GUILD", "THEIR_GUILD" } do
	net.event("Feed"):FireClient(player, { t = "capture", guildId = guild, guild = "Guild Name", by = "Soldier" })
	rt:run(0.05)
	assert(#sounds == count, "味方・敵どちらの城取得でも音を出さない")
	assert(not mark.Visible, "城取得のバナーに開始マークを残さない")
end
net.event("Feed"):FireClient(player, { t = "announce", key = "announce.start" })
rt:run(3)
assert(not mark.Visible, "開始マークは一時表示する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 戦闘開始の交差剣・金属音、両陣営の城取得は無音、操作を奪わない")
