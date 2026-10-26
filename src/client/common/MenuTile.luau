--!strict
local Ui = require(script.Parent.Ui)
local Tile = {}
function Tile.decorate(button: TextButton, primary: boolean)
	button.ClipsDescendants = true
	Ui.corner(button, 12)
	local gold = Color3.fromRGB(204, 171, 101)
	Ui.stroke(button, gold, if primary then 2.5 else 1.4)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 115
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(76, 86, 96)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(28, 38, 52)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(12, 17, 28)),
	})
	gradient.Parent = button
	local inset = Ui.frame(button, { Name = "InnerGoldFrame", Position = UDim2.fromOffset(4, 4), Size = UDim2.new(1, -8, 1, -8), BackgroundTransparency = 1 })
	Ui.corner(inset, 9)
	Ui.stroke(inset, gold, 0.7)
	for _, side in { 0, 1 } do
		local stud = Ui.frame(button, {
			Name = "CornerGem",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(side, if side == 0 then 9 else -9, 0, 9),
			Size = UDim2.fromOffset(4, 4),
			Rotation = 45,
			BackgroundColor3 = gold,
			ZIndex = button.ZIndex + 3,
		})
		Ui.corner(stud, 1)
	end
end
return Tile
