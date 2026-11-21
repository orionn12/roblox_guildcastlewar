--!strict
-- 技ボタンと入力（設計書 4.1）。
--  スマホ：右側に技ボタン 4 つ。すべての技はボタンからドラッグして位置を決め、離すと発動
--  PC    ：1〜4 / Q E R F キー、左・右クリックで技1・2、左・右の長押しで技3・4（2026-10-08 ユーザー指示）。
--          向きはマウスの方向、設置距離は技の射程に応じて固定。技ボタンはスマホと同じく右下
--  コントローラー：LB / RB / LT / RT。右スティックを倒すとその方向を向く
-- 判定はサーバーが行う。ここは「どのスロットか」「向き」「位置」を送るだけ。

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Config = require(Shared.Config)
local Weapons = require(Shared.Data.Weapons)
local Rules = require(Shared.SkillRules)
local Timing = require(Shared.SkillTiming)
local Gauge = require(script.Parent.SkillGauge)
local SpellAim = require(Shared.SpellAim)
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))
local ClientSettings = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("ClientSettings"))
local InputMode = require(script.Parent.InputMode)
local Illustration = require(script.Parent.Illustration)

local Controls = {}
local started = false

local player = Players.LocalPlayer
local useSkill = Net.event("UseSkill")
local actives: { string } = {}
local readyAt: { [number]: number } = {}
local readyById: { [string]: number } = {}
local durations: { [string]: number } = {}
local loadoutAt = workspace:GetServerTimeNow()
local castUntil = 0
local castDuration = 0
local castSlot = 0
local buttons: { [number]: { button: TextButton, cover: Frame, label: TextLabel, cd: TextLabel, ring: UIStroke, wasCooling: boolean, gauge: any, flashUntil: number? } } =
	{}
-- マウスの長押し（左＝技3・右＝技4）。この秒数より長く押したら長押し【仮決定】
local HOLD_SECONDS = 0.35
Controls.HOLD_SECONDS = HOLD_SECONDS
local mouseHolds: { [number]: { at: number, fired: boolean } } = {} -- 1＝左、2＝右
local mouseHint: TextLabel? = nil

-- 技の種類ごとの絵と色（ボタンの中の紋）
local CATEGORY_COLOR: { [string]: Color3 } = {
	sword = Color3.fromRGB(96, 112, 140),
	fist = Color3.fromRGB(150, 90, 60),
	shield = Color3.fromRGB(64, 92, 140),
	staff = Color3.fromRGB(104, 72, 150),
	gstaff = Color3.fromRGB(150, 60, 44),
	greatstaff = Color3.fromRGB(150, 60, 44),
	prayer = Color3.fromRGB(72, 126, 86),
	scripture = Color3.fromRGB(136, 107, 52),
	trap = Color3.fromRGB(107, 94, 68),
	bow = Color3.fromRGB(76, 116, 60),
	dagger = Color3.fromRGB(90, 90, 104),
	tool = Color3.fromRGB(130, 96, 52),
	banner = Color3.fromRGB(140, 44, 44),
	cannon = Color3.fromRGB(72, 72, 82),
}
local GOLD = Color3.fromRGB(235, 190, 90)
local gui: ScreenGui
local bar: Frame
local indicator: Part? = nil
local aimLine: Part? = nil
local lastDenied = 0
local lastFire = 0
local lastCastAim = 0
local touchAiming = false
local stickAim: Vector3? = nil
local stickStrength = 0
local padMove = Vector3.zero
local padAim = Vector3.new(0, 0, -1)
local lastPadSlot = 1
local enabled = true -- ロビーでは練習場の中だけ有効にする

local KEYS = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four }
local ALT_KEYS = { Enum.KeyCode.Q, Enum.KeyCode.E, Enum.KeyCode.R, Enum.KeyCode.F }
local PAD = { Enum.KeyCode.ButtonL1, Enum.KeyCode.ButtonR1, Enum.KeyCode.ButtonL2, Enum.KeyCode.ButtonR2 }
local PadHints = require(script.Parent.PadHints)
-- 技の種類は短い文字で表す（記号はフォントに無いことがあるので）。文字は翻訳表の kind.*

local function root(): BasePart?
	local c = player.Character
	return if c then c:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function humanoid(): Humanoid?
	local c = player.Character
	return if c then c:FindFirstChildOfClass("Humanoid") else nil
