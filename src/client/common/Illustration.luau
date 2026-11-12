--!strict
-- 外部画像の読込/権限に依存しない、絵のような立体アイコン。
local Illustration = {}
local SkillArt = require(script.Parent.SkillIllustration)
function Illustration.add(parent: GuiObject, kind: string, color: Color3?): ViewportFrame
	if SkillArt.has(kind) then
		return SkillArt.add(parent, kind)
	end
	local view = Instance.new("ViewportFrame")
	view.Name, view.BackgroundTransparency, view.Size = "Illustration", 1, UDim2.fromOffset(46, 46)
	view.Position = UDim2.fromOffset(4, 2)
	view.ZIndex = parent.ZIndex + 1
	view.Ambient, view.LightColor, view.LightDirection = Color3.fromRGB(170, 157, 138), Color3.fromRGB(255, 240, 202), Vector3.new(-1, -2, -3)
	view.Parent = parent
	local camera = Instance.new("Camera")
	camera.FieldOfView, camera.CFrame = 32, CFrame.lookAt(Vector3.new(0, 0.5, 10), Vector3.zero)
	camera.Parent, view.CurrentCamera = view, camera
	local tint = color or Color3.fromRGB(222, 182, 101)
	local function p(size: Vector3, pos: Vector3, c: Color3, rotation: number?): Part
		local part = Instance.new("Part")
		part.Anchored, part.CanCollide, part.Size = true, false, size
		part.CFrame, part.Color, part.Material = CFrame.new(pos) * CFrame.Angles(0, 0, rotation or 0), c, Enum.Material.Metal
		part.Parent = view
		return part
	end
	if kind == "gacha" then
		local assets = game:GetService("ReplicatedStorage"):FindFirstChild("ArtAssets")
		local furniture = assets and assets:FindFirstChild("CastleFurnitureDetailed")
		local template = furniture and furniture:FindFirstChild("Chest")
		if template and template:IsA("Model") then
			local chest = template:Clone()
			chest.Parent = view
			local cf, size = chest:GetBoundingBox()
			chest:ScaleTo(3.8 / math.max(size.X, size.Y, size.Z))
			cf = chest:GetBoundingBox()
			chest:PivotTo(CFrame.new(-cf.Position) * chest:GetPivot())
			camera.CFrame = CFrame.lookAt(Vector3.new(6, 4, 9), Vector3.zero)
			return view
		end
	end
	local dark = Color3.fromRGB(40, 50, 66)
	local steel = Color3.fromRGB(196, 205, 201)
	if kind == "settings" then
		for i = 0, 7 do
			local angle = i * math.pi / 4
			p(Vector3.new(0.65, 1.1, 0.35), Vector3.new(math.sin(angle) * 1.1, math.cos(angle) * 1.1, 0), steel, -angle)
		end
		p(Vector3.new(1.5, 1.5, 0.45), Vector3.zero, steel).Shape = Enum.PartType.Ball
		p(Vector3.new(0.7, 0.7, 0.5), Vector3.new(0, 0, 0.3), dark).Shape = Enum.PartType.Ball
	elseif kind == "board" then
		for _, side in { -1, 1 } do
			p(Vector3.new(0.75, 3.2, 0.65), Vector3.new(side * 1.1, -0.1, 0), steel)
			p(Vector3.new(1.1, 0.4, 0.9), Vector3.new(side * 1.1, 1.6, 0), tint)
		end
		p(Vector3.new(2.8, 0.6, 0.65), Vector3.new(0, 1.1, 0), steel)
		p(Vector3.new(1.3, 2.4, 0.25), Vector3.new(0, -0.4, 0), dark)
	elseif kind == "profile" then
		p(Vector3.new(1.4, 1.4, 0.6), Vector3.new(0, 0.8, 0), steel).Shape = Enum.PartType.Ball
		p(Vector3.new(2.5, 1.4, 0.55), Vector3.new(0, -0.9, 0), tint)
	elseif kind == "ranking" then
		p(Vector3.new(2.8, 0.5, 0.7), Vector3.new(0, -0.8, 0), tint)
		for _, x in { -1, 0, 1 } do
			p(Vector3.new(0.5, 1.8 - math.abs(x) * 0.4, 0.5), Vector3.new(x, 0.3, 0), tint, -x * 0.2)
		end
	elseif kind == "quests" then
		p(Vector3.new(2.3, 3.1, 0.45), Vector3.zero, dark)
		for y = -0.8, 0.8, 0.8 do
			p(Vector3.new(1.2, 0.12, 0.15), Vector3.new(0.2, y, 0.3), steel)
			p(Vector3.new(0.28, 0.28, 0.15), Vector3.new(-0.7, y, 0.3), tint, math.pi / 4)
		end
	elseif kind == "loadout" then
		for _, side in { -1, 1 } do
			local angle = side * 0.42
			p(Vector3.new(0.38, 2.8, 0.16), Vector3.new(side * 0.4, 0.3, 0), steel, angle)
			p(Vector3.new(0.08, 2.5, 0.2), Vector3.new(side * 0.4, 0.35, 0.12), Color3.fromRGB(245, 246, 236), angle)
			p(Vector3.new(1.3, 0.2, 0.4), Vector3.new(side * 0.9, -0.8, 0.2), tint, angle)
			p(Vector3.new(0.28, 0.8, 0.3), Vector3.new(side * 1.05, -1.25, 0.15), Color3.fromRGB(110, 42, 45), angle)
		end
		local crest = p(Vector3.new(1.4, 1.7, 0.6), Vector3.new(0, -0.3, 0.45), Color3.fromRGB(58, 99, 119))
		crest.Shape = Enum.PartType.Ball
		p(Vector3.new(0.5, 0.65, 0.7), Vector3.new(0, -0.1, 0.65), tint, math.pi / 4)
	elseif string.find(kind, "sword") or string.find(kind, "axe") or string.find(kind, "dagger") then
		p(Vector3.new(0.42, 2.9, 0.3), Vector3.new(0, 0.5, 0), steel, -0.35)
		p(Vector3.new(1.6, 0.22, 0.45), Vector3.new(-0.35, -0.85, 0.1), tint, -0.35)
		p(Vector3.new(0.3, 0.9, 0.4), Vector3.new(-0.57, -1.3, 0), dark, -0.35)
	elseif string.find(kind, "trap") then
		p(Vector3.new(2.8, 0.25, 2.2), Vector3.new(0, -0.9, 0), steel)
		for _, x in { -1.1, 1.1 } do
			p(Vector3.new(0.35, 1.3, 0.35), Vector3.new(x, -0.25, 0), dark, x * 0.25)
			for y = 0, 2 do
				p(Vector3.new(0.75, 0.22, 0.4), Vector3.new(x * 0.7, -0.7 + y * 0.4, 0.1), steel, -x * 0.3)
			end
		end
	elseif string.find(kind, "stealth") then
		p(Vector3.new(2.3, 2.7, 0.35), Vector3.new(0, -0.35, 0), Color3.fromRGB(60, 74, 76))
		p(Vector3.new(1.6, 1.5, 0.7), Vector3.new(0, 1, 0), dark).Shape = Enum.PartType.Ball
		p(Vector3.new(0.7, 0.8, 0.3), Vector3.new(0, 1, 0.45), Color3.fromRGB(24, 29, 30))
	elseif kind == "stealth_poison" then
		p(Vector3.new(1.9, 2, 1.2), Vector3.new(0, -0.3, 0), Color3.fromRGB(101, 148, 69)).Shape = Enum.PartType.Ball
		p(Vector3.new(0.7, 1, 0.7), Vector3.new(0, 1, 0), Color3.fromRGB(116, 157, 84))
		p(Vector3.new(0.8, 0.4, 0.8), Vector3.new(0, 1.65, 0), dark)
	elseif string.find(kind, "scripture") then
		p(Vector3.new(2.5, 3.1, 0.6), Vector3.zero, Color3.fromRGB(102, 61, 39))
		p(Vector3.new(2.1, 2.7, 0.4), Vector3.new(0.15, 0, 0.1), Color3.fromRGB(226, 211, 173))
		p(Vector3.new(0.22, 1.8, 0.2), Vector3.new(0.1, 0, 0.4), tint)
		p(Vector3.new(1.1, 0.22, 0.2), Vector3.new(0.1, 0.35, 0.4), tint)
	elseif kind == "gacha" then
		p(Vector3.new(3.2, 1.7, 1.5), Vector3.new(0, -0.3, 0), dark)
		p(Vector3.new(3.4, 0.7, 1.7), Vector3.new(0, 0.9, 0), tint)
		for _, x in { -1.15, 1.15 } do
			p(Vector3.new(0.25, 2.3, 1.8), Vector3.new(x, 0, 0.1), tint)
		end
		p(Vector3.new(0.5, 0.6, 0.3), Vector3.new(0, 0, 1), steel)
	elseif kind == "guild" then
		-- 中世の吊り旗：曲面の布、金の縁、尖った裾、紋章。外部素材を使わず実際の立体として描く。
		p(Vector3.new(0.12, 4.1, 0.12), Vector3.new(-1.45, 0, 0), tint)
		p(Vector3.new(3.25, 0.12, 0.12), Vector3.new(0, 1.9, 0), tint)
		p(Vector3.new(0.26, 0.26, 0.26), Vector3.new(-1.45, 2.1, 0), tint).Shape = Enum.PartType.Ball
		local cloth = Color3.fromRGB(146, 43, 48)
		for col = 0, 11 do
			local x = -1.23 + col * 0.22
			local z = math.sin(col * 0.48) * 0.16
			local height = 2.55 + (1 - math.abs(col - 5.5) / 5.5) * 0.5
			local panel = p(Vector3.new(0.235, height, 0.07), Vector3.new(x, 1.78 - height / 2, z), cloth)
			panel.Name, panel.Material = "BannerCloth", Enum.Material.Fabric
			p(Vector3.new(0.235, 0.07, 0.09), Vector3.new(x, 1.78 - height, z + 0.02), tint)
			if col == 0 or col == 11 then
				p(Vector3.new(0.06, height, 0.09), Vector3.new(x, 1.78 - height / 2, z + 0.02), tint)
			end
		end
		local shield = p(Vector3.new(0.95, 1.15, 0.13), Vector3.new(0, 0.45, 0.35), tint)
		shield.Name = "BannerCrest"
		p(Vector3.new(0.76, 0.96, 0.14), Vector3.new(0, 0.47, 0.43), Color3.fromRGB(40, 58, 78))
		local diamond = p(Vector3.new(0.46, 0.46, 0.16), Vector3.new(0, 0.5, 0.53), tint, math.pi / 4)
		diamond.Name = "BannerEmblem"
		p(Vector3.new(0.85, 0.13, 0.13), Vector3.new(-1.45, -2, 0), tint)
	elseif kind == "rooms" then
		p(Vector3.new(2.6, 3.5, 0.4), Vector3.zero, tint)
		p(Vector3.new(2, 2.9, 0.5), Vector3.new(0, -0.1, 0.3), dark)
		p(Vector3.new(0.2, 0.2, 0.2), Vector3.new(0.65, -0.2, 0.7), tint).Shape = Enum.PartType.Ball
	elseif kind == "exchange" then
		for i = 1, 3 do
			local coin = p(Vector3.new(0.3, 1.6, 1.6), Vector3.new((i - 2) * 0.7, (i - 2) * 0.45, 0), tint, math.pi / 2)
			coin.Shape = Enum.PartType.Cylinder
		end
	elseif string.find(kind, "staff") or kind == "mage" or kind == "healer" then
		p(Vector3.new(0.3, 3, 0.3), Vector3.new(0, -0.3, 0), dark, -0.2)
		p(Vector3.new(1.3, 1.3, 1.3), Vector3.new(0.3, 1.2, 0), color or Color3.fromRGB(106, 169, 194)).Shape = Enum.PartType.Ball
	elseif string.find(kind, "bow") or kind == "archer" then
		p(Vector3.new(0.2, 3.2, 0.3), Vector3.zero, tint)
		for _, side in { -1, 1 } do
			p(Vector3.new(1.1, 0.2, 0.3), Vector3.new(0.4, side * 1.4, 0), dark, -side * 0.35)
		end
	elseif string.find(kind, "shield") or string.find(kind, "armor") or kind == "warrior" then
		p(Vector3.new(2.3, 2.9, 0.4), Vector3.zero, steel)
		p(Vector3.new(0.3, 2.6, 0.5), Vector3.new(0, 0, 0.3), tint)
		p(Vector3.new(2, 0.3, 0.5), Vector3.new(0, 0.4, 0.3), tint)
	else
		p(Vector3.new(2.5, 3.2, 0.2), Vector3.zero, Color3.fromRGB(121, 144, 167))
		for y = -1, 1, 0.65 do
			p(Vector3.new(1.7, 0.08, 0.25), Vector3.new(0, y, 0.2), dark)
		end
	end
	return view
end
return Illustration
