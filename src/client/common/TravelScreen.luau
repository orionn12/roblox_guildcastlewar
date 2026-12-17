--!strict
-- 移動前に描画し、Robloxの移動画面へも渡す。画像の外部権限に依存しない自作の絵。
local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Config = require(Shared.Config)
local Hints = require(Shared.TravelHints)
local Net = require(Shared.Net)
local Ui = require(script.Parent.Ui)
local Screen = {}
local started = false
local current: ScreenGui? = nil
local last: number? = nil
local outgoingPlace: number? = nil
local failedAt = -math.huge
local gold = Color3.fromRGB(215, 185, 124)
local function clear()
	if current then
		current:Destroy()
		current = nil
	end
end
function Screen.clear()
	outgoingPlace = nil
	clear()
end
function Screen.visible(): boolean
	return current ~= nil and current.Parent ~= nil
end
function Screen.show(again: boolean?): ScreenGui
	clear()
	for _, duplicate in Ui.playerGui():GetChildren() do
		if duplicate.Name == "TravelHint" then
			duplicate:Destroy()
		end
	end
	-- ローカルに前回を残し、ロビーと戦場を行き来しても同じ絵を連続させない。
	local player = Players.LocalPlayer
	local previous = last or player:GetAttribute("LastTravelHint")
	local choices = {}
	for i in Hints do
		if i ~= previous then
			table.insert(choices, i)
		end
	end
	-- 移動のやり直し（失敗→もう一度送る）では同じ絵を続ける
	local index = if again and last then last elseif #choices > 0 then choices[math.random(1, #choices)] else 1
	last = index
	local hint = Hints[index]
	local gui = Ui.screen("TravelHint", 1000)
	gui.IgnoreGuiInset = true
	gui:SetAttribute("HintIndex", index)
	gui:SetAttribute("HintId", hint.id)
	current = gui
	local bg = Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(23, 20, 25) })
	local topInset = 0
	pcall(function()
		topInset = game:GetService("GuiService"):GetGuiInset().Y
	end)
	local panel = Ui.frame(bg, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, topInset / 2),
		Size = UDim2.new(0.86, 0, 0.84, -topInset),
		BackgroundColor3 = Color3.fromRGB(53, 43, 38),
	})
	Ui.corner(panel, 12)
	Ui.text(
		panel,
		"Guild Castle War",
		{ Position = UDim2.fromScale(0.05, 0.03), Size = UDim2.fromScale(0.9, 0.09), TextSize = 32, TextScaled = true, TextColor3 = gold }
	)
	local image = Instance.new("ViewportFrame")
	image.Name, image.BackgroundColor3 = "HintPainting", Color3.fromRGB(38, 39, 36)
	image.Position = UDim2.fromScale(0.05, 0.15)
	image.Size = UDim2.fromScale(0.9, 0.53)
	image.Ambient, image.LightColor = Color3.fromRGB(145, 139, 122), Color3.fromRGB(255, 231, 184)
	image.LightDirection = Vector3.new(-1, -2, -3)
	image.Parent = panel
	local painting = Instance.new("ImageLabel")
	painting.Name = "RealisticHintPainting"
	painting.BackgroundTransparency = 1
	painting.Position = image.Position
	painting.Size = image.Size
	painting.ScaleType = if hint.art == "guild" then Enum.ScaleType.Fit else Enum.ScaleType.Crop
	painting.Image = hint.image
	painting.Visible = false
	painting.ZIndex = image.ZIndex + 1
	painting.Parent = panel
	local preview: ImageLabel? = nil
	local function decoded(label: ImageLabel): boolean
		local ok, loaded = pcall(function()
			return label.IsLoaded
		end)
		return ok and loaded
	end
	-- 12/2（#461）：移動の画面へ渡す写しは、絵が出たあとで取り直す（仮の3Dの絵のまま渡さない）
	local function handOver()
		if gui.Parent then
			pcall(function()
				TeleportService:SetTeleportGui(gui)
			end)
		end
	end
	local function showPrimary(): boolean
		if not painting.Parent or not decoded(painting) then
			return false
		end
		painting.Visible = true
		image.Visible = false
		if preview then
			preview:Destroy()
			preview = nil
		end
		handOver()
		return true
	end
	painting:GetPropertyChangedSignal("IsLoaded"):Connect(showPrimary)
	task.spawn(function()
		local function preload(content: string): boolean
			local loaded = false
			local ok = pcall(function()
				game:GetService("ContentProvider"):PreloadAsync({ content }, function(_, status)
					loaded = status == Enum.AssetFetchStatus.Success
				end)
			end)
			return ok and loaded
		end
		if painting.Image == "" then
			return
		end
		local loaded = preload(painting.Image)
		if showPrimary() then
			return
		end
		if painting.Parent and loaded then
			painting.Visible = true
			image.Visible = false
		elseif painting.Parent and hint.preview ~= "" then
			-- Keep the full image URI alive: a failed preload can still finish decoding later.
			local fallback = painting:Clone()
			fallback.Name, fallback.Image, fallback.Visible = "HintPreview", hint.preview, false
			fallback.Parent = panel
			preview = fallback
			local function showPreview()
				if not showPrimary() and fallback.Parent and decoded(fallback) then
					fallback.Visible = true
					painting.Visible, image.Visible = false, false
				end
			end
			fallback:GetPropertyChangedSignal("IsLoaded"):Connect(showPreview)
			local previewLoaded = preload(fallback.Image)
			showPreview()
			if not showPrimary() and fallback.Parent and previewLoaded then
				fallback.Visible = true
				painting.Visible, image.Visible = false, false
			end
		end
		handOver()
	end)
	local camera = Instance.new("Camera")
	camera.FieldOfView = 25
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 8, 18), Vector3.new(0, 2, 0))
	camera.Parent, image.CurrentCamera = image, camera
	local function part(size: Vector3, position: Vector3, color: Color3): Part
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.Size = true, false, size
		p.Position = position
		p.Color, p.Material = color, Enum.Material.Slate
		p.Parent = image
		return p
	end
	local stone, blue, red = Color3.fromRGB(99, 92, 79), Color3.fromRGB(92, 170, 239), Color3.fromRGB(236, 91, 86)
	if hint.art ~= "charge" then
		part(Vector3.new(24, 0.6, 12), Vector3.new(0, -0.3, 0), stone)
	end
	if hint.art == "loadout" then
		image.Visible = false
		for stage, art in { "loadout", "sword_slash", "onehand_sword_p1" } do
			local card = Ui.frame(panel, {
				Name = "EquipmentStep" .. stage,
				Position = UDim2.fromScale(0.06 + (stage - 1) * 0.3, 0.18),
				Size = UDim2.fromScale(0.28, 0.47),
				BackgroundColor3 = Color3.fromRGB(33, 42, 49),
			})
			Ui.corner(card, 12)
			Ui.stroke(card, gold, 2)
			local illustration = require(script.Parent.Illustration).add(card, art)
			illustration.Position = UDim2.fromScale(0.05, 0.02)
			illustration.Size = UDim2.fromScale(0.9, 0.7)
			if stage > 1 then
				for slot = 1, 4 do
					local box = Ui.frame(card, {
						Name = "EquipmentSlot" .. slot,
						Position = UDim2.fromScale(0.06 + (slot - 1) * 0.23, 0.63),
						Size = UDim2.fromScale(0.19, 0.1),
						BackgroundColor3 = if stage == 2 then blue else gold,
					})
					Ui.corner(box, 3)
				end
			end
			Ui.text(card, Locale.t("travel.equip" .. stage), {
				Position = UDim2.fromScale(0.04, 0.75),
				Size = UDim2.fromScale(0.92, 0.2),
				TextScaled = true,
				TextColor3 = gold,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		end
	elseif hint.art == "charge" then
		-- 実際の技アイコンと同じゲージを大きく図解する。
		local Gauge = require(script.Parent.SkillGauge)
		for stage = 1, 4 do
			local card = Ui.frame(image, { Position = UDim2.fromScale((stage - 1) * 0.25, 0.1), Size = UDim2.fromScale(0.25, 0.8), BackgroundTransparency = 1 })
			local icon = Ui.frame(card, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.4),
				Size = UDim2.fromScale(0.55, 0.68),
				BackgroundColor3 = Color3.fromRGB(67, 56, 45),
			})
			local aspect = Instance.new("UIAspectRatioConstraint")
			aspect.AspectRatio = 1
			aspect.Parent = icon
			Ui.corner(icon, 100)
			local g = Gauge.create(icon)
			Gauge.update(g, if stage % 2 == 0 then 1 else 0.5, stage >= 3, stage % 2 == 0, workspace:GetServerTimeNow())
			Ui.text(card, Locale.t("travel.stage" .. stage), {
				Position = UDim2.fromScale(0.02, 0.8),
				Size = UDim2.fromScale(0.96, 0.18),
				TextScaled = true,
				TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = if stage >= 3 then red else blue,
			})
		end
	elseif hint.art == "member" then
		-- 会員の説明には自作の金の会員証。Robloxの公式ロゴには似せない。
		local seal = part(Vector3.new(0.5, 5.8, 5.8), Vector3.new(0, 3, 0), gold)
		seal.Shape = Enum.PartType.Cylinder
		seal.CFrame = CFrame.new(0, 3, 0) * CFrame.Angles(0, math.pi / 2, 0)
		for i = 1, 5 do
			local a = i * math.pi * 2 / 5
			local ray = part(Vector3.new(0.5, 2.5, 0.2), Vector3.new(math.sin(a), 3 + math.cos(a), 0.4), Color3.fromRGB(248, 223, 155))
			ray.CFrame *= CFrame.Angles(0, 0, -a)
		end
		Ui.text(panel, "Plus / Premium  ×" .. tostring(Config.Money.PremiumRate), {
			Position = UDim2.fromScale(0.1, 0.56),
			Size = UDim2.fromScale(0.8, 0.1),
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = gold,
		})
	elseif hint.art == "guild" then
		-- The retired three-flag model must never replace the selected paper illustration.
		image.Visible = false
		painting.Visible = true
		painting.BackgroundTransparency = 0
		painting.BackgroundColor3 = Color3.fromRGB(53, 43, 38)
	else
		-- 小さな城壁と仲間の一団。既存作品の絵やブランドマークは使わない。
		part(Vector3.new(22, 3, 1), Vector3.new(0, 1.5, -4), stone)
		for x = -10, 10, 4 do
			part(Vector3.new(2, 1.2, 1.2), Vector3.new(x, 3.6, -4), stone)
		end
		for i = 1, 3 do
			local x = (i - 2) * 4
			part(Vector3.new(1.2, 2, 0.8), Vector3.new(x, 1.6, 2), blue)
			local head = part(Vector3.new(0.9, 0.9, 0.9), Vector3.new(x, 3, 2), Color3.fromRGB(205, 177, 140))
			head.Shape = Enum.PartType.Ball
			part(Vector3.new(0.15, 4.7, 0.15), Vector3.new(x + 1, 2.35, 2), gold)
			part(Vector3.new(1.5, 1.1, 0.1), Vector3.new(x + 1.8, 4, 2), red)
		end
		if hint.art == "symbol" then
			local heart = part(Vector3.new(2.5, 4, 2.5), Vector3.new(0, 2, -1.3), gold)
			heart.CFrame *= CFrame.Angles(0, math.pi / 4, math.pi / 8)
			heart.Material = Enum.Material.Neon
		else
			local badge = Ui.text(
				panel,
				if hint.art == "guild" then "×" .. tostring(Config.Money.GuildRate) else "×" .. tostring(Config.Money.PremiumRate),
				{ Position = UDim2.fromScale(0.7, 0.18), Size = UDim2.fromScale(0.22, 0.16), TextScaled = true, TextColor3 = gold }
			)
			badge.ZIndex = image.ZIndex + 1
		end
	end
	Ui.text(
		panel,
		Locale.t(hint.key, { guild = Config.Money.GuildRate, member = Config.Money.PremiumRate, both = Config.Money.GuildRate * Config.Money.PremiumRate }),
		{
			Name = "HintText",
			Position = UDim2.fromScale(0.06, 0.71),
			Size = UDim2.fromScale(0.88, 0.19),
			TextSize = 28,
			TextScaled = true,
			TextWrapped = true,
			TextColor3 = Color3.fromRGB(238, 224, 195),
		}
	)
	Ui.text(
		panel,
		Locale.t("common.loadingShort"),
		{ Position = UDim2.fromScale(0.1, 0.92), Size = UDim2.fromScale(0.8, 0.05), TextSize = 18, TextScaled = true, TextColor3 = gold }
	)
	pcall(function()
		TeleportService:SetTeleportGui(gui)
	end)
	return gui