end

local function mouseMode(): boolean
	return InputMode.get() ~= "gamepad" and UserInputService.MouseEnabled and (UserInputService.KeyboardEnabled or not UserInputService.TouchEnabled)
end

local function mouseGround(): Vector3?
	local r = root()
	if not r then
		return nil
	end
	return Ui.screenToGround(UserInputService:GetMouseLocation(), r.Position.Y - 2.5)
end

-- いまの向き
local function rawFacing(): Vector3
	local r = root()
	if not r then
		return Vector3.new(0, 0, -1)
	end
	if InputMode.get() == "gamepad" then
		return padAim
	end
	if mouseMode() then
		local g = mouseGround()
		if g then
			local d = Vector3.new(g.X - r.Position.X, 0, g.Z - r.Position.Z)
			if d.Magnitude > 0.5 then
				return d.Unit
			end
		end
	end
	local look = r.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, -1)
end

local function obstacleParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local castle = workspace:FindFirstChild("Castle")
	local folders: { Instance } = {}
	if castle then
		for _, name in { "Walls", "Props" } do
			local folder = castle:FindFirstChild(name)
			if folder then
				table.insert(folders, folder)
			end
		end
	end
	params.FilterDescendantsInstances = folders
	return params
end

local function facing(): Vector3
	return rawFacing()
end

local function skillFacing(w: any?): Vector3
	return if w and w.mechanic == "barrage" then rawFacing() else facing()
end

local function snapGround(w: any, wanted: Vector3?): Vector3?
	local r = root()
	if not r or w.aim ~= "ground" then
		return wanted
	end
	local delta = if wanted then wanted - r.Position else facing()
	local direction = Vector3.new(delta.X, 0, delta.Z)
	if direction.Magnitude < 0.01 then
		direction = facing()
	end
	return SpellAim.target(r.Position, direction.Unit, w.range, obstacleParams())
end

local function showIndicator(pos: Vector3?, _radius: number, _range: number?)
	if not pos then
		if indicator then
			indicator:Destroy()
			indicator = nil
		end
		if aimLine then
			aimLine:Destroy()
			aimLine = nil
		end
		return
	end
	local r = root()
	if r then
		if not aimLine then
			local line = Instance.new("Part")
			line.Name = "AimLine"
			line.Transparency = 0.65
			line.Anchored = true
			line.CanCollide = false
			line.CanQuery = false
			line.CanTouch = false
			line.Material = Enum.Material.Neon
			line.Color = Color3.fromRGB(255, 220, 90)
			line.Parent = workspace
			aimLine = line
		end
		local line = aimLine :: Part
		local origin = r.Position - Vector3.new(0, 2.4, 0)
		local target = Vector3.new(pos.X, origin.Y, pos.Z)
		-- 2026-10-20 会社：照準の線は、技の射程にかかわらず、その技の届く限界まで伸ばす
		local flat = target - origin
		if flat.Magnitude > 0.05 then
			target = origin + flat.Unit * Rules.AimLineLength
		end
		line.Size = Vector3.new(0.08, 0.08, math.max((target - origin).Magnitude, 0.1))
		line.CFrame = CFrame.lookAt((origin + target) * 0.5, target)
	end
end

local function fire(slot: number, target: Vector3?)
	if not enabled or Ui.inputBlocked() then
		return
	end
	local id = actives[slot]
	if not id then
		return
	end
	local w = Weapons.byId[id]
	if not w then
		return
	end
	local now = workspace:GetServerTimeNow()
	if (readyAt[slot] or 0) > now + 0.05 or now < castUntil or os.clock() - lastFire < 0.45 then
		return
	end
	lastFire = os.clock()
	local friendly = w.mechanic == "link" or w.mechanic == "quick" or w.mechanic == "bless" or w.mechanic == "guard" or w.mechanic == "fast"
	local dir = if friendly then rawFacing() else skillFacing(w)
	local r = root()
	if w.aim == "ground" and not target and r then
		if mouseMode() then
			target = mouseGround()
		elseif InputMode.get() == "gamepad" then
			target = r.Position + padAim * w.range
		end
	end
	-- 向きをそろえる（PC はすでにマウスの方を向いている）
	target = snapGround(w, target)
	if r and target then
		local d = Vector3.new(target.X - r.Position.X, 0, target.Z - r.Position.Z)
		if d.Magnitude > 0.5 then
			dir = d.Unit
		end
	end
	if r and not mouseMode() then
		r.CFrame = CFrame.lookAt(r.Position, r.Position + dir)
	end
	useSkill:FireServer(slot, { dir = dir, target = target })
