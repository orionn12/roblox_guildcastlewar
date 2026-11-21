--!strict
-- ミニマップ（設計書 4.6）：味方が通ったマスだけが描かれていく。
-- ピン（設計書 4.9）：ミニマップを押すと「攻めろ / 守れ / 危険」を選んで味方に合図できる。
-- PC は G キーでマウス位置に「攻めろ」、H キーで「危険」。

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local MapGen = require(Shared.MapGen)
local MapGeometry = require(Shared.MapGeometry)
local ScreenMath = require(Shared.ScreenMath)
local ClientCommon = game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon")
local Ui = require(ClientCommon:WaitForChild("Ui"))
local Fx = require(ClientCommon:WaitForChild("Fx"))
local Controls = require(ClientCommon:WaitForChild("Controls"))

local CameraController = require(script.Parent.CameraController)

local Minimap = {}

local player = Players.LocalPlayer
local gui: ScreenGui
local frame: Frame
local cellLayer: Frame
local dotLayer: Frame
local layout: { [string]: any }? = nil
local dims: MapGeometry.Dims? = nil
local explored: { [string]: boolean } = {}
local dots: { Frame } = {} -- 味方の点（使い回す）

-- 失敗を黙って捨てない：種類ごとに 1 回だけ警告に残す（毎フレーム出さない）。テストは [Minimap] の警告を不具合として数える
local warned: { [string]: boolean } = {}
local function guarded(name: string, fn: () -> ())
	local err: any = nil
	local ok = xpcall(fn, function(e)
		err = e
	end)
	if not ok and not warned[name] then
		warned[name] = true
		warn(`[Minimap] {name}:`, err)
	end
end
local cellFrames: { [string]: Frame } = {}
-- 1マスの大きさ。城が広い（縦12マス）ので、画面の高さに収まるよう小さくする（右下の設定・定型文のボタンに重ねない）
local HudLayout = require(game:GetService("ReplicatedStorage").ClientCommon.BattleHudLayout)
local function getCellSize(): number
	local base = if Ui.layoutTouch() then 12 else 18
	local d = dims
	if not d then
		return base
	end
	local rows = d.height + (d.startDepth + (d.plazaDepth or 0)) / d.cellSize
	local viewport = Ui.viewportSize(workspace.CurrentCamera :: Camera)
	local avail = viewport.Y - HudLayout.mapScreenTop() - Controls.clusterHeight() - 8
	return math.clamp(math.floor(avail / rows), 6, base)
end
local CELL = getCellSize()
local pinMarkers: { [number]: { dot: GuiObject, world: BasePart, pointer: Frame, pos: Vector3 } } = {}
local ownerColor: Color3? = nil
local chooser: Frame? = nil

local PIN = {
	-- 文字は翻訳表の pin.<種類> と pin.<種類>.icon
	attack = { color = Color3.fromRGB(255, 90, 70) },
	defend = { color = Color3.fromRGB(80, 170, 255) },
	danger = { color = Color3.fromRGB(255, 210, 60) },
}

local FEATURE_COLOR = {
	corridor = Color3.fromRGB(110, 104, 98),
	railed = Color3.fromRGB(138, 126, 110),
	hall = Color3.fromRGB(140, 122, 100),
	highground = Color3.fromRGB(150, 150, 110),
	symbol = Color3.fromRGB(225, 220, 200),
}

local function key(x: number, y: number): string
	return `{x},{y}`
end

-- ミニマップ上の位置（左上が原点、ピクセル）
local function toMap(wx: number, wz: number): Vector2
	local d = dims :: MapGeometry.Dims
	local minX, _, minZ = MapGeometry.bounds(d)
	return Vector2.new((wx - minX) / d.cellSize * CELL, (wz - minZ) / d.cellSize * CELL)
end

local function fromMap(p: Vector2): Vector3
	local d = dims :: MapGeometry.Dims
	local minX, _, minZ = MapGeometry.bounds(d)
	return Vector3.new(minX + p.X / CELL * d.cellSize, 2, minZ + p.Y / CELL * d.cellSize)
