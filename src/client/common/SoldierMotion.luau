--!strict
-- マントの揺れは各クライアントで描き、兵士ごとのサーバー通信を増やさない。
local RunService = game:GetService("RunService")
local Motion = {}
local started = false
function Motion.start()
	if started then
		return
	end
	started = true
	local joints: { [Motor6D]: { root: BasePart, phase: number } } = {}
	local function discover(item: Instance)
		if not item:IsA("Motor6D") or not item.Name:match("^SoldierCapeJoint%d$") then
			return
		end
		local model = item:FindFirstAncestorOfClass("Model")
		local root = model and model:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			joints[item] = { root = root, phase = tonumber(item.Name:sub(-1)) or 1 }
		end
	end
	for _, item in workspace:GetDescendants() do
		discover(item)
	end
	workspace.DescendantAdded:Connect(discover)
	RunService.PreSimulation:Connect(function()
		local t = os.clock()
		for joint, info in joints do
			if not joint.Parent or not info.root.Parent then
				joints[joint] = nil
				continue
			end
			local speed = math.min(info.root.AssemblyLinearVelocity.Magnitude / 16, 1)
			local swing = math.sin(t * (2.2 + speed * 4) - info.phase * 0.65)
			joint.Transform = CFrame.Angles(0.05 + speed * 0.2 + swing * (0.025 + speed * 0.07), 0, math.sin(t * 1.6 + info.phase) * 0.025)
		end
	end)
end
return Motion
