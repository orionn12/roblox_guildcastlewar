--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Ui = require(ReplicatedStorage.ClientCommon.Ui)
local Illustration = require(ReplicatedStorage.ClientCommon.Illustration)
local Sfx = require(ReplicatedStorage.ClientCommon.Sfx)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Gift = {}
type Options = { illustration: string?, title: string, message: string, amount: number, detail: string?, accept: () -> boolean, closed: (boolean) -> () }
function Gift.open(screen: ScreenGui, options: Options)
	local accepted, busy = false, false
	local win, body, close = Ui.panel(screen, options.title, function()
		options.closed(accepted)
	end, false)
	win.Name = "GiftCelebration"
	win.BackgroundColor3 = Color3.fromRGB(49, 35, 29)
	body.ClipsDescendants = true
	local gold = Color3.fromRGB(245, 202, 105)
	local rays = Ui.frame(body, { Name = "GiftSunburst", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 12 })
	for i = 1, 16 do
		local ray = Ui.frame(rays, {
			Name = "GiftRay",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.4),
			Size = UDim2.fromScale(0.012, 0.8),
			Rotation = i * 22.5,
			BackgroundColor3 = gold,
			BackgroundTransparency = 0.94,
			ZIndex = 12,
		})
		TweenService:Create(ray, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.88 }):Play()
	end
	local function label(name: string, text: string, y: number, height: number, size: number, color: Color3)
		local v = Ui.text(body, text, {
			Name = name,
			Position = UDim2.fromScale(0.04, y),
			Size = UDim2.fromScale(0.92, height),
			TextScaled = true,
			TextSize = size,
			Font = Ui.Theme.bold,
			TextColor3 = color,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 16,
		})
		local limit = Instance.new("UITextSizeConstraint")
		limit.MinTextSize, limit.MaxTextSize, limit.Parent = 12, size, v
		return v
	end
	label("GiftMessage", options.message, 0.02, 0.17, 32, Color3.fromRGB(255, 237, 187))
	local isChest = options.illustration == nil or options.illustration == "gacha"
	local chest = Illustration.add(body, options.illustration or "gacha", gold)
	chest.Name, chest.Size, chest.ZIndex = if isChest then "GiftChest" else "GuildCrest", UDim2.fromScale(0.48, 0.4), 15
	chest.Position = UDim2.fromScale(0.26, 0.18)
	local camera = chest:FindFirstChildOfClass("Camera")
	if camera then
		camera.FieldOfView = 24
	end
	for _, part in chest:GetChildren() do
		if isChest and part:IsA("BasePart") and part.Size.X > 3.3 then
			TweenService:Create(
				part,
				TweenInfo.new(0.8, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ CFrame = part.CFrame * CFrame.new(0, 1.1, -0.5) * CFrame.Angles(-math.pi / 3, 0, 0) }
			):Play()
		end
	end
	-- 金貨は宝箱から飛び出す演出。旗（ギルド作成）では絵の上に浮いて見えるので出さない
	for i = 1, if isChest then 9 else 0 do
		local coin = Instance.new("Part")
		coin.Name, coin.Anchored, coin.CanCollide = "GiftCoin", true, false
		coin.Shape, coin.Material, coin.Color = Enum.PartType.Cylinder, Enum.Material.Metal, gold
		coin.Size = Vector3.new(0.12, 0.48, 0.48)
		coin.CFrame = CFrame.new((i % 3 - 1) * 0.6, 0.2, 0.5) * CFrame.Angles(0, math.pi / 2, 0)
		coin.Parent = chest
		TweenService:Create(
			coin,
			TweenInfo.new(0.8 + i * 0.04, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ CFrame = coin.CFrame + Vector3.new((i % 3 - 1) * 0.3, 1.1 + i % 3 * 0.3, 0) }
		):Play()
	end
	local scale = Instance.new("UIScale")
	scale.Scale, scale.Parent = 0.35, chest
	TweenService:Create(scale, TweenInfo.new(0.65, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	local amount = label("GiftAmount", if options.amount > 0 then Locale.t("gift.amount", { amount = options.amount }) else "", 0.58, 0.13, 48, gold)
	amount.TextTransparency = 1
	TweenService:Create(amount, TweenInfo.new(0.65), { TextTransparency = 0 }):Play()
	if options.detail then
		label("GiftDetail", options.detail, 0.73, 0.09, 22, Ui.Theme.subtext)
	end
	for i = 1, 36 do
		local spark = Ui.frame(body, {
			Name = "GiftConfetti",
			Position = UDim2.fromScale((i % 9) / 9, 0.16 + (i % 4) * 0.04),
			Size = UDim2.fromOffset(5 + i % 4, 9),
			Rotation = i * 37,
			BackgroundColor3 = if i % 3 == 0 then Color3.fromRGB(188, 111, 73) else gold,
			BackgroundTransparency = 0.15,
			ZIndex = 14,
		})
		TweenService:Create(
			spark,
			TweenInfo.new(1.7 + i % 4 * 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = UDim2.fromScale(((i * 7) % 19) / 19, 0.8), Rotation = i * 61, BackgroundTransparency = 1 }
		):Play()
	end
	-- 何も受け取らないお祝い（ギルド作成）では「プレゼントを受け取る」と書かない
	Ui.button(body, Locale.t(if isChest then "gift.accept" else "gift.done"), function()
		if busy then
			return
		end
		busy = true
		accepted = options.accept()
		busy = false
		if accepted then
			close()
		end
	end, {
		Name = "GiftAccept",
		Position = UDim2.fromScale(0.12, 0.86),
		Size = UDim2.fromScale(0.76, 0.12),
		BackgroundColor3 = gold,
		TextColor3 = Color3.fromRGB(47, 33, 22),
		TextSize = 24,
		ZIndex = 18,
	})
	Sfx.play("chime")
	return close
end
return Gift
