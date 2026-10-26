--!strict
-- 検査済みの無料素材を、床面を基準に飾る。戦闘の当たり判定には使わない。
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ArtAssets = {}

function ArtAssets.place(parent: Instance, name: string, floor: CFrame): Model?
	local library = ReplicatedStorage:FindFirstChild("ArtAssets")
	local template = library and library:FindFirstChild(name)
	if not template or not template:IsA("Model") then
		return nil
	end
	local model = template:Clone()
	local bounds, size = model:GetBoundingBox()
	local pivot = model:GetPivot()
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
		end
	end
	model:PivotTo(floor * CFrame.new(0, size.Y / 2, 0) * bounds:ToObjectSpace(pivot))
	model.Parent = parent
	return model
end

return ArtAssets
