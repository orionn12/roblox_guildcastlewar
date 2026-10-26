--!strict
-- Original CC0 meshes imported through Studio; source archives and licenses are in assets/packs.
local Rep = game:GetService("ReplicatedStorage")
local Scenery = {}
function Scenery.lobby(parent: Instance)
	local library = Rep:FindFirstChild("ArtAssets")
	local templates = library and library:FindFirstChild("ApprovedSets")
	if not templates then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name, folder.Parent = "ApprovedPackScenery", parent
	local function place(name: string, position: Vector3, scale: number, yaw: number?)
		local template = templates:FindFirstChild(name)
		if not template or not template:IsA("BasePart") then
			return
		end
		local part = template:Clone()
		part.Size *= scale
		part.CFrame = CFrame.new(position + Vector3.new(0, part.Size.Y / 2, 0)) * CFrame.Angles(0, yaw or 0, 0)
		part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, false
		part.Parent = folder
	end
	for _, side in { -1, 1 } do
		for _, z in { -145, -29, 87, 203 } do
			place("TownLantern", Vector3.new(side * 59, 0, z - 19), 4)
		end
	end
end
return Scenery
