--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local p = rt:addPlayer("VoiceUi")
local ctx = rt:createClient(p)
local voice = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.VoiceClient)
local parent = R.Instance.new("Frame")
parent.Parent = p.PlayerGui
voice.buttons(parent, 1)
assert(#parent:GetChildren() >= 2, "fixed ally voice explanation is visible")
for _, item in parent:GetDescendants() do
	assert(not item:IsA("TextButton"), "no alternate voice destination button")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS fixed ally voice settings without channel switching")
