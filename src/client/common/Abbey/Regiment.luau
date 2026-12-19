--!nonstrict
-- Replace only the visuals on guards. Keep the server rig, cape, joints and hit boxes.
local Atelier = require(script.Parent.Atelier)
local Regiment = {}
local pieces = { Head = "sallet", UpperTorso = "cuirass", LowerTorso = "fauld" }
local scales = { cuirass = Vector3.new(1, 1, 0.74), fauld = Vector3.new(0.93, 1, 0.7), cuisses = Vector3.new(0.91, 1, 0.92) }
for _, side in { "Left", "Right" } do
	for limb, model in { UpperArm = "pauldron", LowerArm = "vambrace", Hand = "gauntlet", UpperLeg = "cuisses", LowerLeg = "greave", Foot = "sabaton" } do
		pieces[side .. limb] = model
	end
end
local function cover(p, model)
	if
		p:IsA("BasePart")
			and (p.Parent == model and (pieces[p.Name] or p.Name:match("^Soldier") and not p.Name:match("^SoldierCape")) or p:FindFirstAncestorOfClass(
				"Accessory"
			))
		or (p:IsA("Decal") and p.Parent == model:FindFirstChild("Head"))
	then
		p.Transparency = 1
	end
end
local function dress(model)
	if not model.Parent or not model:GetAttribute("GuardNumber") or model:FindFirstChild("FieldArmour") then
		return
	end
	local a = Atelier.new()
	a.group.Name = "FieldArmour"
	local joints = {}
	for limb, mesh in pieces do
		local part = model:WaitForChild(limb, 3)
		if not part or not part:IsA("BasePart") then
			a.group:Destroy()
			return
		end
		local plate = a:place(mesh, part.CFrame, scales[mesh])
		plate.Massless, plate.Anchored = true, false
		joints[plate] = { part, part.CFrame:ToObjectSpace(plate.CFrame) }
	end
	if not model.Parent or model:FindFirstChild("FieldArmour") then
		a.group:Destroy()
		return
	end
	-- Geometry compilation yields. Attach at the current pose, not the pose before loading.
	for plate, link in joints do
		local body = link[1]
		if not body.Parent then
			a.group:Destroy()
			return
		end
		plate.CFrame = body.CFrame * link[2]
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1, weld.Parent = body, plate, plate
	end
	for _, p in model:GetDescendants() do
		cover(p, model)
	end
	a.group.Parent = model
	model.DescendantAdded:Connect(function(p)
		cover(p, model)
	end)
	require(script.Parent.Parent.StealthView).apply(model)
end
function Regiment.start()
	local loading = false
	local disabled = false
	local function watch(tag)
		if tag.Name ~= "GuildTag" or not tag:IsA("BillboardGui") then
			return
		end
		local model = tag:FindFirstAncestorOfClass("Model")
		if not model or not model:GetAttribute("GuardNumber") then
			return
		end
		task.spawn(function()
			-- Compile once even when an entire regiment replicates in one frame.
			while loading and model.Parent do
				task.wait(0.12)
			end
			if disabled or not model.Parent then
				return
			end
			loading = true
			local ok, reason = pcall(dress, model)
			loading = false
			if not ok then
				disabled = true
				warn("V2 guard fallback", reason)
			end
		end)
	end
	workspace.DescendantAdded:Connect(watch)
	for _, p in workspace:GetDescendants() do
		watch(p)
	end
end
return Regiment