end

-- ボタン -----------------------------------------------------------

-- 設定の技ボタンの大きさ（設計書 11.8 U-1）
local function buttonScale(): number
	return ClientSettings.get().buttonScale
end

-- スマホの技ボタン（右下 2 列）の横幅。ほかのボタンをその左に並べるのに使う
local function clusterSize(): (number, number, number)
	local compact = Ui.layoutTouch()
	local base = if compact then 66 elseif Ui.isGamepad() then 94 else 72
	return math.floor(base * buttonScale()), if compact then 8 else 14, if compact then 12 else 18
end

-- 右下の技ボタンのかたまりの高さ（ミニマップなどを重ねないため）
function Controls.clusterHeight(): number
	local size, gap, margin = clusterSize()
	return margin + 16 + 2 * (size + gap + 16) + 44 -- 上の 20 は PC のマウスの案内
end

function Controls.touchClusterWidth(): number
	local size, gap, margin = clusterSize()
	return margin + 2 * size + gap
end

local function layoutButtons()
	local touch = Ui.layoutTouch()
	local size, gap, margin = clusterSize()
	for slot, b in buttons do
		-- 右下に 2 列 × 2 段（2026-10-08 ユーザー指示：PC もスマホと同じく右下）
		-- スマホ：1 番は右下の親指の位置。PC：左の列が左クリック（1・長押し3）、右の列が右クリック（2・長押し4）
		local col = if touch then (slot - 1) % 2 else 1 - (slot - 1) % 2
		local row = math.floor((slot - 1) / 2)
		b.button.AnchorPoint = Vector2.new(1, 1)
		b.button.Position = UDim2.new(1, -(margin + col * (size + gap)), 1, -(margin + 16 + row * (size + gap + 16)))
		b.button.Size = UDim2.fromOffset(size, size)
		local badge = b.button:FindFirstChild("KeyBadge") :: Frame?
		if badge then
			badge.Size = UDim2.fromOffset(if Ui.isGamepad() then 32 else 22, if Ui.isGamepad() then 32 else 22)
		end
		local constraint = b.label:FindFirstChildOfClass("UITextSizeConstraint")
		if constraint then
			constraint.MaxTextSize = if Ui.isGamepad() then 17 else 13
		end
	end
	local hint = mouseHint
	if hint then
		hint.Visible = (Ui.isGamepad() or not touch) and next(buttons) ~= nil
		hint.Text = Locale.t(if Ui.isGamepad() then "controls.padHint" else "controls.mouseHint")
		hint.Position = UDim2.new(1, -margin, 1, -(margin + 2 * (size + gap + 16) + 6))
		-- コントローラー表示は文字が大きく、英語の案内は2行に折り返すので2行分の高さにする。
		hint.Size = UDim2.fromOffset(2 * size + gap + 40, if Ui.isGamepad() then 56 else 18)
	end
end

-- 技の説明の吹き出し（PC のマウスオーバー）
local tooltip: TextLabel? = nil
local tooltipOwner: Instance? = nil

