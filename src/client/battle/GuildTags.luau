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

local function updateTagLod(tag: BillboardGui, camPos: Vector3)
	local adornee = tag.Adornee or tag.Parent
	if not adornee or not adornee:IsA("BasePart") then
		return
	end
	local dist = (adornee.Position - camPos).Magnitude
	local compact = dist > LOD_DISTANCE

	local plate = tag:FindFirstChild("Plate") :: Frame?
	if not plate then
		return
	end
	-- 2026-10-22 会社：端末ごとに見やすい札の大きさ
	--   スマホ（タッチ）：画面が小さく札がキャラを隠すので小さく（元の約6割）
	--   PC（キーボード・マウス）：元の大きさ
	--   Xbox（パッド）：離れたテレビで見るので大きめ（元の約1.2倍）
	-- 11/21ユーザー指摘：旗を真四角にした後も札が横長のままだと、旗が右へ寄って頭上のHPゲージやキャラと
	-- 左右がそろわない。札も旗と同じ真四角（高さは従来のまま）にして、中央に置く。
	local edge = if Ui.isTouch() then (if compact then 28 else 36) elseif Ui.isGamepad() then (if compact then 52 else 72) else (if compact then 44 else 60)
	local size = UDim2.fromOffset(edge, edge)
	tag.Size = size
	-- 自分のHPバー（頭上・高さ13、パッドでは22。SizeOffset 1.5）のすぐ上に札を置き、重ならないようにする
	local height = size.Y.Offset
	local barTop = if Ui.isGamepad() then 47 else 29
	tag.SizeOffset = Vector2.new(0, (barTop + height / 2) / height)
	plate.Size = UDim2.fromScale(1, 1)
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

	-- 距離に応じたLOD更新ループ（0.3秒おき）
	task.spawn(function()
		while true do
			task.wait(0.3)
			local camPos = getCameraPosition()
			if camPos then
				for tag in tags do
					if tag.Parent then
						-- 札の子・Adornee・キャラクターが別のフレームで届く場合も再適用する。
						apply(tag)
						updateTagLod(tag, camPos)
					else
						tags[tag] = nil
					end
				end
			end
		end
	end)
end

return GuildTags
