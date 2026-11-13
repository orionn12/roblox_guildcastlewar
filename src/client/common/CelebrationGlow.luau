--!strict
-- 光のにじみを重ね、線を使わずにゆっくり明滅させる。画面を閉じれば部品ごと破棄される。
local TweenService = game:GetService("TweenService")
local Ui = require(script.Parent.Ui)
local Glow = {}
function Glow.add(parent: GuiObject, color: Color3, position: UDim2, size: UDim2, z: number): Frame
	local root = Ui.frame(
		parent,
		{ Name = "CelebrationGlow", AnchorPoint = Vector2.new(0.5, 0.5), Position = position, Size = size, BackgroundTransparency = 1, ZIndex = z }
	)
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio, aspect.Parent = 1, root
	-- Roblox同梱の柔らかなアルファ画像。3枚だけ重ね、円の段差を出さない。
	for i, diameter in { 1, 0.72, 0.42 } do
		local halo = Instance.new("ImageLabel")
		halo.Name, halo.BackgroundTransparency = "GlowHalo", 1
		halo.AnchorPoint, halo.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		halo.Size = UDim2.fromScale(diameter, diameter)
		halo.Image = "rbxasset://textures/particles/smoke_main.dds"
		halo.ImageColor3 = color:Lerp(Color3.fromRGB(255, 244, 210), i / 3)
		halo.ImageTransparency, halo.Rotation, halo.ZIndex = 0.5 - i * 0.1, i * 67, z
		halo.Parent = root
	end
	local scale = Instance.new("UIScale")
	scale.Parent = root
	TweenService:Create(scale, TweenInfo.new(2.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.06 }):Play()
	for i = 1, 8 do
		local x = 0.12 + ((i * 7) % 13) / 17
		local y = 0.4 + (i % 4) * 0.12
		local spark = Ui.frame(root, {
			Name = "GlowMote",
			Position = UDim2.fromScale(x, y),
			Size = UDim2.fromOffset(3 + i % 3, 3 + i % 3),
			BackgroundColor3 = Color3.fromRGB(255, 237, 177),
			BackgroundTransparency = 0.25,
			ZIndex = z + 1,
		})
		Ui.corner(spark, 999)
		TweenService:Create(
			spark,
			TweenInfo.new(2.2 + i * 0.12, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, -1, false, i * 0.09),
			{ Position = UDim2.fromScale(x + 0.04, y - 0.3), BackgroundTransparency = 1 }
		):Play()
	end
	return root
end
return Glow