end

local function edgeOf(x1: number, y1: number, x2: number, y2: number): string?
	local l = layout
	if not l then
		return nil
	end
	return l.edges[MapGen.edgeKey(x1, y1, x2, y2)]
end

local function drawCell(x: number, y: number)
	local l = layout :: { [string]: any }
	local k = key(x, y)
	if cellFrames[k] or not dims then
		return
	end
	local feature = l.cells[(y - 1) * l.width + x] or "corridor"
	local cx, cz = MapGeometry.cellCenter(dims, x, y)
	local p = toMap(cx, cz)
	local f = Ui.frame(cellLayer, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(p.X, p.Y),
		Size = UDim2.fromOffset(CELL, CELL),
		BackgroundColor3 = FEATURE_COLOR[feature] or FEATURE_COLOR.corridor,
	})
	cellFrames[k] = f
	-- 壁と門
	local sides = {
		{ dx = 0, dy = 1, pos = UDim2.new(0.5, 0, 0, 0), size = UDim2.new(1, 0, 0, 2) }, -- 北（y+1）
		{ dx = 0, dy = -1, pos = UDim2.new(0.5, 0, 1, 0), size = UDim2.new(1, 0, 0, 2) }, -- 南
		{ dx = 1, dy = 0, pos = UDim2.new(1, 0, 0.5, 0), size = UDim2.new(0, 2, 1, 0) }, -- 東
		{ dx = -1, dy = 0, pos = UDim2.new(0, 0, 0.5, 0), size = UDim2.new(0, 2, 1, 0) }, -- 西
	}
	for _, s in sides do
		local nx, ny = x + s.dx, y + s.dy
		local e = if ny == 0 then (if table.find(l.entrances, x) then "open" else nil) else edgeOf(x, y, nx, ny)
		if nx < 1 or nx > l.width or ny > l.height then
			e = nil
		end
		if e ~= "open" then
			Ui.frame(f, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = s.pos,
				Size = if e == "gate" then (if s.dx == 0 then UDim2.new(0.6, 0, 0, 3) else UDim2.new(0, 3, 0.6, 0)) else s.size,
				BackgroundColor3 = if e == "gate" then Color3.fromRGB(230, 170, 60) else Color3.fromRGB(20, 18, 16),
				ZIndex = 2,
			})
		end
	end
	if feature == "symbol" then
		Ui.text(f, "◆", {
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = true,
			TextColor3 = ownerColor or Color3.fromRGB(180, 180, 255),
			ZIndex = 3,
			Name = "SymbolIcon",
		})
	end
end

local function redrawExplored()
	local l = layout
	if not l or not dims then
		return
	end
	CELL = getCellSize()
	Ui.clear(cellLayer)
	table.clear(cellFrames)
	local d = dims :: MapGeometry.Dims
	local minX, maxX, minZ, maxZ = MapGeometry.bounds(d)
	local w = (maxX - minX) / d.cellSize * CELL
	local h = (maxZ - minZ) / d.cellSize * CELL
	frame.Size = UDim2.fromOffset(w + 8, h + 8)
	HudLayout.setMapWidth(w + 8)
	cellLayer.Size = UDim2.fromOffset(w, h)
	dotLayer.Size = UDim2.fromOffset(w, h)
	-- スタート地点
	local s = toMap(0, d.startDepth / 2)
	Ui.frame(cellLayer, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(s.X, s.Y),
		Size = UDim2.fromOffset(w, d.startDepth / d.cellSize * CELL),
		BackgroundColor3 = Color3.fromRGB(80, 130, 70),
	})
	-- 象徴の部屋は最初から見える（目的地なので）
	drawCell(l.symbol.x, l.symbol.y)
	-- 探索済みセルを再描画
	for k, _ in explored do
		local parts = string.split(k, ",")
		local x = tonumber(parts[1])
		local y = tonumber(parts[2])
		if x and y then
			drawCell(x, y)
		end
	end
end

