--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local player = rt:addPlayer("LightWatcher")
player:LoadCharacterAsync()
local ctx = rt:createClient(player)
local folder = R.Instance.new("Folder")
folder.Parent = rt.workspace
local light = rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.SymbolShatterLight)
local update = light.create(folder, R.CFrame.new(0, 5, 0), R.Color3.fromRGB(200, 60, 60))
local anchor = folder.ShatterLight
local ray = assert(anchor:FindFirstChild("SpectrumRay"))
local ring = assert(anchor:FindFirstChild("BurstRing"))
local flash = folder.WhiteFlash
local count = #folder:GetDescendants()
assert(count < 320, "bounded light geometry")
for _, p in folder:GetDescendants() do
	if p:IsA("BasePart") then
		assert(not p.CanCollide and not p.CanTouch and not p.CanQuery, "cosmetics cannot alter hits or movement")
	end
end
update("crack", 0.8)
assert(not ray.Enabled and flash.Transparency == 1, "no explosion before the crack finishes")
update("burst", 0.01)
assert(ray.Enabled and ring.Enabled and flash.Transparency < 0.3, "one white flash with spectrum rays and rings")
local near = ray.Attachment1.Position.Magnitude
update("burst", 0.15)
assert(ray.Attachment1.Position.Magnitude > near, "destruction travels outward")
update("burst", 0.2)
assert(flash.Transparency == 1, "white flash lasts less than 0.2 seconds")
update("hang", 0)
assert(not ray.Enabled and not ring.Enabled and flash.Transparency == 1, "no repeated flashing")
update("gather", 0.15)
local far = ray.Attachment1.Position.Magnitude
assert(ray.Enabled and not ring.Enabled and flash.Transparency == 1, "gather without rings or flash")
update("gather", 0.8)
assert(ray.Attachment1.Position.Magnitude < far, "reconstruction converges toward the crystal")
update("settle", 0.5)
assert(not ray.Enabled and not ring.Enabled, "quiet finish")
assert(#folder:GetDescendants() == count, "frames do not allocate more instances")
folder:Destroy()
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS symbol light: outward spectrum flash, inward ring-free gather, bounded non-colliding geometry")
