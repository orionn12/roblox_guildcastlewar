--!strict
-- 頭上のギルド札（サーバーの MatchService.decorate が作る）に、味方／敵の印を入れる。
-- 色だけに頼らず見分けられるように、味方は「◆」と白い枠、敵は「×」（設計書 11.3 B-11 / 11.8 U-3 の仮決定）
-- 混戦時の視認性向上（C-26）：一定距離以上（45 studs）離れた場合はギルド名・称号を非表示にし、
-- 印・図柄・職業アイコンのみのコンパクト表示に切り替える（LOD）。

local Players = game:GetService("Players")
local Locale = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Locale"))
local Jobs = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Data"):WaitForChild("Jobs"))
local Progression = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Progression"))
local Ui = require(game:GetService("ReplicatedStorage").ClientCommon.Ui)
local StealthView = require(game:GetService("ReplicatedStorage").ClientCommon.StealthView)

local GuildTags = {}

local player = Players.LocalPlayer
local tags: { [BillboardGui]: boolean } = {}

local LOD_DISTANCE = 45 -- これ以上離れるとコンパクト表示（C-26）

-- 11/28ユーザー（#433）：仲間のHPも、自分の頭上のHP（Hud の SelfHpBar）と同じ形で出す。
-- 標準のHPバーは使わず、同じ大きさ・色・数字のバーをこの端末の中だけで付ける。
local function allyBar(model: Model, humanoid: Humanoid, head: BasePart?, show: boolean)
	local bar = model:FindFirstChild("AllyHpBar") :: BillboardGui?
	if not show or not head then
		if bar then
			bar:Destroy()
		end
		return
	end
	if not bar then
		local made = Instance.new("BillboardGui")
		made.Name = "AllyHpBar"
		made.Size = UDim2.fromOffset(if Ui.isGamepad() then 150 else 104, if Ui.isGamepad() then 22 else 13)
		made.StudsOffset = Vector3.new(0, 1.2, 0)
		made.SizeOffset = Vector2.new(0, 1.5)
		made.AlwaysOnTop, made.LightInfluence, made.MaxDistance = false, 0, 90
		local track = Ui.frame(made, { Name = "HpBar", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(20, 20, 28) })
		Ui.corner(track, 8)
		Ui.stroke(track, Color3.fromRGB(10, 8, 6), 1.5)
		local fill = Ui.frame(track, { Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.Theme.good })
		Ui.corner(fill, 8)
		Ui.text(track, "", {
			Name = "Value",
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = if Ui.isGamepad() then 15 else 11,
			Font = Ui.Theme.bold,
			TextStrokeTransparency = 0.3,
			ZIndex = 2,
		})
		made.Parent = model
		bar = made
		humanoid.HealthChanged:Connect(function()
			if made.Parent then
				local adornee = made.Adornee
				allyBar(model, humanoid, if adornee and adornee:IsA("BasePart") then adornee else nil, true)
			end
		end)
	end
	local b = bar :: BillboardGui
	if b.Adornee ~= head then
		b.Adornee = head
	end
	local ratio = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
	b.Enabled = humanoid.Health > 0
	local fill = b:FindFirstChild("Fill", true) :: Frame?
	local value = b:FindFirstChild("Value", true) :: TextLabel?
	if fill then
		fill.Size = UDim2.fromScale(ratio, 1)
		fill.BackgroundColor3 = if ratio < 0.3 then Ui.Theme.bad else Ui.Theme.good
	end
	if value then
		value.Text = `{math.ceil(humanoid.Health)} / {math.ceil(humanoid.MaxHealth)}`
	end
end