local function rebuild()
	local l = layout
	if not l then
		return
	end
	dims = { width = l.width, height = l.height, cellSize = l.cellSize, startDepth = l.startDepth, plazaDepth = l.plazaDepth or 0 }
	table.clear(explored)
	redrawExplored()
end

local function setOwnerColor(c: Color3?)
	ownerColor = c
	for _, f in cellFrames do
		local icon = f:FindFirstChild("SymbolIcon") :: TextLabel?
		if icon then
			icon.TextColor3 = c or Color3.fromRGB(180, 180, 255)
		end
	end
end

local function sendPin(kind: string, pos: Vector3)
	Net.event("PlacePin"):FireServer(kind, pos)
end

local function closeChooser()
	if chooser then
		chooser:Destroy()
		chooser = nil
	end
end

local function openChooser(mapPos: Vector2)
	closeChooser()
	local world = fromMap(mapPos)
	local c = Ui.frame(gui, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -frame.AbsoluteSize.X - 20, 0, 70),
		Size = UDim2.fromOffset(120, 150),
		BackgroundColor3 = Ui.Theme.bg,
		BackgroundTransparency = 0.1,
	})
	Ui.corner(c, 8)
	Ui.padding(c, 6)
	Ui.list(c, 6)
	for _, k in { "attack", "defend", "danger" } do
		local info = PIN[k]
		Ui.button(c, Locale.t("pin." .. k .. ".icon") .. " " .. Locale.t("pin." .. k), function()
			sendPin(k, world)
			closeChooser()
		end, { BackgroundColor3 = info.color, Size = UDim2.new(1, 0, 0, 40) })
	end
	chooser = c
	Ui.modal(c, closeChooser)
	task.delay(5, function()
		if chooser == c and not Ui.isGamepad() then
			closeChooser()
		end
	end)
end

local function showPin(d: { [string]: any })
	local info = PIN[d.kind]
	if not info or not dims then
		return
	end
	-- C-62: ピンの種類に応じた効果音のピッチ差別化再生
	local pinPitches = {
		attack = 1.25, -- 攻め：高めでシャープな進撃合図
		defend = 0.9, -- 守れ：低めで重厚な防衛合図
		danger = 1.5, -- 危険：緊急のアラート高音
	}
	Fx.play("rbxasset://sounds/electronicpingshort.wav", 0.7, pinPitches[d.kind] or 1.0)

	local old = pinMarkers[d.id]
	if old then
		old.dot:Destroy()
		old.world:Destroy()
		old.pointer:Destroy()
	end
	local p = toMap(d.pos.X, d.pos.Z)
	local dot = Ui.text(dotLayer, Locale.t("pin." .. d.kind .. ".icon"), {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(p.X, p.Y),
		Size = UDim2.fromOffset(18, 18),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		TextColor3 = info.color,
		ZIndex = 6,
	})
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.CFrame = CFrame.new(d.pos.X, 6, d.pos.Z)
	anchor.Parent = workspace
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 110, 0, 44)
	bb.AlwaysOnTop = true
	bb.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = info.color
	label.BackgroundTransparency = 0.15
	label.Text = `{Locale.t("pin." .. d.kind .. ".icon")} {Locale.t("pin." .. d.kind)}\n{d.from}`
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextColor3 = Color3.new(0, 0, 0)
	label.Parent = bb
	Ui.corner(label, 8)

	-- C-42 オフスクリーンピンポインター：画面外にあるピンの方向を画面端に示す
	local pointer = Ui.frame(gui, {
		Name = "PinPointer",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = if Ui.isGamepad() then UDim2.fromOffset(64, 68) else UDim2.fromOffset(48, 48),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 8,
	})
	Ui.text(pointer, "▲", {
		Name = "Arrow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.35),
		Size = UDim2.fromOffset(26, 26),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		TextColor3 = info.color,
		Font = Enum.Font.GothamBlack,
		TextStrokeTransparency = 0.2,
		ZIndex = 8,
	})
	Ui.text(pointer, Locale.t("pin." .. d.kind .. ".icon"), {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.35),
		Size = UDim2.fromOffset(16, 16),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		ZIndex = 9,
	})
	Ui.text(pointer, "", {
		Name = "Distance",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, if Ui.isGamepad() then 0.55 else 0.65, 0),
		Size = UDim2.fromOffset(56, if Ui.isGamepad() then 28 else 14),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 11,
		Font = Enum.Font.GothamBold,
		TextColor3 = Color3.fromRGB(255, 255, 255),
		TextStrokeTransparency = 0.3,
		ZIndex = 8,
	})

	pinMarkers[d.id] = { dot = dot, world = anchor, pointer = pointer, pos = d.pos }
	Debris:AddItem(dot, d.lifetime)
	Debris:AddItem(anchor, d.lifetime)
	Debris:AddItem(pointer, d.lifetime)
