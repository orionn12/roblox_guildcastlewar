--!strict
-- 会社が比較できる見た目候補。実マップの配置・当たり判定・強さは変更しない。
local Rep = game:GetService("ReplicatedStorage")
local Locale = require(Rep.Shared.Locale)
local Catalog = require(Rep.Shared.SystemCatalog)
local Ui = require(script.Parent.Ui)
local Illustration = require(script.Parent.Illustration)
local Preview = {}
Preview.Styles = {
	{
		id = "A",
		stone = Color3.fromRGB(180, 174, 159),
		roof = Color3.fromRGB(56, 73, 88),
		accent = Color3.fromRGB(208, 175, 111),
		bg = Color3.fromRGB(26, 31, 39),
	},
	{
		id = "B",
		stone = Color3.fromRGB(133, 155, 169),
		roof = Color3.fromRGB(35, 48, 70),
		accent = Color3.fromRGB(169, 202, 224),
		bg = Color3.fromRGB(16, 25, 43),
	},
}
local function map(parent: GuiObject, style: any, height: number)
	local view = Instance.new("ViewportFrame")
	view.Name, view.Size = "MapStyle" .. style.id, UDim2.new(1, 0, 0, height)
	view.BackgroundColor3, view.BorderSizePixel, view.Parent = style.bg, 0, parent
	view.Ambient, view.LightColor, view.LightDirection = style.stone, Color3.fromRGB(255, 240, 215), Vector3.new(-1, -3, -2)
	local camera = Instance.new("Camera")
	camera.CFrame, camera.FieldOfView = CFrame.lookAt(Vector3.new(36, 36, 50), Vector3.new(0, 4, 0)), 42
	camera.Parent, view.CurrentCamera = view, camera
	local function block(name: string, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material?): Part
		local p = Instance.new("Part")
		p.Name, p.Size, p.CFrame, p.Color = name, size, CFrame.new(pos), color
		p.Anchored, p.Material, p.Parent = true, material or Enum.Material.Slate, view
		return p
	end
	block("Island", Vector3.new(42, 3, 34), Vector3.new(0, -2, 0), style.stone)
	block("Water", Vector3.new(54, 0.2, 48), Vector3.new(0, -4, 0), Color3.fromRGB(38, 100, 125), Enum.Material.Glass)
	block("Court", Vector3.new(35, 0.4, 25), Vector3.new(0, 0, 0), style.stone:Lerp(Color3.new(1, 1, 1), 0.15))
	block("Carpet", Vector3.new(7, 0.2, 26), Vector3.new(0, 0.4, 1), Color3.fromRGB(120, 32, 49), Enum.Material.Fabric)
	for i = 1, 4 do
		block("Stair", Vector3.new(15 - i, i * 0.5, 2), Vector3.new(0, 0, 14 - i * 1.5), style.stone)
	end
	for _, side in { -1, 1 } do
		block("Tower", Vector3.new(8, 17, 8), Vector3.new(side * 14, 8, -8), style.stone)
		block("TowerRoof", Vector3.new(10, 2, 10), Vector3.new(side * 14, 17, -8), style.roof)
		for i = -1, 1 do
			block("Battlement", Vector3.new(2, 2, 2), Vector3.new(side * 14 + i * 3, 19, -8), style.stone)
		end
		block("GatePillar", Vector3.new(2, 11, 3), Vector3.new(side * 5, 5, -8), style.stone)
		block("GoldInset", Vector3.new(0.3, 9, 0.3), Vector3.new(side * 5, 5, -6.4), style.accent, Enum.Material.Metal)
		block("Window", Vector3.new(2, 5, 0.2), Vector3.new(side * 14, 9, -3.8), style.roof)
		block("Planter", Vector3.new(4, 2, 4), Vector3.new(side * 11, 1, 7), style.stone)
		local tree = block("Topiary", Vector3.new(4, 5, 4), Vector3.new(side * 11, 4, 7), Color3.fromRGB(64, 97, 71))
		tree.Shape = Enum.PartType.Ball
	end
	block("GateArch", Vector3.new(12, 3, 4), Vector3.new(0, 12, -8), style.stone)
end
function Preview.open(screen: ScreenGui)
	Ui.closePanels(screen)
	local window, body = Ui.panel(screen, Locale.t("visual.title"))
	window.Size = UDim2.new(0.94, 0, 0.98, 0)
	local height = math.clamp(Ui.viewportSize(workspace.CurrentCamera :: Camera).Y - 190, 180, 330)
	local list = Ui.scroll(body)
	Ui.list(list, 14)
	Ui.text(list, Locale.t("visual.note"), { Size = UDim2.new(1, 0, 0, 44) })
	local comparison = Ui.frame(list, { Name = "StyleComparison", Size = UDim2.new(1, 0, 0, height), BackgroundTransparency = 1 })
	for index, style in Preview.Styles do
		local card = Ui.button(comparison, "", function()
			local _, detail = Ui.panel(screen, Locale.t("visual." .. style.id))
			map(detail, style, math.max(120, Ui.viewportSize(workspace.CurrentCamera :: Camera).Y - 150))
		end, { Name = "Style" .. style.id, Position = UDim2.new((index - 1) / 2, 0, 0, 0), Size = UDim2.new(0.5, -8, 1, 0), BackgroundColor3 = style.bg })
		Ui.padding(card, 8)
		Ui.list(card, 6)
		Ui.text(card, Locale.t("visual." .. style.id), { TextColor3 = style.accent, Font = Ui.Theme.bold, Size = UDim2.new(1, 0, 0, 28) })
		map(card, style, height - 104)
		local row = Ui.frame(card, { Size = UDim2.new(1, 0, 0, 42), BackgroundTransparency = 1 })
		for i, kind in { "board", "loadout", "guild", "gacha" } do
			local icon = Ui.frame(
				row,
				{ Position = UDim2.new((i - 1) / 4, 0, 0, 0), Size = UDim2.new(0.25, -4, 1, 0), BackgroundColor3 = style.bg:Lerp(style.stone, 0.12) }
			)
			local art = Illustration.add(icon, kind, style.accent)
			art.Size = UDim2.fromScale(1, 0.72)
			Ui.text(
				icon,
				Locale.t("bar." .. kind),
				{ Position = UDim2.fromScale(0, 0.72), Size = UDim2.fromScale(1, 0.28), TextScaled = true, TextColor3 = style.accent }
			)
		end
	end
	Ui.text(list, Locale.t("visual.collection"), { Font = Ui.Theme.bold, Size = UDim2.new(1, 0, 0, 32) })
	local ids = {}
	for id in Catalog do
		table.insert(ids, id)
	end
	table.sort(ids)
	for first = 1, #ids, 4 do
		local row = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 120), BackgroundTransparency = 1 })
		for index = first, math.min(first + 3, #ids) do
			local id = ids[index]
			local card = Ui.button(row, "", function()
				Ui.toast(Locale.itemDetail(id), "info")
			end, {
				Name = "Preview_" .. id,
				Position = UDim2.new((index - first) / 4, 0, 0, 0),
				Size = UDim2.new(0.25, -5, 1, 0),
				BackgroundColor3 = Ui.Theme.panel,
			})
			local art = Illustration.add(card, id)
			art.Size = UDim2.fromScale(1, 0.75)
			Ui.text(card, Locale.itemName(id), { Position = UDim2.fromScale(0, 0.75), Size = UDim2.fromScale(1, 0.25), TextScaled = true })
		end
	end
end
return Preview
