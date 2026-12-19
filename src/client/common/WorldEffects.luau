--!strict
-- 会社決定 #124：暖かな光、控えめなにじみ/ぼかし/画面端の陰。設定で一括解除。
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local ClientSettings = require(script.Parent.ClientSettings)
local WorldEffects = {}
local started = false

function WorldEffects.start()
	if started then
		return
	end
	started = true
	task.spawn(function()
		require(script.Parent.Abbey.World).start()
	end)
	require(script.Parent.FountainFlow).start()
	ClientSettings.start()
	local phone = Input.TouchEnabled and not Input.MouseEnabled
	-- プレイスに残る旧効果を重ねない。個人設定から管理する効果へ統一する。
	for _, effect in Lighting:GetChildren() do
		if effect:IsA("PostEffect") then
			effect.Enabled = false
		end
	end
	local bloom = Instance.new("BloomEffect")
	bloom.Name = "WorldBloom"
	bloom.Intensity = if phone then 0.1 else 0.24
	bloom.Size, bloom.Threshold = 24, 1.5
	bloom.Parent = Lighting
	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "WorldWarmth"
	color.TintColor = Color3.fromRGB(255, 251, 247)
	color.Contrast, color.Saturation, color.Brightness = 0.055, 0.13, 0.015
	color.Parent = Lighting
	local focus = Instance.new("DepthOfFieldEffect")
	focus.Name = "WorldFocus"
	focus.FarIntensity = if phone then 0.025 else 0.12
	focus.NearIntensity = 0
	focus.InFocusRadius = 38
	focus.FocusDistance = 60
	focus.Parent = Lighting
	local screen = Instance.new("ScreenGui")
	screen.Name, screen.IgnoreGuiInset, screen.ResetOnSpawn = "WorldVignette", true, false
	screen.DisplayOrder = -5
	screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, edge in
		{
			{ pos = UDim2.fromScale(0, 0), size = UDim2.fromScale(0.075, 1), angle = 0 },
			{ pos = UDim2.fromScale(0.925, 0), size = UDim2.fromScale(0.075, 1), angle = 180 },
			{ pos = UDim2.fromScale(0, 0), size = UDim2.fromScale(1, 0.075), angle = 90 },
			{ pos = UDim2.fromScale(0, 0.925), size = UDim2.fromScale(1, 0.075), angle = 270 },
		}
	do
		local frame = Instance.new("Frame")
		frame.Position = edge.pos
		frame.Size = edge.size
		frame.BackgroundColor3, frame.BorderSizePixel = Color3.fromRGB(16, 21, 31), 0
		frame.BackgroundTransparency = if phone then 0.84 else 0.68
		frame.Parent = screen
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = edge.angle
		gradient.Transparency = NumberSequence.new(0, 1)
		gradient.Parent = frame
	end
	local function apply()
		local enabled = ClientSettings.get().postEffects
		bloom.Enabled, color.Enabled, focus.Enabled, screen.Enabled = enabled, enabled, enabled, enabled and not phone
	end
	apply()
	ClientSettings.Changed:Connect(apply)
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < 0.25 or not focus.Enabled then
			return
		end
		elapsed = 0
		local camera = workspace.CurrentCamera
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if camera and root and root:IsA("BasePart") then
			focus.FocusDistance = (camera.CFrame.Position - root.Position).Magnitude
		end
	end)
end

return WorldEffects
