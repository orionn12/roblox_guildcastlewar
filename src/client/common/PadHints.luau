--!strict
-- Robloxが返す接続中のパッドの表記と絵を、操作案内でも共有する。
local Shared = game:GetService("ReplicatedStorage").Shared
local Locale = require(Shared.Locale)
local InputMode = require(script.Parent.InputMode)
local Hints = {}
local keys: { [string]: Enum.KeyCode } = {
	a = Enum.KeyCode.ButtonA,
	b = Enum.KeyCode.ButtonB,
	x = Enum.KeyCode.ButtonX,
	y = Enum.KeyCode.ButtonY,
	l1 = Enum.KeyCode.ButtonL1,
	r1 = Enum.KeyCode.ButtonR1,
	l2 = Enum.KeyCode.ButtonL2,
	r2 = Enum.KeyCode.ButtonR2,
}
local names = {
	ButtonA = "A",
	ButtonB = "B",
	ButtonX = "X",
	ButtonY = "Y",
	ButtonCross = "×",
	ButtonCircle = "○",
	ButtonSquare = "□",
	ButtonTriangle = "△",
	ButtonL1 = "LB",
	ButtonR1 = "RB",
	ButtonL2 = "LT",
	ButtonR2 = "RT",
	ButtonLB = "LB",
	ButtonRB = "RB",
	ButtonLT = "LT",
	ButtonRT = "RT",
}
local cached: { [string]: string } = {}
local untilAt = 0
function Hints.name(key: Enum.KeyCode): string
	local value = InputMode.keyString(key)
	if value:match("^Button[LR][12]$") and InputMode.keyString(Enum.KeyCode.ButtonA) == "ButtonCross" then
		return value:sub(7)
	end
	return names[value] or value
end
local function args(): { [string]: string }
	if os.clock() >= untilAt then
		for name, key in keys do
			cached[name] = Hints.name(key)
		end
		untilAt = os.clock() + 0.5
	end
	return cached
end
InputMode.Changed:Connect(function()
	untilAt = 0
end)
function Hints.text(key: string): string
	return Locale.t(key, args())
end
function Hints.render(label: any, key: string, buttons: { Enum.KeyCode }?)
	local text = Hints.text(key)
	label.Text = text
	local previous = label:FindFirstChild("GamepadHintRows") :: Frame?
	if not buttons or #buttons == 0 then
		label.TextTransparency = 0
		if previous then
			previous.Visible = false
		end
		return
	end
	local images = {}
	for _, button in buttons do
		table.insert(images, InputMode.icon(button))
	end
	local signature = text .. table.concat(images, "|")
	if previous and previous:GetAttribute("Signature") == signature then
		previous.Visible, label.TextTransparency = true, 1
		return
	end
	if previous then
		previous:Destroy()
	end
	local group = Instance.new("Frame")
	group.Name, group.BackgroundTransparency, group.Size = "GamepadHintRows", 1, UDim2.fromScale(1, 1)
	group.Active, group.Selectable, group.ZIndex = false, false, label.ZIndex + 1
	group:SetAttribute("Signature", signature)
	group.Parent = label
	local lines = string.split(text, "\n")
	for i, button in buttons do
		local icon = Instance.new("ImageLabel")
		icon.Name = "HintIcon_" .. button.Name
		icon.BackgroundTransparency, icon.Active, icon.Selectable = 1, false, false
		icon.Image, icon.ScaleType = images[i], Enum.ScaleType.Fit
		icon.AnchorPoint, icon.Position = Vector2.new(0, 0.5), UDim2.new(0, 0, (i - 0.5) / #buttons, 0)
		icon.Size, icon.ZIndex, icon.Parent = UDim2.fromOffset(22, 22), group.ZIndex, group
		local line = Instance.new("TextLabel")
		line.Name, line.Text = "HintAction_" .. button.Name, lines[i] or ""
		line.BackgroundTransparency, line.Active, line.Selectable = 1, false, false
		line.Position = UDim2.new(0, 26, (i - 1) / #buttons, 0)
		line.Size = UDim2.new(1, -26, 1 / #buttons, 0)
		line.TextXAlignment, line.TextScaled, line.TextWrapped = Enum.TextXAlignment.Left, true, false
		line.Font, line.TextColor3, line.ZIndex = label.Font, label.TextColor3, group.ZIndex
		line.TextStrokeColor3, line.TextStrokeTransparency = Color3.new(0, 0, 0), 0.35
		local limit = Instance.new("UITextSizeConstraint")
		limit.MinTextSize, limit.MaxTextSize, limit.Parent = 10, label.TextSize, line
		line.Parent = group
	end
	label.TextTransparency = 1
end
return Hints