end

local function update()
	local l = layout
	local d = dims
	if not l or not d then
		return
	end
	local myGuild = player:GetAttribute("GuildId")
	-- 味方の位置で探索済みを増やす
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("GuildId") == myGuild and p.Character then
			local root = p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				local x, y = MapGeometry.worldToCell(d, root.Position.X, root.Position.Z)
				if x and y and y >= 1 then
					local k = key(x, y)
					if not explored[k] then
						explored[k] = true
						drawCell(x, y)
					end
				end
			end
		end
	end
	-- 点（自分・味方）。0.3 秒ごとに作り直さず、前の点を使い回す（余った点は隠す）
	local used = 0
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("GuildId") == myGuild and p.Character then
			local root = p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				local m = toMap(root.Position.X, root.Position.Z)
				local me = p == player
				used += 1
				local dot: Frame? = dots[used]
				if not dot or not dot.Parent then
					local made = Ui.frame(dotLayer, {
						Name = "Dot",
						AnchorPoint = Vector2.new(0.5, 0.5),
						ZIndex = 5,
					})
					Ui.corner(made, 5)
					-- 地図の色に埋もれないよう、濃い縁取り（#78：色だけに頼らない）
					Ui.stroke(made, Color3.fromRGB(20, 16, 12), 1.5)
					dots[used] = made
					dot = made
				end
				assert(dot, "minimap dot")
				dot.Visible = true
				dot.Position = UDim2.fromOffset(m.X, m.Y)
				dot.Size = UDim2.fromOffset(if me then 9 else 6, if me then 9 else 6)
				dot.BackgroundColor3 = if me then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(80, 170, 255)
			end
		end
	end
	for i = used + 1, #dots do
		dots[i].Visible = false
	end
end

function Minimap.setOwner(color: Color3?)
	setOwnerColor(color)
end

