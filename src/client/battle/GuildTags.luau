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
			humanoid.HealthDisplayType = if ally then Enum.HumanoidHealthDisplayType.AlwaysOn else Enum.HumanoidHealthDisplayType.AlwaysOff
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
		-- Keep the job badge in its existing position; only the flag uses a square.
		markLabel.AnchorPoint = Vector2.new(1, 0)
		markLabel.Position = UDim2.fromScale(1, 0)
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
	local size = if Ui.isTouch()
		then (if compact then UDim2.fromOffset(40, 28) else UDim2.fromOffset(52, 36))
		elseif Ui.isGamepad() then (if compact then UDim2.fromOffset(76, 52) else UDim2.fromOffset(104, 72))
		else (if compact then UDim2.fromOffset(64, 44) else UDim2.fromOffset(88, 60))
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
