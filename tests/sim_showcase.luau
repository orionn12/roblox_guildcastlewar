--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "showcase-ui" })
rt:mountProject("lobby.project.json")
local fs, roblox = require("@lune/fs"), require("@lune/roblox")
for _, spec in { { "assets/models", "ArtAssets" }, { "assets/showcase", "ShowcaseAssets" } } do
	for _, file in fs.readDir(spec[1]) do
		if string.match(file, "%.rbxm$") then
			for _, model in roblox.deserializeModel(fs.readFile(spec[1] .. "/" .. file)) do
				model.Parent = rt.game.ReplicatedStorage[spec[2]]
			end
		end
	end
end
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
rt.requireInstance(rt.game.ServerScriptService.Common.OperationsService).start()
local owner = rt:addPlayer("Owner", function(p)
	p.UserId = 9704392268
end)
owner:LoadCharacterAsync()
owner:SetAttribute("PrivateDebugAccess", true)
local ctx = rt:createClient(owner)
rt:spawn(function()
	rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient.AdminRoomClient).start()
end)
rt:run(3)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
local scene = rt.workspace:FindFirstChild("AdminRoomLocal")
local exitStand = scene and scene:FindFirstChild("admin.exit")
local exitPrompt = exitStand and exitStand:FindFirstChildOfClass("ProximityPrompt")
local exitBillboard = exitStand and exitStand:FindFirstChildOfClass("BillboardGui")
assert(exitStand and exitPrompt and exitBillboard, "admin exit station has prompt and overhead sign")
assert(exitBillboard.StudsOffsetWorldSpace.Y >= 6 and exitBillboard.Enabled, "overhead sign is raised above station")
exitPrompt.PromptShown:Fire()
assert(not exitBillboard.Enabled, "overhead sign hides while proximity prompt is shown so they never overlap")
exitPrompt.PromptHidden:Fire()
assert(exitBillboard.Enabled, "overhead sign returns when proximity prompt hides")
local gallery = scene and scene:FindFirstChild("AssetShowcase")
assert(gallery, "private showcase exists")
local catalog = rt.requireInstance(shared.ShowcaseCatalog)
-- 2026-10-20 会社：候補ごとに「採用したらどこに使う予定か」を書く
for _, item in catalog.list do
	assert(catalog.use(item, "ja") ~= "" and catalog.use(item, "en") ~= "", "使う予定の場所: " .. item.id)
end
local count = 0
for _, candidate in catalog.list do
	local stand = gallery:FindFirstChild(candidate.id)
	assert(stand and stand:FindFirstChildOfClass("ProximityPrompt"), candidate.id .. " has a gamepad review prompt")
	assert(rt.requireInstance(shared.AdminLayout).contains(stand.CFrame.Position), "all displays remain within private floor")
	assert(stand.CFrame.Position.X > rt.requireInstance(shared.AdminLayout).Center.X, "gallery stays entirely on the right")
	assert(stand.CandidateLabel.CandidateUse.TextSize >= 22, "planned-use labels remain readable")
	count += 1
end
assert(count == 3 and not gallery:FindFirstChild("ShowcaseCastleWall"), "old single-asset exhibits are cleared")
for _, item in catalog.list do
	assert(item.kind == "pack" and item.count >= 60 and item.license == "CC0" and item.previewLocal, "cohesive free sets only")
end
local stand = gallery:FindFirstChild("pack_medieval_village")
stand:FindFirstChildOfClass("ProximityPrompt").Triggered:Fire(owner)
rt:run(0.3)
local adopt = ctx.playerGui:FindFirstChild("Review_adopt", true)
assert(adopt and adopt.Selectable, "review supports controller selection")
rt:click(adopt)
rt:run(0.3)
assert(
	rt.requireInstance(rt.game.ServerScriptService.Common.OperationsStore).reviews().reviews.pack_medieval_village.status == "adopt",
	"review UI saves the chosen candidate"
)
for _, node in gallery:GetDescendants() do
	assert(
		not node:IsA("LuaSourceContainer") and not node:IsA("PackageLink") and not node:IsA("RemoteEvent") and not node:IsA("RemoteFunction"),
		"candidate cannot contain executable or remote objects"
	)
	if node:IsA("BasePart") then
		assert(node.Anchored and not node.CanCollide and not node.CanTouch and not node.CanQuery, "showcase geometry cannot interfere with gameplay")
	end
end
owner:SetAttribute("PrivateDebugAccess", false)
rt:run(0.3)
assert(not rt.workspace:FindFirstChild("AdminRoomLocal"), "private scene is removed when access is lost")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS showcase: 3 free asset pack proposals, no obsolete exhibits, private bounds, controller review and cleanup")
