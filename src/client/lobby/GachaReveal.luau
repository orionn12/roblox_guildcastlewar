--!strict
-- ガチャで引いた装備の受け取り演出（2026-10-08 ユーザー指示：取得が地味）。
-- どの装備も同じ演出（★などのレア表示・レア別の演出はしない。設計書 6）。新しい装備は「NEW!」、重複はポイントの札。
-- 宝箱が開いて光が広がり、札が1枚ずつめくれて出る。画面を押すと最後まで飛ばせる。「受け取る」で閉じる。

local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Weapons = require(Shared.Data.Weapons)
local Passives = require(Shared.Data.Passives)
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))

local GachaReveal = {}
local Illustration = require(game:GetService("ReplicatedStorage").ClientCommon.Illustration)

local T = Ui.Theme
local L = Locale.t
local GOLD = Color3.fromRGB(235, 190, 90)
local PARCHMENT = Color3.fromRGB(233, 218, 182)
local INK = Color3.fromRGB(58, 40, 26)

local CATEGORY_ICON: { [string]: string } = {
	sword = "⚔",
	fist = "✊",
	shield = "🛡",
	staff = "🔮",
	gstaff = "🔥",
	greatstaff = "🔥",
	prayer = "☀",
	scripture = "📖",
	trap = "🪤",
	bow = "🏹",
	dagger = "🗡",
	tool = "🔨",
	banner = "🚩",
	cannon = "💣",
}
local PASSIVE_ICON = "📜"

local function describe(id: string): (string, string, string)
	local w = Weapons.byId[id]
	local passive = Passives.byId[id]
	local kind = if w then "active" elseif passive then "passive" else nil
	local detail = (if kind then L("exchange.kind." .. kind) .. " · " else "") .. Locale.itemSystem(id)
	if w then
		-- 設計書 5章：ガチャで出た技に、系統・使える職に加えて種類・属性を表示
		detail ..= " · " .. Locale.weaponCombat(id)
	end
	return Locale.itemName(id), detail, if w then CATEGORY_ICON[w.category] or "⚔" elseif passive then PASSIVE_ICON else "?"
end