local function showTooltip(owner: GuiObject, text: string)
	if not tooltip then
		local label = Ui.text(gui, "", {
			Name = "SkillTooltip",
			AnchorPoint = Vector2.new(0.5, 1),
			Size = UDim2.fromOffset(if Ui.isTouch() then 320 else math.min(520, Ui.viewportSize(workspace.CurrentCamera :: Camera).X - 32), 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 0.1,
			BackgroundColor3 = Ui.Theme.bg,
			TextSize = if Ui.isTouch() then 14 elseif Ui.isGamepad() then 18 else 20,
			TextWrapped = true,
			ZIndex = 20,
		})
		Ui.padding(label, 8)
		Ui.corner(label, 8)
		tooltip = label
	end
	local t = tooltip :: TextLabel
	tooltipOwner = owner
	t.Text = text
	local viewport = Ui.viewportSize(workspace.CurrentCamera :: Camera)
	local width = math.min(if Ui.isTouch() then 320 else 520, math.max(1, viewport.X - 32))
	t.Size = UDim2.fromOffset(width, 0)
	local center = owner.Position.X.Scale * viewport.X + owner.Position.X.Offset
	t.Position =
		UDim2.new(0, math.clamp(center, width / 2 + 8, viewport.X - width / 2 - 8), owner.Position.Y.Scale, owner.Position.Y.Offset - owner.Size.Y.Offset - 8)
	t.Visible = true
end

local function hideTooltip(owner: GuiObject)
	if tooltip and tooltipOwner == owner then
		tooltip.Visible = false
	end
end

local function rebuild()
	for _, b in buttons do
		b.button:Destroy()
	end
	table.clear(buttons)
	for slot, id in actives do
		local w = Weapons.byId[id]
		if w then
			-- 技ボタン（2026-10-08 ユーザー指示：もっと素敵に）。金の縁の丸い紋章、中に技の種類の絵、下に名前の帯、左上に操作の札
			local btn = Instance.new("TextButton")
			btn.Name = "Skill" .. slot
			btn.Text = ""
			btn.AutoButtonColor = false
			btn.Active = true -- ゲージを含む円全体が入力対象。
			btn.Selectable = false -- バンパー/トリガー専用。メニュー選択中の誤発動を避ける。
			btn.BackgroundColor3 = Color3.fromRGB(26, 20, 16)
			btn.BackgroundTransparency = 0.05
			btn.Parent = bar
			Ui.corner(btn, 999)
			local ring = Ui.stroke(btn, GOLD, 3)
			ring.Transparency = 0.85
			local gauge = Gauge.create(btn)
			local base = CATEGORY_COLOR[w.category] or Color3.fromRGB(80, 70, 90)
			local disk = Ui.frame(btn, {
				Name = "Disk",
				ClipsDescendants = true,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(Config.Presentation.SkillIcon.DiskScale, Config.Presentation.SkillIcon.DiskScale),
				BackgroundColor3 = base,
				ZIndex = 1,
			})
			Ui.corner(disk, 999)
			Ui.stroke(disk, Color3.fromRGB(20, 14, 10), 1.5)
			local diskGrad = Instance.new("UIGradient")
			diskGrad.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 110, 100))
			diskGrad.Rotation = 90
			diskGrad.Parent = disk
			local tint = if w.id == "staff_fireball" or w.id == "gstaff_flame"
				then Color3.fromRGB(230, 132, 65)
				elseif w.id == "staff_ice" then Color3.fromRGB(139, 217, 241)
				elseif w.system == "prayer" then Color3.fromRGB(157, 220, 159)
				else Color3.fromRGB(224, 185, 103)
			local illustration = Illustration.add(disk, w.id, tint)
			illustration.Name, illustration.AnchorPoint = "Icon", Vector2.new(0.5, 0.5)
			illustration.Position = UDim2.fromScale(0.5, 0.5)
			illustration.Size, illustration.ZIndex = UDim2.fromScale(Config.Presentation.SkillIcon.ArtScale, Config.Presentation.SkillIcon.ArtScale), 2
			local artCamera = illustration:FindFirstChildOfClass("Camera")
			if artCamera then
				artCamera.FieldOfView = Config.Presentation.SkillIcon.FieldOfView
			end

			-- 名前の帯（羊皮紙色。ボタンの下にはみ出す）
			local ribbon = Ui.frame(btn, {
				Name = "Ribbon",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.96),
				Size = UDim2.new(1.18, 0, 0, 20),
				BackgroundColor3 = Color3.fromRGB(233, 218, 182),
				ZIndex = 5,
			})
			Ui.corner(ribbon, 6)
			Ui.stroke(ribbon, Color3.fromRGB(120, 84, 40), 1.5)
			local label = Ui.text(ribbon, Locale.weaponName(w.id), {
				Name = "SkillName",
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextScaled = true,
				Font = Enum.Font.GothamBold,
				TextColor3 = Color3.fromRGB(58, 40, 26),
				ZIndex = 6,
			})
			local limit = Instance.new("UITextSizeConstraint")
			limit.MaxTextSize = if Ui.isGamepad() then 17 else 13
			limit.Parent = label
			Ui.padding(label, 2)
			local cover = Ui.frame(disk, {
				Size = UDim2.fromScale(1, 0),
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 0.3,
				ZIndex = 3,
			})
			Ui.corner(cover, 999)
			local cd = Ui.text(btn, "", {
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextSize = 26,
				Font = Enum.Font.GothamBlack,
				TextStrokeTransparency = 0.2,
				ZIndex = 4,
			})
			do
				local badge = Ui.frame(btn, {
					Name = "KeyBadge",
					Visible = not Ui.isTouch(),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.14, 0.14),
					Size = UDim2.fromOffset(if Ui.isGamepad() then 32 else 22, if Ui.isGamepad() then 32 else 22),
					BackgroundColor3 = GOLD,
					ZIndex = 7,
				})
				Ui.corner(badge, 999)
				Ui.stroke(badge, Color3.fromRGB(90, 60, 24), 1.5)
				Ui.text(badge, if Ui.isGamepad() then PadHints.name(PAD[slot]) else tostring(slot), {
					Name = "KeyLabel",
					Size = UDim2.fromScale(1, 1),
					TextXAlignment = Enum.TextXAlignment.Center,
					TextSize = if Ui.isGamepad() then 13 else 13,
					Font = Enum.Font.GothamBlack,
					TextColor3 = Color3.fromRGB(40, 26, 12),
					ZIndex = 8,
				})
				local icon = Instance.new("ImageLabel")
				icon.Name = "PadKeyIcon"
				icon.BackgroundTransparency = 1
				icon.Size = UDim2.fromScale(1, 1)
				icon.Image = InputMode.icon(PAD[slot])
				icon.Visible = Ui.isGamepad() and icon.Image ~= ""
				icon.ZIndex = 9
				icon.Parent = badge
				if icon.Visible then
					(badge:FindFirstChild("KeyLabel") :: TextLabel).Visible = false
				end
			end
			buttons[slot] = { button = btn, cover = cover, label = label, cd = cd, ring = ring, gauge = gauge, wasCooling = false }

			-- PC：マウスを乗せると技の説明（名前・威力・待ち時間・説明文。設計書 11.8 U-4）
			if not Ui.isTouch() then
				btn.MouseEnter:Connect(function()
					showTooltip(btn, Locale.weaponName(w.id) .. "\n" .. Locale.weaponDetail(w.id))
				end)
				btn.MouseLeave:Connect(function()
					hideTooltip(btn)
				end)
			end

			-- 絵やゲージの装飾は入力を奪わず、親の円ボタンへ届かせる。
			for _, child in btn:GetDescendants() do
				if child:IsA("GuiObject") then
					child.Active = false
				end
			end

			-- 押す・ドラッグ・離す
			local dragging = false
			local startPos = Vector2.zero
			local current: Vector3? = nil
			btn.InputBegan:Connect(function(input: InputObject)
				if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
					return
				end
				if input.UserInputType ~= Enum.UserInputType.Touch then
					fire(slot, nil)
					return
				end
				dragging = true
				touchAiming = true
				startPos = Vector2.new(input.Position.X, input.Position.Y)
				local r = root()
				current = if r then r.Position + skillFacing(w) * w.range else nil
				showIndicator(snapGround(w, current), w.radius or 4, w.range)
				local moveConn: RBXScriptConnection? = nil
				local endConn: RBXScriptConnection? = nil
				moveConn = UserInputService.InputChanged:Connect(function(changed: InputObject)
					if not dragging or changed ~= input then
						return
					end
					local rr = root()
					if not rr then
						return
					end
					local delta = Vector2.new(changed.Position.X, changed.Position.Y) - startPos
					if delta.Magnitude < 12 then
						current = rr.Position + skillFacing(w) * w.range
					else
						-- 画面の右＝東（+X）、画面の下＝南（+Z）。ドラッグ 120px で射程いっぱい
						local offset = Vector3.new(delta.X, 0, delta.Y) * (w.range / 120)
						if offset.Magnitude > w.range then
							offset = offset.Unit * w.range
						end
						current = rr.Position + offset
					end
					if workspace:GetServerTimeNow() < castUntil and current then
						local castDirection = current - rr.Position
						if castDirection.Magnitude > 0.5 then
							rr.CFrame = CFrame.lookAt(rr.Position, rr.Position + Vector3.new(castDirection.X, 0, castDirection.Z))
						end
					end
					showIndicator(snapGround(w, current), w.radius or 4, w.range)
				end)
				endConn = UserInputService.InputEnded:Connect(function(ended: InputObject)
					if ended ~= input then
						return
					end
					dragging = false
					touchAiming = false
					if moveConn then
						moveConn:Disconnect()
					end
					if endConn then
						endConn:Disconnect()
					end
					showIndicator(nil, 0)
					fire(slot, current)
				end)
			end)
		end
	end
	layoutButtons()
