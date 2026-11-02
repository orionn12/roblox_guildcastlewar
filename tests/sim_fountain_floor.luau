--!strict
local Runtime = require("./sim/Runtime")
local R, fs = require("@lune/roblox"), require("@lune/fs")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local template = R.deserializeModel(fs.readFile("assets/models/MedievalFountain.rbxm"))[1]
template.Parent = rt.game.ReplicatedStorage.ArtAssets
-- 原点以外のピボットを実際に使わせ、単に原点を床に置く実装では通らない検査にする。
local highest
for _, part in template:GetDescendants() do
	if part:IsA("BasePart") and (not highest or part.CFrame.Position.Y > highest.CFrame.Position.Y) then
		highest = part
	end
end
template.PrimaryPart = highest
local parent = R.Instance.new("Folder")
parent.Parent = rt.workspace
local floor = R.Vector3.new(12, 7, -5)
rt.requireInstance(rt.game.ServerScriptService.Common.WorldStyle).fountain(parent, floor)
local model = parent.CastleFountain
local bounds, size = model:GetBoundingBox()
assert(math.abs(bounds.Position.Y - size.Y / 2 - floor.Y) < 0.01, "素材のピボット位置に関係なく噴水底面を床にそろえる")
local water = model:FindFirstChild("WaterRipples1", true).Parent
assert(water.CFrame.Position.Y > floor.Y + 1, "水盤の水面を床の上に出す")
for _, name in { "RestoredFlower1", "RestoredFlower2" } do
	local flower = model[name]
	assert(#flower:GetChildren() == 9, "2か所の花はそれぞれ9枚の花びらで補完")
	for _, petal in flower:GetChildren() do
		assert(math.abs(petal.CFrame.Position.Y - water.CFrame.Position.Y) < 1.5, "花だけが水盤から高く浮かない")
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 噴水：非原点ピボットでも底面接地・水面露出・補完花の高さと9枚の花びら")