end
-- 着いた先で引き継いだ写しを、ロビーで見ていた絵と同じ見た目にする。
-- 写しには読み込み前の仮の3Dの絵が残っていることがあり、それが一瞬「2つ目の説明」に見えた（#461）。
local function revive(arriving: ScreenGui)
	for _, d in arriving:GetDescendants() do
		if d:IsA("ImageLabel") and d.Name == "RealisticHintPainting" and d.Image ~= "" then
			d.Visible = true
			local parent = d.Parent
			local placeholder = parent and parent:FindFirstChild("HintPainting")
			if placeholder and placeholder:IsA("GuiObject") then
				placeholder.Visible = false
			end
			local preview = parent and parent:FindFirstChild("HintPreview")
			if preview then
				preview:Destroy()
			end
		end
	end
end
local arrived = false
-- 参加したときに説明の絵を出すか。戦場へは必ずロビーから移動して来るので、
-- 引き継いだ絵がなくても新しい絵は選ばない（1回の出撃で説明は1枚だけ。#461）。
function Screen.shouldShowOnJoin(): boolean
	return not arrived and game.PlaceId ~= Config.BattlePlaceId
end
function Screen.start()
	if started then
		return
	end
	started = true
	-- Begin fetching while the lobby is visible, before a short teleport hint is needed.
	task.spawn(function()
		local contents = {}
		for _, hint in Hints do
			if hint.image ~= "" then
				table.insert(contents, hint.image)
			end
		end
		pcall(function()
			game:GetService("ContentProvider"):PreloadAsync(contents)
		end)
	end)
	-- 移動先では引き継いだ絵を、初期画面ができるまで保持する。
	pcall(function()
		local arriving = TeleportService:GetArrivingTeleportGui()
		if arriving then
			arrived = true
			revive(arriving)
			Players.LocalPlayer:SetAttribute("LastTravelHint", arriving:GetAttribute("HintIndex"))
			clear()
			for _, duplicate in Ui.playerGui():GetChildren() do
				if duplicate.Name == "TravelHint" then
					duplicate:Destroy()
				end
			end
			arriving.Parent = Ui.playerGui()
			current = arriving
		end
	end)
	Net.event("TravelScreen").OnClientEvent:Connect(function(show: boolean, placeId: number?)
		if show then
			outgoingPlace = placeId
			if not Screen.visible() then
				Screen.show(os.clock() - failedAt < 20)
			end
		else
			failedAt = os.clock()
			outgoingPlace = nil
			clear()
		end
	end)
	Net.event("BattleState").OnClientEvent:Connect(function(data: any)
		if
			outgoingPlace == nil
			and typeof(data) == "table"
			and data.phase
			and data.phase ~= "result"
			and data.phase ~= "ended"
			and data.phase ~= "rooms"
			and workspace:FindFirstChild("Castle")
		then
			clear()
		end
	end)
end
return Screen
