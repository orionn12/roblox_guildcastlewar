local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local p = rt:addPlayer("Listener")
local ctx = rt:createClient(p)
-- Use an actual container so the lifecycle can be checked without playing audio.
local soundService = roblox.Instance.new("Folder")
local originalGame = ctx.values.game
ctx.values.game = setmetatable({
	GetService = function(_, name)
		return if name == "SoundService" then soundService else originalGame:GetService(name)
	end,
}, { __index = originalGame })
local common = rt.game:GetService("ReplicatedStorage").ClientCommon
local music = rt:require(ctx, common.Music)
local settings = rt:require(ctx, common.ClientSettings)
local waterAudio = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.EnvironmentalAudio)
local basin = roblox.Instance.new("Part")
basin.Parent = rt.workspace
waterAudio.water(basin)
waterAudio.water(basin)
assert(#basin:GetChildren() == 1, "Repeated world setup cannot duplicate a water emitter")
local fountain = basin.WaterAudio_1.WaterAmbience
music.start("lobby")
assert(fountain.Volume > 0 and fountain.Looped, "Existing fountain joins the ambience mix")
assert(#soundService:GetChildren() == 2, "Lobby has one track and one ambience")
local old = soundService.BGM
music.start("lobby")
assert(soundService.BGM == old and #soundService:GetChildren() == 2, "Repeated start does not duplicate audio")
music.start("battle")
assert(old.Parent == nil and #soundService:GetChildren() == 2, "Studio transition removes lobby sounds")
local previous = soundService.BGM.SoundId
local valid = false
for _, id in music.BattlePlaylist do
	if previous == "rbxassetid://" .. id then
		valid = true
	end
end
assert(valid, "Battle randomly selects from the playlist")
soundService.BGM.Ended:Fire()
rt:run(0.1)
assert(soundService.BGM.SoundId ~= previous, "Completed track advances without an immediate repeat")
music.start("rooms")
assert(soundService.BGM.SoundId == "rbxassetid://93176902923482", "Social room changes to calm music")
music.start("battle")
assert(soundService.Ambience.SoundId == "rbxassetid://9116258071", "Battle uses free wind ambience")
local canal = roblox.Instance.new("Part")
canal.Parent = rt.workspace
waterAudio.water(canal, 356)
-- Lune does not emit ancestry events when Parent changes; reproduce Roblox's event.
for _, item in canal:GetDescendants() do
	if item:IsA("Sound") then
		rt.workspace.DescendantAdded:Fire(item)
	end
end
rt:run(0.1)
local stream = canal.WaterAudio_1.WaterAmbience
assert(stream.Volume > 0 and stream.RollOffMaxDistance == 50, "New battle water joins the spatial mix")
settings.get().music = 0
settings.Changed:Fire()
assert(soundService.BGM.Volume == 0 and soundService.Ambience.Volume == 0, "Music setting mutes both sounds")
assert(fountain.Volume == 0 and stream.Volume == 0, "Music setting also mutes world water sounds")
basin:Destroy()
settings.Changed:Fire()
assert(canal.WaterAudio_1.WaterAmbience.Volume == 0, "Destroyed lobby water does not disturb battle audio")
music.start("unknown")
assert(#soundService:GetChildren() == 2, "Unknown place retains current audio")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS music: idempotence, lobby-to-battle transition, ambience and mute")
