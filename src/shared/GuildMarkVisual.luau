--!strict
-- Keep the original emblem and add a unique heraldic border without font/asset dependencies.
local Progression = require("./Progression")
local Visual = {}
function Visual.apply(label: TextLabel | TextButton, id: number)
	id = Progression.canonicalSymbol(id)
	local old = label:FindFirstChild("Heraldry")
	if old then
		old:Destroy()
	end
	local frame = Instance.new("Frame")
	frame.Name, frame.BackgroundTransparency, frame.Size = "Heraldry", 1, UDim2.fromScale(1, 1)
	frame.Active, frame.Selectable, frame.ZIndex = false, false, label.ZIndex
	frame.Parent = label
	for i = 0, 7 do
		local bit = math.floor((id - 1) / 2 ^ i) % 2
		local p = Instance.new("Frame")
		p.Name = "Rune" .. i
		p.BorderSizePixel, p.ZIndex = 0, label.ZIndex
		p.BackgroundColor3 = if bit == 1 then Color3.fromRGB(255, 218, 121) else Color3.fromRGB(218, 235, 246)
		p.AnchorPoint = Vector2.new(0.5, 0.5)
		local angle = (i + 0.5) * math.pi / 4
		p.Position = UDim2.fromScale(0.5 + math.sin(angle) * 0.42, 0.5 + math.cos(angle) * 0.42)
		p.Size = if bit == 1 then UDim2.fromScale(0.12, 0.12) else UDim2.fromScale(0.055, 0.055)
		p.Rotation, p.Parent = 45, frame
	end
end
return Visual
