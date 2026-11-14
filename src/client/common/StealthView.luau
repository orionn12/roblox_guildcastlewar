--!strict
-- 見る人ごとの潜伏表現。サーバーの被弾/発見判定とは分離する。
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local ChatPresentation = require(game:GetService("ReplicatedStorage").Shared.ChatPresentation)
local muted = Instance.new("SoundGroup")
muted.Name, muted.Volume, muted.Parent = "ConcealedCharacterAudio", 0, if typeof(SoundService) == "Instance" then SoundService else workspace
local View = {}
local started = false
local previous: {
	[Instance]: {
		transparency: number?,
		enabled: boolean?,
		visible: boolean?,
		volume: number?,
		display: Enum.HumanoidDisplayDistanceType?,
		soundGroup: SoundGroup?,
	},
} = setmetatable(
	{},
	{ __mode = "k" }
) :: any
function View.visible(model: Model): boolean
	if model:GetAttribute("AdminRoomHidden") and model ~= Players.LocalPlayer.Character then
		return false
	end
	if model:GetAttribute("Stealthed") ~= true then
		return true
	end
	local player = Players.LocalPlayer
	if player.Character and player.Character:GetAttribute("TrueSight") then
		return true
	end
	local guild = player:GetAttribute("GuildId")
	if model == player.Character or (type(guild) == "string" and guild ~= "" and model:GetAttribute("GuildId") == guild) then
		return true
	end
	return false
end
function View.targetable(model: Model): boolean
	local own = Players.LocalPlayer.Character
	return View.visible(model) and (model:GetAttribute("Stealthed") ~= true or (own ~= nil and own:GetAttribute("TrueSight") == true))
end
function View.apply(model: Model)
	local hidden = model:GetAttribute("Stealthed") == true or (model:GetAttribute("AdminRoomHidden") == true and model ~= Players.LocalPlayer.Character)
	local visible = View.visible(model)
	ChatPresentation.setBubbleVisible(model, visible)
	for _, instance in model:GetDescendants() do
		local state = previous[instance]
		if not hidden then
			if state then
				if instance:IsA("BasePart") and state.transparency ~= nil then
					instance.LocalTransparencyModifier = state.transparency
				elseif state.enabled ~= nil then
					(instance :: any).Enabled = state.enabled
				elseif instance:IsA("Sound") and state.volume ~= nil then
					instance.Volume = state.volume
					instance.SoundGroup = state.soundGroup
				elseif instance:IsA("Humanoid") and state.display ~= nil then
					instance.DisplayDistanceType = state.display
				elseif instance:IsA("CylinderHandleAdornment") and state.visible ~= nil then
					instance.Visible = state.visible
				end
				previous[instance] = nil
			end
			continue
		end
		if instance:IsA("Humanoid") then
			if not state then
				state = { display = instance.DisplayDistanceType }
				previous[instance] = state
			end
			instance.DisplayDistanceType = if visible then state.display or Enum.HumanoidDisplayDistanceType.None else Enum.HumanoidDisplayDistanceType.None
		elseif instance:IsA("BasePart") then
			if not state then
				state = { transparency = instance.LocalTransparencyModifier }
				previous[instance] = state
			end
			instance.LocalTransparencyModifier = math.max(state.transparency or 0, if visible then 0.65 else 1)
		elseif
			instance:IsA("Highlight")
			or instance:IsA("BillboardGui")
			or instance:IsA("ParticleEmitter")
			or instance:IsA("Beam")
			or instance:IsA("Trail")
			or instance:IsA("Fire")
			or instance:IsA("Smoke")
			or instance:IsA("Sparkles")
		then
			if not state then
				state = { enabled = (instance :: any).Enabled }
				previous[instance] = state
			end
			(instance :: any).Enabled = visible and state.enabled == true
		elseif instance:IsA("Sound") then
			if not state then
				state = { volume = instance.Volume, soundGroup = instance.SoundGroup }
				previous[instance] = state
			end
			instance.Volume = if visible then state.volume or 0 else 0
			instance.SoundGroup = if visible then state.soundGroup else muted
		elseif instance:IsA("CylinderHandleAdornment") then
			if not state then
				state = { visible = instance.Visible }
				previous[instance] = state
			end
			instance.Visible = visible and state.visible == true
		end
	end
end
function View.start()
	if started then
		return
	end
	started = true
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < 0.1 then
			return
		end
		elapsed = 0
		for _, model in workspace:GetChildren() do
			if model:IsA("Model") and model:GetAttribute("Combatant") then
				View.apply(model)
			end
		end
		for _, member in Players:GetPlayers() do
			if member.Character and not member.Character:GetAttribute("Combatant") then
				View.apply(member.Character)
			end
		end
	end)
end
return View
