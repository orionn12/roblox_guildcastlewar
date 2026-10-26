-- Preserve Studio-audited geometry, including unions, in reproducible source assets.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local roots = roblox.deserializeModel(fs.readFile("build/ShowcaseAudit_20261020.rbxm"))
assert(#roots == 1 and roots[1]:IsA("Folder"), "audited folder")
fs.writeDir("assets/showcase")
local ids = { ShowcaseCastleWall = "87237849603582", ShowcaseMedievalHouse = "99107880233317" }
for _, model in roots[1]:GetChildren() do
	local id = ids[model.Name]
	assert(id and model:IsA("Model"), "registered candidate")
	local parts = 0
	for _, node in model:GetDescendants() do
		assert(
			not node:IsA("LuaSourceContainer") and not node:IsA("Camera") and not node:IsA("JointInstance") and not node:IsA("PackageLink"),
			"candidate audit"
		)
		if node:IsA("BasePart") then
			assert(node.Anchored and not node.CanCollide and not node.CanTouch and not node.CanQuery, "non-interactive candidate")
			parts += 1
		end
	end
	model:SetAttribute("SourceAssetId", id)
	model:SetAttribute("SourceStoreUrl", "https://create.roblox.com/store/asset/" .. id)
	model:SetAttribute("FreeCheckedOn", "2026-10-20")
	model:SetAttribute("CandidateOnly", true)
	fs.writeFile("assets/showcase/" .. model.Name .. ".rbxm", roblox.serializeModel({ model }))
	print(model.Name .. ": " .. parts .. " audited parts")
end
fs.writeFile("assets/showcase/WellRustic.rbxm", fs.readFile("assets/candidates/WellRustic.rbxm"))
