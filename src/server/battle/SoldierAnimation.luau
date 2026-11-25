--!strict
-- NPC の Animate LocalScript は実行されないため、サーバーから全員へ歩行を複製する。
local SoldierAnimation = {}

function SoldierAnimation.start(model: Model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		local created = Instance.new("Animator")
		created.Parent = humanoid
		animator = created
	end
	local tracks: { AnimationTrack } = {}
	local connections: { RBXScriptConnection } = {}
	local cleaned = false
	local function cleanup()
		if cleaned then
			return
		end
		cleaned = true
		for _, connection in connections do
			connection:Disconnect()
		end
		for _, track in tracks do
			track:Stop(0)
			track:Destroy()
		end
	end
	local function load(id: number, priority: Enum.AnimationPriority): AnimationTrack?
		local animation = Instance.new("Animation")
		animation.AnimationId = `rbxassetid://{id}`
		local ok, track = pcall(function()
			return (animator :: Animator):LoadAnimation(animation)
		end)
		animation:Destroy()
		if not ok then
			warn("[SoldierAnimation]", track)
			return nil
		end
		track.Looped = true
		track.Priority = priority
		table.insert(tracks, track)
		return track
	end
	-- Roblox の標準 R15 アニメーション。独自アニメーションの所有権に依存しない。
	local idle = load(507766666, Enum.AnimationPriority.Idle)
	local walk = load(507777826, Enum.AnimationPriority.Movement)
	if not idle or not walk then
		cleanup()
		return
	end
	local resting, walking = idle :: AnimationTrack, walk :: AnimationTrack
	local function update(speed: number)
		if cleaned or humanoid.Health <= 0 then
			return
		end
		if speed > 0.5 then
			if resting.IsPlaying then
				resting:Stop(0.18)
			end
			if not walking.IsPlaying then
				walking:Play(0.18)
			end
			walking:AdjustSpeed(math.clamp(speed / 14.5, 0.15, 2))
		else
			if walking.IsPlaying then
				walking:Stop(0.18)
			end
			if not resting.IsPlaying then
				resting:Play(0.18)
			end
		end
	end
	table.insert(connections, humanoid.Running:Connect(update))
	table.insert(connections, humanoid.Died:Connect(cleanup))
	table.insert(connections, model.Destroying:Connect(cleanup))
	update(0)
end

return SoldierAnimation