local function tween(inst: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?)
	local ok, t = pcall(function()
		return TweenService:Create(inst, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	end)
	if ok and t then
		t:Play()
	end
end

local function chime(pitch: number)
	pcall(function()
		local s = Instance.new("Sound")
		s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		s.Volume = 0.45
		s.PlaybackSpeed = pitch
		s.Parent = game:GetService("SoundService")
		s:Play()
		task.delay(2, function()
			s:Destroy()
		end)
	end)
end

export type Result = { id: string, duplicate: boolean?, points: number? }

-- results を順に見せる。閉じたら onClosed
function GachaReveal.show(screen: ScreenGui, results: { Result }, onClosed: (() -> ())?)
	local old = screen:FindFirstChild("GachaReveal")
	if old then
		old:Destroy()
	end
	local root = Instance.new("TextButton")
	root.Name = "GachaReveal"
	root.Text = ""
	root.AutoButtonColor = false
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(14, 10, 8)
	root.BackgroundTransparency = 1
	root.ZIndex = 60
	root.Parent = screen
	root.Selectable = false
	tween(root, 0.25, { BackgroundTransparency = 0.25 })

	-- 光の筋（ゆっくり回る）
	local rays = Ui.frame(root, {
		Name = "Rays",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.fromOffset(10, 10),
		BackgroundTransparency = 1,
		ZIndex = 61,
	})
	for k = 0, 11 do
		-- 中心で回す入れ物（高さは光の長さの2倍）の上半分に光を置く
		local holder = Ui.frame(rays, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(if k % 2 == 0 then 26 else 14, 20),
			Rotation = k * 30,
			BackgroundTransparency = 1,
			ZIndex = 61,
		})
		local ray = Ui.frame(holder, {
			Size = UDim2.fromScale(1, 0.5),
			BackgroundColor3 = GOLD,
			BackgroundTransparency = 0.5,
			ZIndex = 61,
		})
		local g = Instance.new("UIGradient")
		g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.7, 0.35), NumberSequenceKeypoint.new(1, 0.1) })
		g.Rotation = 90
		g.Parent = ray
		tween(holder, 0.7, { Size = UDim2.fromOffset(if k % 2 == 0 then 40 else 20, 1000) }, Enum.EasingStyle.Back)
	end
	local glow = Ui.frame(root, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = Color3.fromRGB(255, 236, 170),
		BackgroundTransparency = 0.1,
		ZIndex = 62,
	})
	Ui.corner(glow, 999)
	tween(glow, 0.5, { Size = UDim2.fromOffset(240, 240), BackgroundTransparency = 0.75 })
	local spin: RBXScriptConnection? = nil
	spin = RunService.RenderStepped:Connect(function(dt: number)
		if not rays.Parent then
			if spin then
				spin:Disconnect()
			end
			return
		end
		rays.Rotation += dt * 12
	end)

	-- 宝箱（開く）
	local chest = Ui.frame(root, {
		Name = "Chest",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		Size = UDim2.fromOffset(120, 70),
		BackgroundColor3 = Color3.fromRGB(120, 76, 42),
		ZIndex = 63,
	})
	Ui.corner(chest, 8)
	Ui.stroke(chest, GOLD, 3)
	Ui.frame(chest, { Size = UDim2.new(1, 0, 0, 6), Position = UDim2.fromScale(0, 0.45), BackgroundColor3 = GOLD, ZIndex = 64 })
	local lid = Ui.frame(chest, {
		Name = "Lid",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, 2),
		Size = UDim2.new(1, 6, 0, 34),
		BackgroundColor3 = Color3.fromRGB(136, 88, 50),
		ZIndex = 64,
	})
	Ui.corner(lid, 12)
	Ui.stroke(lid, GOLD, 3)
	local lock = Ui.frame(
		chest,
		{ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.45), Size = UDim2.fromOffset(18, 22), BackgroundColor3 = GOLD, ZIndex = 65 }
	)
	Ui.corner(lock, 4)
	chime(0.8)
	task.delay(0.35, function()
		if lid.Parent then
			tween(lid, 0.35, { Rotation = -28, Position = UDim2.new(0.5, -18, 0, -10) }, Enum.EasingStyle.Back)
			chime(1.1)
		end
	end)

	-- 札を並べる枠（1回なら大きく1枚、10回なら5×2）
	local count = #results
	local cols = if count <= 1 then 1 elseif count <= 5 then count else 5
	local rows = math.ceil(count / cols)
	local cardW, cardH = if count <= 1 then 220 else 132, if count <= 1 then 250 else 150
	local gap = 10
	local topInset = 0
	pcall(function()
		if not screen.IgnoreGuiInset then
			topInset = game:GetService("GuiService"):GetGuiInset().Y
		end
	end)
	local grid = Ui.frame(root, {
		Name = "Cards",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -topInset / 2),
		Size = UDim2.fromOffset(cols * cardW + (cols - 1) * gap, rows * cardH + (rows - 1) * gap),
		BackgroundTransparency = 1,
		ZIndex = 66,
	})
	local scale = Instance.new("UIScale")
	scale.Parent = grid
	local function fit()
		local vp = Ui.viewportSize(workspace.CurrentCamera :: Camera)
		local need = Vector2.new(cols * cardW + (cols - 1) * gap + 40, rows * cardH + (rows - 1) * gap + 110)
		scale.Scale = math.min(1, (vp.X - 20) / need.X, (vp.Y - 60) / need.Y)
	end
	fit()

	local revealed = 0
	local function revealCard(i: number)
		local res = results[i]
		local name, kind, _icon = describe(res.id)
		local col = (i - 1) % cols
		local row = math.floor((i - 1) / cols)
		local slot = Ui.frame(grid, {
			Name = "GachaCard",
			Position = UDim2.fromOffset(col * (cardW + gap) + cardW / 2, row * (cardH + gap) + cardH / 2),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(4, cardH),
			BackgroundColor3 = PARCHMENT,
			ZIndex = 67,
		})
		Ui.corner(slot, 10)
		Ui.stroke(slot, GOLD, 3)
		local inner = Ui.frame(slot, { Size = UDim2.new(1, -12, 1, -12), Position = UDim2.fromOffset(6, 6), BackgroundTransparency = 1, ZIndex = 68 })
		local crest = Ui.frame(inner, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 6),
			Size = UDim2.fromOffset(if count <= 1 then 96 else 60, if count <= 1 then 96 else 60),
			BackgroundColor3 = Color3.fromRGB(96, 58, 34),
			ZIndex = 69,
		})
		Ui.corner(crest, 999)
		Ui.stroke(crest, GOLD, 2)
		local art = Illustration.add(crest, res.id)
		art.Size = UDim2.fromScale(1, 1)
		art.Position = UDim2.fromOffset(0, 0)
		local nameLabel = Ui.text(inner, name, {
			Name = "CardName",
			Position = UDim2.new(0, 0, 0, if count <= 1 then 112 else 70),
			Size = UDim2.new(1, 0, 0, if count <= 1 then 54 else 36),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextWrapped = true,
			TextScaled = true,
			Font = Enum.Font.GothamBold,
			TextColor3 = INK,
			ZIndex = 69,
		})
		local limit = Instance.new("UITextSizeConstraint")
		limit.MaxTextSize = if count <= 1 then 26 else 17
		limit.Parent = nameLabel
		Ui.text(inner, kind, {
			Position = UDim2.new(0, 0, 0, if count <= 1 then 168 else 106),
			Size = UDim2.new(1, 0, 0, 16),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = if count <= 1 then 16 else 14,
			TextColor3 = Color3.fromRGB(110, 86, 60),
			ZIndex = 69,
		})
		local tag = Ui.text(inner, if res.duplicate then L("gacha.pointBadge", { n = res.points or 0 }) else L("gacha.new"), {
			Name = "CardTag",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, 0),
			Size = UDim2.new(0.8, 0, 0, if count <= 1 then 28 else 20),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = if count <= 1 then 18 else 13,
			Font = T.bold,
			BackgroundColor3 = if res.duplicate then Color3.fromRGB(120, 108, 92) else Color3.fromRGB(150, 52, 40),
			BackgroundTransparency = 0,
			TextColor3 = Color3.fromRGB(255, 244, 220),
			ZIndex = 69,
		})
		Ui.corner(tag, 6)
		-- めくれて出る（幅が広がる）＋ 光る縁
		tween(slot, 0.28, { Size = UDim2.fromOffset(cardW, cardH) }, Enum.EasingStyle.Back)
		local flash =
			Ui.frame(slot, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(255, 240, 190), BackgroundTransparency = 0.1, ZIndex = 72 })
		Ui.corner(flash, 10)
		tween(flash, 0.45, { BackgroundTransparency = 1 })
		chime(1.2 + (i % 5) * 0.08)
	end

	local finished = false
	local received = false
	local function receive()
		if received then
			return
		end
		received = true
		root:Destroy()
		if onClosed then
			onClosed()
		end
	end
	local function finish()
		if finished then
			return
		end
		finished = true
		while revealed < count do
			revealed += 1
			revealCard(revealed)
		end
		tween(chest, 0.3, { BackgroundTransparency = 1 })
		chest.Visible = false
		-- 札の下に置く（札と一緒に縮む）
		Ui.button(grid, L("gacha.receive"), receive, {
			Name = "GachaReceive",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 1, 16),
			Size = UDim2.fromOffset(220, 48),
			BackgroundColor3 = T.accent,
			TextColor3 = T.bg,
			ZIndex = 75,
		})
	end
	Ui.modal(root, function()
		if finished then
			receive()
		else
			finish()
		end
	end)

	task.delay(0.75, function()
		if not root.Parent then
			return
		end
		chest.Visible = false
		for i = 1, count do
			if finished or not root.Parent then
				return
			end
			revealed = i
			revealCard(i)
			task.wait(if count <= 1 then 0.1 else 0.16)
		end
		finish()
	end)
	-- 画面を押すと最後まで飛ばす（受け取るボタンが出た後は、ボタンで閉じる）
	root.Activated:Connect(function()
		if not finished and revealed > 0 then
			finish()
		end
	end)
	return root
end

return GachaReveal
