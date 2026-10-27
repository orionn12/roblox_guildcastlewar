--!strict
-- 見下ろし型カメラ（設計書 4.1）。北（象徴の方向）が画面の上。
-- カメラとキャラの間にある城壁は半透明にして、キャラが隠れないようにする。

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))

local CameraController = {}
local started = false

local OFFSET = Vector3.new(0, Config.Camera.Height, Config.Camera.Back)
local currentFocus: Vector3? = nil
local panTarget: Vector3? = nil
local panEndsAt = 0
local spectateTarget: Vector3? = nil
local faded: { [BasePart]: boolean } = {}
local fadedDestroy: { [BasePart]: RBXScriptConnection } = {}
local roofLobby: Instance? = nil
local exteriorRoofs: { BasePart } = {}
local occupiedRoom: Instance? = nil

-- 見回しはPCの中ボタンのみ。スマホのスワイプは移動・照準と競合するため受け付けない。
local PEEK_MAX = 48 -- ずらせる最大の距離（スタッド）
local PEEK_RETURN_DELAY = 1.2 -- 離してから戻り始めるまで（秒）
local peekOffset = Vector3.zero
local peekInput: InputObject? = nil
local peekLast: Vector3? = nil
local peekReleasedAt = 0

local function character(): Model?
	return Players.LocalPlayer.Character
end

function CameraController.setFocusImmediate(pos: Vector3)
	currentFocus = pos
end

function CameraController.panToward(targetPos: Vector3, duration: number?)
	panTarget = targetPos
	panEndsAt = os.clock() + (duration or 1.2)
end

function CameraController.setSpectateTarget(targetPos: Vector3?)
	spectateTarget = targetPos
end

local function updateOcclusion(camPos: Vector3, target: Vector3)
	local blockers = CollectionService:GetTagged("CastleWall")
	for _, part in CollectionService:GetTagged("CameraOccluder") do
		table.insert(blockers, part)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = table.clone(blockers)
	local hits: { [BasePart]: boolean } = {}
	local from = camPos
	for _ = 1, 6 do
		local r = workspace:Raycast(from, target - from, params)
		if not r then
			break
		end
		local p = r.Instance :: BasePart
		hits[p] = true
		local list = params.FilterDescendantsInstances
		local i = table.find(list, p)
		if i then
			table.remove(list, i)
		end
		params.FilterDescendantsInstances = list
	end
	-- キャラの周り（手前側）の壁も薄くする
	local near = workspace:GetPartBoundsInRadius(
		target + Vector3.new(0, 0, 6),
		7,
		(function()
			local op = OverlapParams.new()
			op.FilterType = Enum.RaycastFilterType.Include
			op.FilterDescendantsInstances = blockers
			return op
		end)()
	)
	for _, p in near do
		if p.Position.Z > target.Z then
			hits[p] = true
		end
	end
	-- 天井を切り開く室内では、天井梁もまとめて隠して部屋を見渡せるようにする。
	local rooms: { [Instance]: boolean } = {}
	local lobby = workspace:FindFirstChild("Lobby")
	if lobby ~= roofLobby then
		roofLobby = lobby
		table.clear(exteriorRoofs)
		if lobby then
			for _, roof in lobby:GetDescendants() do
				if roof:IsA("BasePart") and (roof.Name == "WingRoof" or roof.Name == "RoofCourse" or roof.Name == "WingRidge") then
					table.insert(exteriorRoofs, roof)
				end
			end
		end
	end
	local model = character()
	local body = model and model:FindFirstChild("HumanoidRootPart") :: BasePart?
	local roomTarget = if body then body.Position else target
	if lobby then
		for _, room in lobby:GetChildren() do
			local center = room:GetAttribute("CutawayCenter") or room:GetAttribute("Center")
			local size = room:GetAttribute("CutawaySize") or room:GetAttribute("RoomSize")
			if room:GetAttribute("CameraCutawayRoom") and typeof(center) == "Vector3" and typeof(size) == "Vector3" then
				local margin = if occupiedRoom == room then 0.8 else 0
				if math.abs(roomTarget.X - center.X) <= size.X / 2 + margin and math.abs(roomTarget.Z - center.Z) <= size.Z / 2 + margin then
					rooms[room] = true
				end
			end
		end
	end
	occupiedRoom = next(rooms)
	-- Inside a room, structural walls use a stable room-level cutaway, never a moving ray.
	for p in hits do
		local parent = p.Parent
		if parent and parent:GetAttribute("CameraCutawayRoom") and parent:GetAttribute("Center") ~= nil and not p:GetAttribute("RoomRoof") then
			hits[p] = nil
		end
	end
	for room in rooms do
		for _, p in room:GetChildren() do
			local center = room:GetAttribute("Center")
			if p:IsA("BasePart") and p.Name == "RoomRoofRim" and typeof(center) == "Vector3" and p.Position.Z > center.Z + 21 then
				hits[p] = true
			end
			if p:IsA("BasePart") and (p.Name == "RoomDivider" or p.Name == "RoomPrivacyWall" or p.Name == "DoorArch") then
				hits[p] = true
			end
		end
	end
	-- A ray crossing another room must not reveal that room's ceiling.
	for p in hits do
		local parent = p.Parent
		if p:GetAttribute("CameraCutaway") and parent and parent:GetAttribute("CameraCutawayRoom") and parent:GetAttribute("Center") == nil then
			rooms[parent] = true
		end
		if p:GetAttribute("RoomRoof") and (not parent or not rooms[parent]) then
			hits[p] = nil
		end
	end
	for room in rooms do
		for _, p in room:GetChildren() do
			if p:IsA("BasePart") and p:GetAttribute("CameraCutaway") then
				hits[p] = true
			end
		end
	end
	if next(rooms) then
		for _, roof in exteriorRoofs do
			if roof.Parent then
				hits[roof] = true
			end
		end
	end
	for p in faded do
		local ok, parent = pcall(function()
			return p.Parent
		end)
		if not ok or parent == nil then
			faded[p] = nil
			if fadedDestroy[p] then
				fadedDestroy[p]:Disconnect()
				fadedDestroy[p] = nil
			end
			continue
		end
		if not hits[p] then
			p.LocalTransparencyModifier = 0
			for _, d in p:GetDescendants() do
				if d:IsA("BasePart") then
					d.LocalTransparencyModifier = 0
				end
			end
			faded[p] = nil
			if fadedDestroy[p] then
				fadedDestroy[p]:Disconnect()
				fadedDestroy[p] = nil
			end
		end
	end
	for p in hits do
		if not fadedDestroy[p] then
			fadedDestroy[p] = p.Destroying:Connect(function()
				faded[p] = nil
				fadedDestroy[p] = nil
			end)
		end
		p.LocalTransparencyModifier = if p:GetAttribute("CameraCutaway")
				or p.Name == "WingRoof"
				or p.Name == "RoofCourse"
				or p.Name == "WingRidge"
			then 1
			else 0.7
		for _, d in p:GetDescendants() do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = 0.7
			end
		end
		faded[p] = true
	end
