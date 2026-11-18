--!strict
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Service = {}
local started = false

function Service.start()
	if started then
		return
	end
	started = true
	local function character(model: Model)
		local h = model:WaitForChild("Humanoid", 10)
		if h and h:IsA("Humanoid") then
			h.UseJumpPower, h.JumpPower, h.JumpHeight = true, 0, 0
		end
	end
	local function playerAdded(player: Player)
		player.CharacterAdded:Connect(character)
		if player.Character then
			task.spawn(character, player.Character)
		end
	end
	local players = game:GetService("Players")
	players.PlayerAdded:Connect(playerAdded)
	for _, player in players:GetPlayers() do
		playerAdded(player)
	end
	local limit = Net.rateLimiter(3, 2)
	Net.event("StandUp").OnServerEvent:Connect(function(player: Player)
		if not limit(player) then
			return
		end
		local humanoid = if player.Character then player.Character:FindFirstChildOfClass("Humanoid") else nil
		if not humanoid or humanoid.Health <= 0 or not humanoid.Sit then
			return
		end
		-- Release the caller's seat without enabling jumping or moving their character.
		humanoid.Sit = false
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end)
end

return Service