local function apply(tag: BillboardGui)
	local plate = tag:FindFirstChild("Plate")
	local side = plate and plate:FindFirstChild("Side") :: TextLabel?
	if not plate or not side then
		return
	end
	local ally = tag:GetAttribute("GuildId") == player:GetAttribute("GuildId")
	local color = if ally then Color3.fromRGB(80, 170, 255) else Color3.fromRGB(255, 155, 65)
	local head = tag.Adornee
	local model = if tag.Parent and tag.Parent:IsA("Model") then tag.Parent else head and head.Parent
	if model and model:IsA("Model") then
		StealthView.apply(model)
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local number = model:GetAttribute("GuardNumber")
			if typeof(number) == "number" then
				humanoid.DisplayName = Locale.actorName(model.Name, number, tag:GetAttribute("Job") :: string?)
			end
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
			local attached = model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")
			-- 自分は Hud の SelfHpBar が出すので付けない。
			allyBar(model, humanoid, if attached and attached:IsA("BasePart") then attached else nil, ally and model ~= player.Character)
		end
		if not head then
			local attached = model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")
			if attached and attached:IsA("BasePart") then
				tag.Adornee = attached
			end
		end
		local outline = model:FindFirstChild("SideOutline") :: Highlight?
		if outline then
			outline.OutlineColor = color
		end
	end
	if plate:IsA("Frame") then
		local flag = Progression.FlagColors[tonumber(tag:GetAttribute("MarkColor")) or 1] or Progression.FlagColors[1]
		plate.BackgroundColor3 = Color3.fromRGB(flag.rgb[1], flag.rgb[2], flag.rgb[3])
		plate.BackgroundTransparency = 1
	end
	side.Text = Locale.t(if ally then "tag.ally" else "tag.enemy")
	local stroke = plate:FindFirstChild("AllyStroke", true) :: UIStroke?
	if ally and not stroke then
		local s = Instance.new("UIStroke")
		s.Name = "AllyStroke"
		s.Color = Color3.new(1, 1, 1)
		s.Thickness = 2
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.Parent = plate:FindFirstChild("Mark") or plate
	elseif not ally and stroke then
		stroke:Destroy()
	end
	-- ギルドの画像（#180・2.2）：そのギルドが決めた図柄と色を大きく1つ。画像を登録していれば MarkImage が上に重なる
	local markLabel = plate:FindFirstChild("Mark") :: TextLabel?
	if markLabel then
		-- 旗は札の中央の真四角。職業の印は従来どおり旗の右下の角（大きさも同じ）。
		markLabel.AnchorPoint = Vector2.new(0.5, 0)
		markLabel.Position = UDim2.fromScale(0.5, 0)
		markLabel.SizeConstraint = Enum.SizeConstraint.RelativeYY
		local image = plate:FindFirstChild("MarkImage")
		if image and image:IsA("ImageLabel") then
			image.AnchorPoint = markLabel.AnchorPoint
			image.Position = markLabel.Position
			image.SizeConstraint = Enum.SizeConstraint.RelativeYY
		end
		local old = markLabel:FindFirstChild("Illustration")
		if old then
			old:Destroy()
		end
		local symbol = Progression.MarkSymbols[tonumber(tag:GetAttribute("Symbol")) or 1] or Progression.MarkSymbols[1]
		local flag = Progression.FlagColors[tonumber(tag:GetAttribute("MarkColor")) or 1] or Progression.FlagColors[1]
		local back = markLabel:FindFirstChild("MarkBack") :: Frame?
		if not back then
			local made = Instance.new("Frame")
			made.Name = "MarkBack"
			made.AnchorPoint = Vector2.new(0.5, 0.5)
			made.Position = UDim2.fromScale(0.5, 0.5)
			made.Size = UDim2.fromScale(1, 1)
			made.SizeConstraint = Enum.SizeConstraint.RelativeXY
			made.ZIndex = markLabel.ZIndex
			markLabel.ZIndex += 1
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.25, 0)
			corner.Parent = made
			local edge = Instance.new("UIStroke")
			edge.Color = Color3.fromRGB(201, 158, 72)
			edge.Thickness = 1.5
			edge.Parent = made
			made.Parent = markLabel
			back = made
		end
		local backFrame = back :: Frame
		backFrame.BackgroundColor3 = Color3.fromRGB(flag.rgb[1], flag.rgb[2], flag.rgb[3])
		markLabel.Text = symbol.icon
		require(game.ReplicatedStorage.Shared.GuildMarkVisual).apply(markLabel, tonumber(tag:GetAttribute("Symbol")) or 1)
		markLabel.TextScaled = true
	end
	-- 職業のマーク：ギルドの画像の中の右端（#180）。立体の絵は頭上の札の中では描かれないので、職業の印の文字で出す
	local jobLabel = plate:FindFirstChild("Job") :: TextLabel?
	if jobLabel then
		local value = tag:GetAttribute("Job")
		local jobId = if typeof(value) == "string" and Jobs.byId[value] then value else "warrior"
		local old = jobLabel:FindFirstChild("Illustration")
		if old then
			old:Destroy()
		end
		local drawn = jobLabel:FindFirstChild("MageMark")
		if drawn then
			drawn:Destroy()
		end
		if jobId == "mage" then
			-- One crystal-tipped staff remains legible at the small overhead badge size.
			-- GUI shapes avoid missing emoji glyphs and external image permissions.
			jobLabel.Text = ""
			local mark = Instance.new("Frame")
			mark.Name, mark.BackgroundTransparency, mark.Size = "MageMark", 1, UDim2.fromScale(1, 1)
			mark.Rotation = 25
			mark.Parent = jobLabel
			local function piece(name: string, x: number, y: number, w: number, h: number, color: Color3, rotation: number?, layer: number?): Frame
				local frame = Instance.new("Frame")
				frame.Name = name
				frame.AnchorPoint = Vector2.new(0.5, 0.5)
				frame.Position = UDim2.fromScale(x, y)
				frame.Size = UDim2.fromScale(w, h)
				frame.BackgroundColor3, frame.BorderSizePixel = color, 0
				frame.Rotation, frame.ZIndex = rotation or 0, jobLabel.ZIndex + (layer or 1)
				frame.Parent = mark
				return frame
			end
			local gold = Color3.fromRGB(247, 204, 112)
			piece("StaffOutline", 0.5, 0.60, 0.19, 0.68, Color3.fromRGB(60, 38, 24))
			piece("StaffShaft", 0.5, 0.60, 0.10, 0.68, gold, 0, 2)
			piece("StaffGrip", 0.5, 0.72, 0.12, 0.20, Color3.fromRGB(142, 83, 48), 0, 3)
			piece("StaffPommel", 0.5, 0.90, 0.17, 0.06, gold, 0, 3)
			piece("CrystalSetting", 0.5, 0.36, 0.30, 0.10, gold, 0, 3)
			piece("CrystalOutline", 0.5, 0.20, 0.29, 0.29, gold, 45, 3)
			piece("StaffCrystal", 0.5, 0.20, 0.22, 0.22, Color3.fromRGB(151, 112, 245), 45, 4)
			piece("CrystalShine", 0.47, 0.16, 0.07, 0.14, Color3.fromRGB(233, 224, 255), 45, 5)
		else
			jobLabel.Text = Jobs.icons[jobId] or ""
		end
		jobLabel.TextScaled = true
		jobLabel.BackgroundTransparency = 1
		if not jobLabel:FindFirstChildOfClass("UICorner") then
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.5, 0)
			corner.Parent = jobLabel
		end
		jobLabel:SetAttribute("ShownJob", jobId)
	end