end

local function refreshCooldowns()
	local now = workspace:GetServerTimeNow()
	for slot, b in buttons do
		local id = actives[slot]
		local w = Weapons.byId[id]
		local ready = readyById[id] or readyAt[slot] or loadoutAt
		local left = ready - now
		local ratio, red, full = 0, false, false
		if left > 0 and w then
			b.wasCooling = true
			local total = durations[id] or (w.cooldown + w.castTime)
			ratio = 1 - math.clamp(left / math.max(total, 0.01), 0, 1)
			b.cover.Size = UDim2.fromScale(1, 1)
			b.button.BackgroundColor3 = Color3.fromRGB(48, 48, 55)
			b.cd.Text = ""
		else
			if b.wasCooling then
				b.wasCooling = false
				b.flashUntil = now + 0.28
			end
			b.cover.Size = UDim2.fromScale(1, 0)
			b.button.BackgroundColor3 = Color3.fromRGB(93, 75, 46)
			local hits = if player.Character then (player.Character:GetAttribute("TornadoCharge") or 0) else 0
			red = w ~= nil and ((w.mct or 0) > 0 or w.mechanic == "tornado")
			ratio = if red and w then Timing.ratio(w, ready, now, hits) else 1
			full = ratio >= 1
			b.cd.Text = ""
		end
		if red and now < (b.flashUntil or 0) then
			Gauge.update(b.gauge, 1, false, true, now)
		else
			Gauge.update(b.gauge, ratio, red, full, now)
		end
	end
