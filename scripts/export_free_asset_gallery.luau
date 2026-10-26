-- Audited candidate templates are kept outside production until the user chooses them.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
-- The standalone gallery survives removing candidate objects from the game review.
local game = roblox.deserializePlace(fs.readFile("assets/candidates/FreeAssetGallery.rbxl"))
local gallery = game:GetService("Workspace"):FindFirstChild("CodexFreeAssetGallery")
assert(gallery, "The standalone audited asset gallery is missing")
fs.writeDir("assets/candidates")
local specs = {
	{ source = "Medieval Well", name = "WellStone", id = "12194196717" },
	{ source = "Medieval Well Alternative", name = "WellRustic", id = "5003065513" },
}
for _, spec in specs do
	local model = gallery:FindFirstChild(spec.source):Clone()
	model.Name = spec.name
	model:SetAttribute("SourceAssetId", spec.id)
	model:SetAttribute("SourceStoreUrl", "https://create.roblox.com/store/asset/" .. spec.id)
	model:SetAttribute("FreeCheckedOn", "2026-10-10")
	model:SetAttribute("CandidateOnly", true)
	local parts = 0
	for _, item in model:GetDescendants() do
		assert(not item:IsA("LuaSourceContainer") and not item:IsA("Camera") and not item:IsA("JointInstance"), "Unexpected executable or unused object")
		if item:IsA("BasePart") then
			parts += 1
			assert(item.Anchored and not item.CanCollide and not item.CanTouch and not item.CanQuery, "Candidate must not affect gameplay")
		end
	end
	-- Preserve Studio's audited model pivot and union geometry without invoking mock methods.
	fs.writeFile("assets/candidates/" .. spec.name .. ".rbxm", roblox.serializeModel({ model }))
	print(spec.name .. ": " .. parts .. " parts, free and script-free")
end
local preview = roblox.Instance.new("DataModel")
gallery:Clone().Parent = preview:GetService("Workspace")
for _, item in game:GetService("Lighting"):GetChildren() do
	item:Clone().Parent = preview:GetService("Lighting")
end
fs.writeFile("build/FreeAssetGallery_20261010.rbxl", roblox.serializePlace(preview))