end

local Layout = require(script.Parent.TagLayout)
local function edgeFor(dist: number): number
	local compact = dist > LOD_DISTANCE
	return if Ui.isTouch() then (if compact then 17 else 20) elseif Ui.isGamepad() then (if compact then 29 else 35) else (if compact then 22 else 26)
end

local function updateTagLod(tag: BillboardGui, camPos: Vector3)
	local adornee = tag.Adornee
	if not adornee or not adornee:IsA("BasePart") then
		return
	end
	local edge = edgeFor((adornee.Position - camPos).Magnitude)
	tag.Size = UDim2.fromOffset(edge, edge)
	tag.SizeOffset = Vector2.new(0, 0.7)
end

local function arrange()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local visible = {}
	for tag in tags do
		if not tag.Parent then
			tags[tag] = nil
			continue
		end
		local head = tag.Adornee
		if not head or not head:IsA("BasePart") or not head.Parent or not head.Parent:IsA("Model") or not tag.Enabled then
			continue
		end
		local model = head.Parent
		local plate = tag:FindFirstChild("Plate") :: Frame?
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if not plate or not humanoid or not StealthView.visible(model) then
			continue
		end
		local point, inView = cam:WorldToViewportPoint(head.Position + cam.CFrame.UpVector * 1.2)
		local dist = (head.Position - cam.CFrame.Position).Magnitude
		if not inView or (tag.MaxDistance > 0 and dist > tag.MaxDistance) then
			continue
		end
		local number = model:GetAttribute("GuardNumber")
		local own = model == player.Character
		local name = if typeof(number) == "number" then Locale.t("guard.shortName", { n = number }) else humanoid.DisplayName
		if name == "" then
			name = model.Name
		end
		local bar = model:FindFirstChild("AllyHpBar") :: BillboardGui?
		local priority = if own then -1 elseif typeof(number) == "number" then number + 100 else 0
		table.insert(visible, {
			tag = tag,
			model = model,
			plate = plate,
			bar = bar,
			point = point,
			dist = dist,
			name = name,
			own = own,
			priority = priority,
			alive = humanoid.Health > 0,
		})
	end
	table.sort(visible, function(a, b)
		if a.priority == b.priority then
			return a.dist < b.dist
		end
		return a.priority < b.priority
	end)
	local taken: { Layout.Box } = {}
	local gamepad, phone = Ui.isGamepad(), Ui.isTouch()
	local playerGui = player.PlayerGui
	local pointerGui = playerGui and playerGui:FindFirstChild("SymbolPointer")
	local pointer = pointerGui and pointerGui:FindFirstChild("Pointer")
	if pointer and pointer:IsA("Frame") and pointer.Visible then
		-- GuiService can be unavailable during the first frame of layout.
		pcall(function()
			local inset = game:GetService("GuiService"):GetGuiInset()
			for _, label in pointer:GetChildren() do
				if label:IsA("TextLabel") then
					local p = label.AbsolutePosition + inset
					local size = label.AbsoluteSize
					table.insert(taken, { l = p.X, t = p.Y, r = p.X + size.X, b = p.Y + size.Y })
				end
			end
		end)
	end
	-- A tag over another character's torso is hidden by world depth testing.
	-- Reserve the projected body first, including when that actor gets no text.
	for _, item in visible do
		if item.alive then
			local depth = math.max(1, item.point.Z)
			local px = cam.ViewportSize.Y / (2 * depth * math.tan(math.rad(cam.FieldOfView) * 0.5))
			local x, y = item.point.X, item.point.Y
			table.insert(taken, { l = x - 1.38 * px, r = x + 1.38 * px, t = y + 0.4 * px, b = y + 4.64 * px })
		end
	end
	for _, entry in visible do
		local tag, plate, bar = entry.tag, entry.plate, entry.bar
		local hp = bar and bar:FindFirstChild("HpBar") :: Frame?
		local edge = edgeFor(entry.dist)
		local fontSize = if gamepad then 18 elseif phone then 11 else 14
		local hpHeight = if gamepad then 17 elseif phone then 10 else 13
		local reserve = if entry.own then (if gamepad then 47 else 29) elseif hp then hpHeight + 3 else 0
		local w = if entry.own then edge else edge + math.clamp((utf8.len(entry.name) or 5) * fontSize * 0.99 + 5, 3.1 * fontSize, 7.5 * fontSize)
		local slot = if entry.alive then Layout.reserve(taken, entry.point.X, entry.point.Y, w, edge, reserve, cam.ViewportSize, entry.own) else nil
		plate.Visible = slot ~= nil
		if hp then
			hp.Visible = slot ~= nil and slot.full
		end
		if not slot then
			continue
		end
		local showName = slot.full and not entry.own
		if not showName then
			w = slot.edge
		end
		tag.Size = UDim2.fromOffset(w, slot.edge)
		tag.SizeOffset = Vector2.new(slot.shift / w, 0.5 + (slot.rise + (if showName then reserve else 0)) / slot.edge)
		plate.Size = UDim2.fromOffset(slot.edge, slot.edge)
		plate.Position = UDim2.fromOffset(0, 0)
		local name = plate:FindFirstChild("Actor") :: TextLabel?
		if showName then
			if not name then
				local text = Instance.new("TextLabel")
				text.Name = "Actor"
				text.BackgroundTransparency = 0.19
				text.BackgroundColor3 = Color3.fromRGB(11, 18, 34)
				text.Font = Enum.Font.GothamMedium
				text.TextTruncate = Enum.TextTruncate.AtEnd
				text.BorderSizePixel = 0
				text.TextStrokeTransparency = 0.52
				local corners = Instance.new("UICorner")
				corners.CornerRadius = UDim.new(0, 4)
				corners.Parent = text
				text.Parent = plate
				name = text
			end
			assert(name, "Actor caption")
			name.Text = entry.name
			name.TextSize = fontSize
			name.TextColor3 = if tag:GetAttribute("GuildId") == player:GetAttribute("GuildId")
				then Color3.fromRGB(178, 234, 255)
				else Color3.fromRGB(255, 211, 156)
			name.Size = UDim2.fromOffset(w - slot.edge - 2, slot.edge - 2)
			name.Position = UDim2.fromOffset(slot.edge + 2, 1)
			if hp and bar then
				bar.Size = UDim2.fromOffset(w, hpHeight)
				bar.SizeOffset = Vector2.new(0, 0.5 + slot.rise / hpHeight)
				local value = hp:FindFirstChild("Value") :: TextLabel?
				if value then
					value.TextSize = hpHeight - 1
				end
			end
		end
		if name then
			name.Visible = showName
		end
	end