end

-- 詠唱バー
local castBar: Frame
local castFill: Frame

local function refreshCastBar()
	local now = workspace:GetServerTimeNow()
	if now < castUntil and castSlot > 0 then
		castBar.Visible = true
		local w = Weapons.byId[actives[castSlot]]
		local total = if castDuration > 0 then castDuration elseif w then w.castTime else 1
		castFill.Size = UDim2.fromScale(1 - math.clamp((castUntil - now) / math.max(total, 0.01), 0, 1), 1)
	else
		castBar.Visible = false
	end
end

function Controls.start()
	if started then
		return
	end
	started = true
	local function resetPad()
		padMove = Vector3.zero
		stickAim = nil
		stickStrength = 0
		padAim = Vector3.new(0, 0, -1)
		table.clear(mouseHolds)
		showIndicator(nil, 0)
	end
	InputMode.Changed:Connect(function()
		resetPad()
		for slot, b in buttons do
			local badge = b.button:FindFirstChild("KeyBadge", true) :: Frame?
			if badge then
				badge.Visible = not Ui.isTouch()
			end
			local label = b.button:FindFirstChild("KeyLabel", true) :: TextLabel?
			local icon = b.button:FindFirstChild("PadKeyIcon", true) :: ImageLabel?
			if icon then
				icon.Image = InputMode.icon(PAD[slot])
				icon.Visible = Ui.isGamepad() and icon.Image ~= ""
			end
			if label then
				label.Text = if Ui.isGamepad() then PadHints.name(PAD[slot]) else tostring(slot)
				label.TextSize = if Ui.isGamepad() then 13 else 13
				label.Visible = not (icon and icon.Visible)
			end
		end
		layoutButtons()
	end)
	UserInputService.WindowFocusReleased:Connect(resetPad)
	pcall(function()
		UserInputService.GamepadDisconnected:Connect(resetPad)
	end)
	player.CharacterAdded:Connect(resetPad)
	-- 標準カメラ/GUIが先に消費した入力でも、ゲーム中のパッド操作を確実に処理する。
	ContextActionService:BindActionAtPriority("GuildPadSticks", function(_, state, input)
		InputMode.observe(input)
		local blocked = Ui.inputBlocked()
		local value = if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then Vector3.zero else input.Position
		local v = Vector2.new(value.X, value.Y)
		if blocked or v.Magnitude <= 0.2 then
			v = Vector2.zero
		end
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			padMove = Vector3.new(v.X, 0, -v.Y)
			if padMove.Magnitude > 1 then
				padMove = padMove.Unit
			end
			if padMove.Magnitude > 0 and not stickAim then
				padAim = padMove.Unit
			end
		else
			stickStrength = math.clamp(v.Magnitude, 0, 1)
			stickAim = if stickStrength > 0 then Vector3.new(v.X, 0, -v.Y).Unit else nil
			if stickAim then
				padAim = stickAim
			end
		end
		return if blocked then Enum.ContextActionResult.Pass else Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 10, Enum.KeyCode.Thumbstick1, Enum.KeyCode.Thumbstick2)
	ContextActionService:BindActionAtPriority("GuildPadSkills", function(_, state, input)
		InputMode.observe(input)
		if Ui.inputBlocked() then
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin then
			local slot = table.find(PAD, input.KeyCode)
			if slot then
				lastPadSlot = slot
				fire(slot, nil)
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 10, table.unpack(PAD))
	local arrows: { [string]: boolean } = {}
	local function stopArrows()
		table.clear(arrows)
		local h = humanoid()
		if h then
			h:Move(Vector3.zero, false)
		end
	end
	ContextActionService:BindActionAtPriority("GuildArrowMovement", function(_, state, input)
		if Ui.inputBlocked() then
			stopArrows()
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin then
			arrows[input.KeyCode.Name] = true
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			arrows[input.KeyCode.Name] = nil
			if next(arrows) == nil then
				stopArrows()
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 1, Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left, Enum.KeyCode.Right)
	UserInputService.WindowFocusReleased:Connect(stopArrows)
	RunService:BindToRenderStep("GuildArrowMovement", Enum.RenderPriority.Character.Value + 1, function()
		if next(arrows) == nil then
			return
		end
		if Ui.inputBlocked() then
			stopArrows()
			return
		end
		local h = humanoid()
		if h and h.Health > 0 then
			local dir = Vector3.new(
				(if arrows["Right"] then 1 else 0) - (if arrows["Left"] then 1 else 0),
				0,
				(if arrows["Down"] then 1 else 0) - (if arrows["Up"] then 1 else 0)
			)
			h:Move(if dir.Magnitude > 0 then dir.Unit else Vector3.zero, false)
		end
	end)
	RunService:BindToRenderStep("GuildPadMovement", Enum.RenderPriority.Character.Value + 2, function()
		if InputMode.get() ~= "gamepad" then
			return
		end
		local h = humanoid()
		if h and h.Health > 0 then
			if Ui.inputBlocked() then
				padMove = Vector3.zero
				stickAim = nil
				stickStrength = 0
			end
			h:Move(padMove, false)
		end
	end)
	ClientSettings.Changed:Connect(function()
		layoutButtons()
	end)
	-- Practice can begin while a lobby menu is open; keep its controls below the menu.
	gui = Ui.screen("SkillBar", 4)
	bar = Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	castBar = Ui.frame(gui, {
		Name = "CastBar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.62, 0),
		Size = UDim2.new(0, 160, 0, 10),
		BackgroundColor3 = Color3.fromRGB(20, 20, 30),
		Visible = false,
	})
	Ui.corner(castBar, 6)
	castFill = Ui.frame(castBar, { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(120, 200, 255) })
	Ui.corner(castFill, 6)
	-- PC：マウスの操作の案内（技ボタンの上）
	mouseHint = Ui.text(gui, Locale.t("controls.mouseHint"), {
		Name = "MouseHint",
		AnchorPoint = Vector2.new(1, 1),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		TextColor3 = Color3.fromRGB(255, 232, 170),
		TextStrokeTransparency = 0.3,
		Visible = false,
	})

	Net.event("SkillResult").OnClientEvent:Connect(function(data: any)
		if data.t == "loadout" then
			actives = data.actives
			table.clear(readyAt)
			readyById = data.readyById or {}
			durations = data.durations or {}
			castUntil, castSlot = 0, 0
			loadoutAt = workspace:GetServerTimeNow()
			rebuild()
		elseif data.t == "cooldown" then
			local id = data.weapon or actives[data.slot]
			if id then
				readyById[id] = data.readyAt
				if data.duration then
					durations[id] = data.duration
				end
			end
			readyAt[data.slot] = data.readyAt
			if not data.syncOnly then
				castUntil = data.castUntil
				castDuration = math.max(0, castUntil - workspace:GetServerTimeNow())
				castSlot = data.slot
			end
		elseif data.t == "castInterrupted" then
			castUntil = 0
			Ui.toast("skill.castInterrupted", "error")
		elseif data.t == "denied" then
			local t = os.clock()
			if t - lastDenied > 1.2 and data.reason then
				lastDenied = t
				Ui.toast(data.reason, "error")
				if data.reason == "skill.noTarget" then
					require(script.Parent.Sfx).play("swing", { volume = 0.25 })
				end
			end
		end
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or Ui.inputBlocked() then
			return
		end
		local slot = table.find(KEYS, input.KeyCode) or table.find(ALT_KEYS, input.KeyCode)
		if mouseMode() then
			-- 左・右クリックは離したときに技1・2。長く押したら（HOLD_SECONDS）その時点で技3・4
			local which = if input.UserInputType == Enum.UserInputType.MouseButton1
				then 1
				elseif input.UserInputType == Enum.UserInputType.MouseButton2 then 2
				else nil
			if which then
				mouseHolds[which] = { at = os.clock(), fired = false }
				return
			end
		end
		if slot then
			fire(slot, nil)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		local which = if input.UserInputType == Enum.UserInputType.MouseButton1
			then 1
			elseif input.UserInputType == Enum.UserInputType.MouseButton2 then 2
			else nil
		if not which then
			return
		end
		local hold = mouseHolds[which]
		mouseHolds[which] = nil
		if hold and not hold.fired and not UserInputService:GetFocusedTextBox() then
			fire(which, nil)
		end
	end)
	-- 長押しの判定（押している間、時間がたったら技3・4）
	RunService.Heartbeat:Connect(function()
		for which, hold in mouseHolds do
			if not hold.fired and os.clock() - hold.at >= HOLD_SECONDS then
				hold.fired = true
				fire(which + 2, nil)
			end
		end
	end)

	-- PC：マウスの方向を向く（移動の向きではなく）
	RunService.RenderStepped:Connect(function()
		refreshCooldowns()
		refreshCastBar()
		local h = humanoid()
		local r = root()
		if not h or not r or h.Health <= 0 then
			showIndicator(nil, 0)
			return
		end
		if not enabled or Ui.inputBlocked() then
			h.AutoRotate = true
			showIndicator(nil, 0)
			return
		end
		local pad = InputMode.get() == "gamepad"
		local aimByPointer = mouseMode() or pad
		local castingWeapon = if workspace:GetServerTimeNow() < castUntil then Weapons.byId[actives[castSlot] or ""] else nil
		h.AutoRotate = not aimByPointer
		if aimByPointer then
			local d = skillFacing(castingWeapon)
			r.CFrame = CFrame.lookAt(r.Position, r.Position + d)
		end
		if workspace:GetServerTimeNow() < castUntil and os.clock() - lastCastAim >= 0.1 then
			lastCastAim = os.clock()
			local w = Weapons.byId[actives[castSlot] or ""]
			local target = if mouseMode() then mouseGround() elseif pad and w then r.Position + padAim * w.range else nil
			useSkill:FireServer(castSlot, { dir = skillFacing(w), target = target, updateAim = true })
		end
		if castingWeapon and castingWeapon.kind == "projectile" then
			showIndicator(r.Position + skillFacing(castingWeapon) * castingWeapon.range, 0.65, castingWeapon.range)
		elseif pad and stickStrength > 0 then
			local w = Weapons.byId[actives[lastPadSlot] or ""]
			if w then
				showIndicator(snapGround(w, r.Position + padAim * w.range), w.radius or 2, w.range)
			end
		elseif pad or (not castingWeapon and not touchAiming) then
			showIndicator(nil, 0)
		end
	end)
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(layoutButtons)
end

-- 技ボタンと照準を使うか（ロビーの練習場の出入りで切り替える）
function Controls.setEnabled(value: boolean)
	enabled = value
	if gui then
		gui.Enabled = value
	end
	if not value then
		showIndicator(nil, 0)
	end
end

return Controls
