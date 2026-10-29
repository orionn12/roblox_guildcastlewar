-- Audit persisted free models; scripts and interactive physics must never enter decoration templates.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

local expected = {
	MedievalFountain = { parts = 100, assetId = "1666042982" },
	HayWagon = { parts = 39, assetId = "834907081" },
	Barrel = { parts = 2, assetId = "13018691172" },
	WellStone = { parts = 12, assetId = "12194196717" },
	ApprovedSets = { parts = 10, class = "Folder", catalog = "assets/packs/catalog.json" },
	CastleFurniture = { parts = 36, class = "Folder", catalog = "assets/castle_refresh/catalog.json" },
	CastleFurnitureDetailed = { parts = 75, class = "Folder", catalog = "assets/castle_refresh/catalog.json" },
	CastleMaterials = { parts = 0, class = "Folder", catalog = "assets/castle_refresh/catalog.json" },
	CastleNature = { parts = 6, class = "Folder", catalog = "assets/castle_refresh/catalog.json" },
}
local audited = 0
for _, file in fs.readDir("assets/models") do
	if string.match(file, "%.rbxm$") then
		local instances = roblox.deserializeModel(fs.readFile("assets/models/" .. file))
		assert(#instances == 1, file .. " must contain one documented root")
		local model = instances[1]
		local spec = expected[model.Name]
		assert(spec, file .. " requires a documented audit")
		assert(model:IsA(spec.class or "Model"), file .. " root type changed")
		if spec.assetId then
			assert(model:GetAttribute("SourceAssetId") == spec.assetId, file .. " provenance is retained")
		else
			assert(fs.isFile(spec.catalog), file .. " requires its adopted-pack provenance catalog")
		end
		local parts = 0
		for _, d in model:GetDescendants() do
			assert(not d:IsA("LuaSourceContainer"), file .. " contains executable code")
			assert(not d:IsA("JointInstance") and not d:IsA("Camera"), file .. " contains unused rig/camera objects")
			if d:IsA("BasePart") then
				parts += 1
				assert(d.Anchored and not d.CanCollide and not d.CanTouch and not d.CanQuery, file .. " decoration must not affect gameplay")
			end
		end
		assert(parts == spec.parts, file .. " geometry changed and needs reinspection")
		audited += 1
	end
end
assert(audited == 9, "all nine documented templates and asset sets must be present")
for name, spec in
	{
		WellStone = { parts = 12, assetId = "12194196717" },
		WellRustic = { parts = 25, assetId = "5003065513" },
	}
do
	local models = roblox.deserializeModel(fs.readFile("assets/candidates/" .. name .. ".rbxm"))
	assert(#models == 1 and models[1].Name == name, "Candidate identity")
	local model = models[1]
	assert(model:GetAttribute("CandidateOnly") and model:GetAttribute("SourceAssetId") == spec.assetId, "Candidate provenance")
	local parts = 0
	for _, item in model:GetDescendants() do
		assert(
			not item:IsA("LuaSourceContainer") and not item:IsA("Camera") and not item:IsA("JointInstance"),
			"Candidate contains unused or executable objects"
		)
		if item:IsA("BasePart") then
			parts += 1
			assert(item.Anchored and not item.CanCollide and not item.CanTouch and not item.CanQuery, "Candidate collision")
		end
	end
	assert(parts == spec.parts, "Candidate geometry changed")
end
print("PASS persisted free assets: provenance, scripts, unused objects and collision flags")