end

-- いまの見回しのずれ（テスト・ほかの画面用）
function CameraController.peekOffset(): Vector3
	return peekOffset
end

-- PCの中ボタンを使った見回しだけを開始する。
local function canPeek(input: InputObject, processed: boolean): boolean
	if processed then
		return false
	end
	if input.UserInputType == Enum.UserInputType.MouseButton3 then
		return true
	end

	return false
end

-- 画面上の動き（ピクセル）を、地面の上の動き（スタッド）に直す。北が画面の上なので、右 = +X、下 = +Z
local function screenDeltaToWorld(dx: number, dy: number): Vector3
	local size = Ui.viewportSize(workspace.CurrentCamera)
	local studsPerPixel = OFFSET.Magnitude * math.tan(math.rad(workspace.CurrentCamera.FieldOfView / 2)) * 2 / math.max(size.Y, 1)
	return Vector3.new(dx, 0, dy) * studsPerPixel
end

local function clampPeek(v: Vector3): Vector3
	local limit = PEEK_MAX
	if v.Magnitude > limit then
		return v.Unit * limit
	end
	return v
end

-- 旧呼び出しとの互換。距離は会社決定で固定。
function CameraController.zoom(_delta: number) end

function CameraController.start()
	if started then
		return
	end
	started = true
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
	-- 同じ16:9の世界領域を表示。余分に見える領域だけ覆い、画面UIは全面を使える。
	local screen = Ui.screen("CameraBounds", -1)
	screen.IgnoreGuiInset = true
	local masks = {}
	for i = 1, 4 do
		masks[i] = Ui.frame(screen, { Name = "Mask" .. i, BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Active = true })
	end
	local lastSize = Vector2.zero
	local function projection()
		local size = Ui.viewportSize(camera)
		if size == lastSize then
			return
		end
		lastSize = size
		local aspect = size.X / size.Y
		local reference = Config.Camera.Aspect
		local scale = math.max(1, reference / aspect)
		camera.FieldOfView = math.deg(2 * math.atan(math.tan(math.rad(Config.Camera.FieldOfView / 2)) * scale))
		local width = math.min(size.X, size.Y * reference)
		local height = math.min(size.Y, size.X / reference)
		local x, y = (size.X - width) / 2, (size.Y - height) / 2
		local positions = { Vector2.zero, Vector2.new(size.X - x, 0), Vector2.zero, Vector2.new(0, size.Y - y) }
		local sizes = { Vector2.new(x, size.Y), Vector2.new(x, size.Y), Vector2.new(size.X, y), Vector2.new(size.X, y) }
		for i, mask in masks do
			mask.Position = UDim2.fromOffset(positions[i].X, positions[i].Y)
			mask.Size = UDim2.fromOffset(sizes[i].X, sizes[i].Y)
			mask.Visible = sizes[i].X > 0 and sizes[i].Y > 0
		end
	end
	projection()
	-- 見回し
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if peekInput == nil and canPeek(input, processed) then
			peekInput = input
			peekLast = input.Position
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		local active = peekInput
		if not active or not peekLast then
			return
		end
		local same = input == active or (active.UserInputType == Enum.UserInputType.MouseButton3 and input.UserInputType == Enum.UserInputType.MouseMovement)
		if not same then
			return
		end
		local delta: Vector3 = input.Position - (peekLast :: Vector3)
		peekLast = input.Position
		-- 地図を指でつかんで動かす感覚：指を左へ動かすと、見る位置は右へ
		peekOffset = clampPeek(peekOffset - screenDeltaToWorld(delta.X, delta.Y))
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input == peekInput then
			peekInput = nil
			peekLast = nil
			peekReleasedAt = os.clock()
		end
	end)

	local lastTime = os.clock()
	local lastOcclusion = 0
	RunService:BindToRenderStep("TopDownCamera", Enum.RenderPriority.Camera.Value + 1, function()
		camera.CameraType = Enum.CameraType.Scriptable
		projection()
		local now = os.clock()
		local dt = math.clamp(now - lastTime, 0, 0.1)
		lastTime = now

		local c = character()
		local hum = c and c:FindFirstChildOfClass("Humanoid")
		local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
		local isAlive = root ~= nil and hum ~= nil and hum.Health > 0

		-- 見回しを離した後は、少し待ってから滑らかにキャラへ戻る（倒れて観戦に替わったときもすぐ戻す）
		if not peekInput and peekOffset.Magnitude > 0.01 and (now - peekReleasedAt > PEEK_RETURN_DELAY or not isAlive) then
			peekOffset = peekOffset * math.exp(-6 * dt)
			if peekOffset.Magnitude < 0.05 then
				peekOffset = Vector3.zero
			end
		end

		if isAlive and root then
			local targetFocus = root.Position + peekOffset
			if panTarget and now < panEndsAt then
				targetFocus = targetFocus:Lerp(panTarget, 0.4)
			else
				panTarget = nil
			end
			if not currentFocus or (targetFocus - currentFocus).Magnitude > 160 then
				currentFocus = targetFocus
			else
				-- 高レスポンスかつ滑らかな指数補間（14/sec）
				local alpha = 1 - math.exp(-14 * dt)
				currentFocus = (currentFocus :: Vector3):Lerp(targetFocus, alpha)
			end
		elseif spectateTarget then
			local targetFocus = spectateTarget
			if not currentFocus or (targetFocus - currentFocus).Magnitude > 160 then
				currentFocus = targetFocus
			else
				local alpha = 1 - math.exp(-14 * dt)
				currentFocus = (currentFocus :: Vector3):Lerp(targetFocus, alpha)
			end
		end

		if not currentFocus then
			return
		end

		local focus = currentFocus :: Vector3
		local camPos = focus + OFFSET
		camera.CFrame = CFrame.lookAt(camPos, focus)
		camera.Focus = CFrame.new(focus)

		if now - lastOcclusion > 0.1 then
			lastOcclusion = now
			updateOcclusion(camPos, focus + Vector3.new(0, 2, 0))
		end
	end)
end

-- 画面上の点が指す地面の位置（キャラの高さの水平面）
function CameraController.screenToGround(pos: Vector2, height: number): Vector3?
	return Ui.screenToGround(pos, height)
end

return CameraController
