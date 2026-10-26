-- 模擬環境で組み立てた画面（PlayerGui の中身）を、レイアウト計算用に JSON で書き出す。
-- scripts/render_ui.py がこれを読んで画像にする。
-- Lune の Instance は「設定していないプロパティ」を読むと失敗するので、読めないものは既定値にする。

local GuiDump = {}

local function read(inst, prop)
	local ok, v = pcall(function()
		return inst[prop]
	end)
	return if ok then v else nil
end

local function udim2(v)
	if v == nil then
		return nil
	end
	return { v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset }
end

local function vec2(v)
	return if v then { v.X, v.Y } else nil
end

local function color(v)
	return if v then { math.floor(v.R * 255), math.floor(v.G * 255), math.floor(v.B * 255) } else nil
end

local function enumName(v)
	return if v then v.Name else nil
end

local function udim(v)
	return if v then { v.Scale, v.Offset } else nil
end

local function node(inst)
	local cls = inst.ClassName
	local n = { class = cls, name = inst.Name, children = {} }
	if cls == "ScreenGui" then
		n.displayOrder = read(inst, "DisplayOrder") or 0
		n.enabled = read(inst, "Enabled") ~= false
	elseif cls == "UIListLayout" then
		n.fill = enumName(read(inst, "FillDirection")) or "Vertical"
		n.padding = udim(read(inst, "Padding")) or { 0, 0 }
		n.halign = enumName(read(inst, "HorizontalAlignment")) or "Left"
		n.valign = enumName(read(inst, "VerticalAlignment")) or "Top"
	elseif cls == "UIGridLayout" then
		n.cellSize = udim2(read(inst, "CellSize")) or { 0, 100, 0, 100 }
		n.cellPadding = udim2(read(inst, "CellPadding")) or { 0, 5, 0, 5 }
		n.halign = enumName(read(inst, "HorizontalAlignment")) or "Left"
	elseif cls == "UIPadding" then
		n.pad = {
			(read(inst, "PaddingTop") or { Offset = 0 }).Offset,
			(read(inst, "PaddingBottom") or { Offset = 0 }).Offset,
			(read(inst, "PaddingLeft") or { Offset = 0 }).Offset,
			(read(inst, "PaddingRight") or { Offset = 0 }).Offset,
		}
	elseif cls == "UISizeConstraint" then
		n.maxSize = vec2(read(inst, "MaxSize"))
	elseif cls == "UICorner" then
		local r = read(inst, "CornerRadius")
		n.radius = if r then r.Offset else 8
	elseif cls == "UIStroke" then
		n.color = color(read(inst, "Color")) or { 0, 0, 0 }
		n.thickness = read(inst, "Thickness") or 1
	elseif inst:IsA("GuiObject") then
		n.visible = read(inst, "Visible") ~= false
		n.position = udim2(read(inst, "Position")) or { 0, 0, 0, 0 }
		local defaultSize = if cls == "TextLabel" or cls == "TextButton" or cls == "TextBox" then { 0, 200, 0, 50 } else { 0, 100, 0, 100 }
		n.size = udim2(read(inst, "Size")) or defaultSize
		n.anchor = vec2(read(inst, "AnchorPoint")) or { 0, 0 }
		n.bg = color(read(inst, "BackgroundColor3")) or { 163, 162, 165 }
		n.bgt = read(inst, "BackgroundTransparency") or 0
		n.z = read(inst, "ZIndex") or 1
		n.order = read(inst, "LayoutOrder") or 0
		n.auto = enumName(read(inst, "AutomaticSize")) or "None"
		n.clips = read(inst, "ClipsDescendants") == true or cls == "ScrollingFrame"
		if cls == "TextLabel" or cls == "TextButton" or cls == "TextBox" then
			local text = read(inst, "Text") or ""
			if text == "" and cls == "TextBox" then
				text = read(inst, "PlaceholderText") or ""
			end
			n.text = text
			n.textSize = read(inst, "TextSize") or 14
			n.textColor = color(read(inst, "TextColor3")) or { 0, 0, 0 }
			n.textScaled = read(inst, "TextScaled") == true
			n.xalign = enumName(read(inst, "TextXAlignment")) or "Center"
			n.yalign = enumName(read(inst, "TextYAlignment")) or "Center"
			local limit = inst:FindFirstChildOfClass("UITextSizeConstraint")
			if limit then
				n.maxTextSize = read(limit, "MaxTextSize")
			end
		end
	else
		return nil
	end
	for _, c in inst:GetChildren() do
		local child = node(c)
		if child then
			table.insert(n.children, child)
		end
	end
	return n
end

function GuiDump.dump(playerGui)
	local list = {}
	for _, g in playerGui:GetChildren() do
		if g.ClassName == "ScreenGui" then
			table.insert(list, node(g))
		end
	end
	return list
end

return GuiDump
