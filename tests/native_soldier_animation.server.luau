-- Local Studio only: the animation engine cannot be verified by Lune.
assert(game:GetService("RunService"):IsStudio() and game.PlaceId == 0, "local review only")
local Players = game:GetService("Players")
local animation = require(game.ServerScriptService.Battle.SoldierAnimation)
local floor = Instance.new("Part")
floor.Name = "NativeAnimationFloor"
floor.Anchored = true
floor.Size = Vector3.new(140, 1, 140)
floor.Position = Vector3.new(150, 0, 60)
floor.Parent = workspace
local function untilTrue(fn, message)
	local deadline = os.clock() + 12
	repeat
		if fn() then
			return
		end
		task.wait(0.1)
	until os.clock() > deadline
	error(message)
end
local function active(humanoid, id)
	for _, track in humanoid.Animator:GetPlayingAnimationTracks() do
		if track.Animation.AnimationId == `rbxassetid://{id}` and track.IsPlaying and track.Length > 0 then
			return track
		end
	end
	return nil
end
for generation = 1, 2 do
	local soldier = Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	soldier.Name = `NativeWalkingSoldier{generation}`
	soldier:PivotTo(CFrame.new(150, 5, 60))
	soldier.Parent = workspace
	soldier.HumanoidRootPart:SetNetworkOwner(nil)
	local humanoid = soldier.Humanoid
	animation.start(soldier)
	untilTrue(function()
		return active(humanoid, 507766666) ~= nil
	end, "idle asset must load and play")
	local origin = soldier.HumanoidRootPart.Position
	humanoid.WalkSpeed = 10
	humanoid:MoveTo(origin + Vector3.new(0, 0, -50))
	untilTrue(function()
		local walk = active(humanoid, 507777826)
		return walk and walk.Speed < 1 and (soldier.HumanoidRootPart.Position - origin).Magnitude > 2
	end, "walking must follow actual movement at the configured speed")
	assert(humanoid.WalkSpeed == 10, "animation must not change movement speed")
	humanoid:MoveTo(soldier.HumanoidRootPart.Position)
	untilTrue(function()
		return active(humanoid, 507766666) ~= nil and not active(humanoid, 507777826)
	end, "stopping must return to idle")
	if generation == 1 then
		humanoid.Health = 0
		untilTrue(function()
			-- エンジンは停止済みトラックをフェードの一覧に残す場合がある。
			for _, track in humanoid.Animator:GetPlayingAnimationTracks() do
				if track.IsPlaying then
					return false
				end
			end
			return true
		end, "death must stop animation")
	end
	soldier:Destroy()
end
floor:Destroy()
workspace:SetAttribute("NativeSoldierAnimationResult", "PASS idle/walk/speed/stop/death/new spawn/destroy")
print("PASS native soldier animation")