function Minimap.start()
	-- 11/18：PC/スマホは上の帯と同じ高さから始めるため、帯の画面に置く。ゲーム機は従来どおり。
	if HudLayout.isConsole() then
		gui = Ui.screen("Minimap", 4)
		gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	else
		gui = Ui.topbarScreen("Minimap", 4)
	end
	frame = Ui.frame(gui, {
		Name = "MapFrame",
		AnchorPoint = Vector2.new(1, 0),
		Position = HudLayout.mapPosition(),
		Size = UDim2.fromOffset(150, 200),
		BackgroundColor3 = Color3.fromRGB(12, 12, 16),
		BackgroundTransparency = 0.25,
	})
	Ui.corner(frame, 6)

	local holder = Ui.frame(frame, { Position = UDim2.fromOffset(4, 4), Size = UDim2.new(1, -8, 1, -8), BackgroundTransparency = 1, ClipsDescendants = true })
	cellLayer = Ui.frame(holder, { BackgroundTransparency = 1 })
	dotLayer = Ui.frame(holder, { BackgroundTransparency = 1, ZIndex = 5 })
	CELL = getCellSize()

	local tap = Instance.new("TextButton")
	tap.Text = ""
	tap.BackgroundTransparency = 1
	tap.Size = UDim2.fromScale(1, 1)
	tap.ZIndex = 10
	tap.Parent = holder
	tap.Activated:Connect(function(input)
		if input and string.match(input.UserInputType.Name, "^Gamepad") then
			local c = player.Character
			local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				openChooser(toMap(root.Position.X, root.Position.Z))
			end
		end
	end)
	tap.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			local local2 = Vector2.new(input.Position.X, input.Position.Y) - holder.AbsolutePosition
			openChooser(local2)
		end
	end)

	Net.event("MapLayout").OnClientEvent:Connect(function(l: any)
		layout = l
		rebuild()
	end)
	Net.event("Pin").OnClientEvent:Connect(showPin)
	Net.event("RevealContacts").OnClientEvent:Connect(function(contacts: any, duration: number)
		if not gui.Enabled or not dims or typeof(contacts) ~= "table" then
			return
		end
		for _, contact in contacts do
			if typeof(contact.pos) ~= "Vector3" then
				continue
			end
			local point = toMap(contact.pos.X, contact.pos.Z)
			local dot = Ui.frame(dotLayer, {
				Name = "RevealedEnemy",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(7, 7),
				Position = UDim2.fromOffset(point.X, point.Y),
				BackgroundColor3 = Color3.fromRGB(255, 155, 65),
				ZIndex = 7,
			})
			Ui.corner(dot, 4)
			Ui.stroke(dot, Color3.fromRGB(45, 28, 16), 1)
			local life = math.clamp(duration, 0, Config.SystemTuning.RevealSeconds)
			-- 察知時点の位置。時間とともに薄くして、現在位置と誤認しにくくする。
			TweenService:Create(dot, TweenInfo.new(life, Enum.EasingStyle.Linear), { BackgroundTransparency = 0.85 }):Play()
			Debris:AddItem(dot, life)
		end
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or Ui.inputBlocked() then
			return
		end
		if input.KeyCode == Enum.KeyCode.G or input.KeyCode == Enum.KeyCode.H then
			local c = player.Character
			local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				local ground = CameraController.screenToGround(UserInputService:GetMouseLocation(), root.Position.Y - 2.5)
				local g = ground or (root.Position + root.CFrame.LookVector * 15)
				sendPin(if input.KeyCode == Enum.KeyCode.G then "attack" else "danger", g)
			end
		elseif input.KeyCode == Enum.KeyCode.DPadUp or input.KeyCode == Enum.KeyCode.DPadLeft or input.KeyCode == Enum.KeyCode.DPadRight then
			local c = player.Character
			local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				local kind = if input.KeyCode == Enum.KeyCode.DPadUp then "danger" elseif input.KeyCode == Enum.KeyCode.DPadLeft then "attack" else "defend"
				sendPin(kind, root.Position + root.CFrame.LookVector * 20)
			end
		end
	end)

	local PIN_MARGIN = 52
	RunService.RenderStepped:Connect(function()
		guarded("pointers", function()
			local cam = workspace.CurrentCamera
			if not cam then
				return
			end
			local c = player.Character
			local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			local size = Ui.viewportSize(cam)

			for id, pdata in pinMarkers do
				if not pdata.pointer.Parent then
					pinMarkers[id] = nil
					continue
				end
				local v, onScreen = cam:WorldToViewportPoint(pdata.pos)
				if onScreen then
					pdata.pointer.Visible = false
				else
					local x, y, rotation = ScreenMath.edgeArrow(v.X, v.Y, v.Z, size.X, size.Y, PIN_MARGIN)
					pdata.pointer.Position = UDim2.fromOffset(x, y)
					local arrow = pdata.pointer:FindFirstChild("Arrow") :: TextLabel?
					if arrow then
						arrow.Rotation = rotation
					end
					local dist = pdata.pointer:FindFirstChild("Distance") :: TextLabel?
					if dist and root then
						dist.Text = `{ScreenMath.meters((pdata.pos - root.Position).Magnitude)}m`
					end
					pdata.pointer.Visible = true
				end
			end
		end)
	end)

	task.spawn(function()
		while true do
			task.wait(0.3)
			guarded("update", update)
		end
	end)
end

return Minimap
