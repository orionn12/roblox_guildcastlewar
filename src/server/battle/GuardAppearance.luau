--!strict
-- Soldier body colours and the team cape. The armour itself is the catalog set (SoldierArmor).
-- 11/28（#438）：手作りの旧鎧（兜・胸当て・肩・小手・すね当て・胸の印）はなくした。
local Appearance = {}
local SKIN = Color3.fromRGB(226, 181, 143)
local CLOTH = Color3.fromRGB(62, 83, 112)

local function attach(model: Model, body: BasePart, name: string, size: Vector3, offset: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame = name, size, body.CFrame * offset
	p.Color, p.Material = color, Enum.Material.Metal
	p.Reflectance = 0.24
	p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, true
	p.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1, weld.Parent = body, p, p
	return p
end

function Appearance.apply(model: Model, teamColor: Color3?, icon: string?, image: number?)
	model:SetAttribute("Soldier", true)
	local torso = model:FindFirstChild("UpperTorso")
	local colors = (model:FindFirstChildOfClass("BodyColors") :: BodyColors?) or Instance.new("BodyColors")
	colors.HeadColor3, colors.LeftArmColor3, colors.RightArmColor3 = SKIN, SKIN, SKIN
	colors.TorsoColor3, colors.LeftLegColor3, colors.RightLegColor3 = CLOTH, CLOTH, CLOTH
	colors.Parent = model
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" and not p.Name:match("^Soldier") then
			p.Transparency = 0
			p.Material = Enum.Material.SmoothPlastic
			p.Color = if p.Name == "Head" or p.Name:find("Hand") ~= nil or p.Name:find("Arm") ~= nil then SKIN else CLOTH
		end
	end
	local tint = teamColor or Color3.fromRGB(60, 110, 210)
	local edge = Color3.fromRGB(224, 231, 238)
	local function crest(part: BasePart, face: Enum.NormalId)
		local gui = Instance.new("SurfaceGui")
		gui.Name, gui.Face, gui.CanvasSize, gui.Parent = "SoldierCrest", face, Vector2.new(256, 256 * part.Size.Y / part.Size.X), part
		gui.AlwaysOnTop, gui.LightInfluence = false, 0.4
		gui.MaxDistance = 140
		if image then
			local picture = Instance.new("ImageLabel")
			picture.BackgroundTransparency, picture.Size = 1, UDim2.fromScale(1, 1)
			-- 旗や頭上の札と同じく、デカールでも画像でも出る番号の指定にする。
			picture.Image, picture.ScaleType, picture.Parent = `rbxthumb://type=Asset&id={image}&w=420&h=420`, Enum.ScaleType.Fit, gui
			return
		end
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency, label.Size, label.Text = 1, UDim2.fromScale(1, 1), icon or "🛡️"
		label.TextScaled, label.TextColor3, label.Parent = true, edge, gui
	end
	if torso and torso:IsA("BasePart") then
		local previous: BasePart = torso
		for index = 1, 4 do
			local cape = Instance.new("Part")
			cape.Name, cape.Size = "SoldierCape" .. index, Vector3.new(torso.Size.X * (1 + index * 0.12), 0.76, 0.08)
			cape.Color, cape.Material = tint, Enum.Material.Fabric
			cape.CanCollide, cape.CanQuery, cape.CanTouch, cape.Massless = false, false, false, true
			cape.CFrame = torso.CFrame * CFrame.new(0, torso.Size.Y * 0.3 - (index - 1) * 0.7, torso.Size.Z / 2 + 0.22 + index * 0.1)
			cape.Parent = model
			local joint = Instance.new("Motor6D")
			joint.Name, joint.Part0, joint.Part1 = "SoldierCapeJoint" .. index, previous, cape
			joint.C0, joint.Parent = previous.CFrame:ToObjectSpace(cape.CFrame), previous
			for _, sign in { -1, 1 } do
				local trim = attach(model, cape, "SoldierCapeTrim", Vector3.new(0.07, 0.76, 0.025), CFrame.new(sign * (cape.Size.X / 2 - 0.04), 0, 0.055), edge)
				trim.Material, trim.Reflectance = Enum.Material.Fabric, 0
			end
			if index == 2 then
				crest(cape, Enum.NormalId.Back)
			end
			if index == 4 then
				local hem = attach(model, cape, "SoldierCapeHem", Vector3.new(cape.Size.X, 0.09, 0.03), CFrame.new(0, -0.33, 0.055), edge)
				hem.Material, hem.Reflectance = Enum.Material.Fabric, 0
			end
			previous = cape
		end
	end
end

return Appearance
