--!strict
local Rep = game:GetService("ReplicatedStorage")
local Catalog = require(Rep.Shared.ShowcaseCatalog)
local Layout = require(Rep.Shared.AdminLayout)
local Locale = require(Rep.Shared.Locale)
local Ui = require(script.Parent.Ui)
local Scene = {}
function Scene.build(parent: Instance, screen: ScreenGui)
	local folder = Instance.new("Folder")
	folder.Name, folder.Parent = "AssetShowcase", parent
	local function part(name: string, pos: Vector3, size: Vector3, color: Color3, material: Enum.Material?): Part
		local p = Instance.new("Part")
		p.Name, p.CFrame, p.Size, p.Color = name, CFrame.new(pos), size, color
		p.Material, p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery = material or Enum.Material.Slate, true, false, false, false
		p.Parent = folder
		return p
	end
	for index, item in Catalog.list do
		local origin = Layout.showcasePosition(index)
		local stand = part(item.id, origin, Vector3.new(50, 1, 44), Color3.fromRGB(55, 62, 72))
		local board = part("PackInformationBoard", origin + Vector3.new(0, 9, -8), Vector3.new(38, 16, 1), Color3.fromRGB(68, 55, 43), Enum.Material.Wood)
		local surface = Instance.new("SurfaceGui")
		surface.Face, surface.CanvasSize, surface.Parent = Enum.NormalId.Back, Vector2.new(900, 400), board
		Ui.text(
			surface,
			item.author
				.. " / "
				.. tostring(item.count)
				.. " models / CC0\n"
				.. (if Locale.language() == "ja" then item.contentsJa else item.contentsEn)
				.. "\n\n"
				.. Locale.t("ops.packPreviewHint"),
			{ Size = UDim2.fromScale(1, 1), TextSize = 32, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center }
		)
		local bb = Instance.new("BillboardGui")
		bb.Name, bb.Size, bb.StudsOffsetWorldSpace, bb.MaxDistance = "CandidateLabel", UDim2.fromOffset(380, 150), Vector3.new(0, 22, 0), 65
		bb.Parent = stand
		Ui.text(
			bb,
			Catalog.name(item, Locale.language()),
			{ Size = UDim2.new(1, 0, 0.5, 0), TextSize = 27, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center }
		)
		-- 採用したらどこに使う予定か（2026-10-20 会社）
		local use = Catalog.use(item, Locale.language())
		if use ~= "" then
			Ui.text(bb, Locale.t("ops.useFor", { place = use }), {
				Name = "CandidateUse",
				Position = UDim2.fromScale(0, 0.5),
				Size = UDim2.new(1, 0, 0.5, 0),
				TextSize = 24,
				TextWrapped = true,
				TextColor3 = Color3.fromRGB(255, 220, 140),
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		end
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText, prompt.ObjectText = Locale.t("ops.showcase"), Catalog.name(item, Locale.language())
		prompt.KeyboardKeyCode, prompt.GamepadKeyCode = Enum.KeyCode.E, Enum.KeyCode.ButtonX
		prompt.RequiresLineOfSight, prompt.MaxActivationDistance, prompt.Parent = false, 20, stand
		prompt.Triggered:Connect(function()
			require(script.Parent.OperationsPanel).review(screen, item)
		end)
		if index % 8 == 0 then
			task.wait()
		end
	end
end
return Scene