end
local function getCameraPosition(): Vector3?
	local cam = workspace.CurrentCamera
	if cam then
		local ok, pos = pcall(function()
			return cam.CFrame.Position
		end)
		if ok and pos then
			return pos
		end
	end
	local char = player.Character
	if char then
		local root = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head")
		if root and root:IsA("BasePart") then
			local ok, pos = pcall(function()
				return root.Position
			end)
			if ok and pos then
				return pos
			end
		end
	end
	return nil
end

local function watch(inst: Instance)
	if inst:IsA("BillboardGui") and inst.Name == "GuildTag" and not tags[inst] then
		tags[inst] = true
		apply(inst)
		inst:GetAttributeChangedSignal("Job"):Connect(function()
			apply(inst)
		end)
		inst:GetAttributeChangedSignal("MarkColor"):Connect(function()
			apply(inst)
		end)
		inst:GetAttributeChangedSignal("Symbol"):Connect(function()
			apply(inst)
		end)
		inst:GetAttributeChangedSignal("GuildId"):Connect(function()
			apply(inst)
		end)
		local camPos = getCameraPosition()
		if camPos then
			updateTagLod(inst, camPos)
		end
	end
end

function GuildTags.start()
	for _, d in workspace:GetDescendants() do
		watch(d)
	end
	workspace.DescendantAdded:Connect(watch)
	workspace.DescendantRemoving:Connect(function(d)
		if d:IsA("BillboardGui") then
			tags[d] = nil
		end
	end)
	-- 自分のギルドが決まった／変わったら全部塗り直す
	player:GetAttributeChangedSignal("GuildId"):Connect(function()
		for tag in tags do
			apply(tag)
		end
	end)

	-- 位置の変化だけを短い間隔で再投影。HP・陣営・職業の再適用は従来の周期。
	task.spawn(function()
		while true do
			task.wait(0.08)
			arrange()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(0.3)
			local camPos = getCameraPosition()
			if camPos then
				for tag in tags do
					if tag.Parent then
						-- 札の子・Adornee・キャラクターが別のフレームで届く場合も再適用する。
						apply(tag)
					else
						tags[tag] = nil
					end
				end
			end
		end
	end)
end

return GuildTags
