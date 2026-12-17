--!strict
-- 12/1（#455）：囮人形には術者の体を写すため、名前の札も陣営の印もない兵士が立ったままに見えた。
-- 囮人形の頭上に「囮人形」の札と残りHPを出し、陣営の色の輪郭をつけて、兵士と見分けられるようにする。
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Locale = require(ReplicatedStorage.Shared.Locale)

local Tags = {}
local player = Players.LocalPlayer

local function attach(part: BasePart)
	if part:FindFirstChild("DecoyTag") then
		return
	end
	local ally = part:GetAttribute("GuildId") == player:GetAttribute("GuildId")
	local color = if ally then Color3.fromRGB(80, 170, 255) else Color3.fromRGB(255, 155, 65)
	local tag = Instance.new("BillboardGui")
	tag.Name = "DecoyTag"
	tag.Size = UDim2.fromOffset(120, 40)
	tag.StudsOffsetWorldSpace = Vector3.new(0, 4.4, 0)
	tag.AlwaysOnTop = false
	tag.MaxDistance = 140
	tag.Adornee = part
	local label = Instance.new("TextLabel")
	label.Name = "Name"
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 22)
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.35
	label.Text = Locale.t("decoy.tag")
	label.Parent = tag
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.new(0.1, 0, 0, 27)
	track.Size = UDim2.new(0.8, 0, 0, 7)
	track.BackgroundColor3 = Color3.fromRGB(20, 16, 12)
	track.BorderSizePixel = 0
	track.Parent = tag
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Parent = track
	local function refresh()
		local hp = tonumber(part:GetAttribute("Hp")) or 0
		local max = math.max(1, tonumber(part:GetAttribute("MaxHp")) or 1)
		fill.Size = UDim2.fromScale(math.clamp(hp / max, 0, 1), 1)
	end
	part:GetAttributeChangedSignal("Hp"):Connect(refresh)
	part:GetAttributeChangedSignal("MaxHp"):Connect(refresh)
	refresh()
	tag.Parent = part
	local outline = Instance.new("Highlight")
	outline.Name = "DecoyOutline"
	outline.FillTransparency = 1
	outline.OutlineColor = color
	outline.OutlineTransparency = 0.2
	outline.DepthMode = Enum.HighlightDepthMode.Occluded
	local function adorn()
		local body = part:FindFirstChild("DecoyAppearance")
		if body and body:IsA("Model") then
			outline.Adornee = body
			outline.Parent = part
		end
	end
	part.ChildAdded:Connect(adorn)
	adorn()
end

local function check(instance: Instance)
	if instance:IsA("BasePart") and instance:GetAttribute("Decoy") == true then
		attach(instance)
	end
end

function Tags.start()
	for _, d in workspace:GetDescendants() do
		check(d)
	end
	workspace.DescendantAdded:Connect(function(d)
		check(d)
		-- 「Decoy」の印は置いたあとに付くことがある
		if d:IsA("BasePart") and d.Name == "Decoy" then
			d:GetAttributeChangedSignal("Decoy"):Connect(function()
				check(d)
			end)
		end
	end)
end

return Tags
