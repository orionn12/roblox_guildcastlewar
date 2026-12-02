--!strict
-- 12/2ユーザー（#458）：城を取った／取られたときの知らせ。枠を使わず、画面の中央に
-- 取ったギルドの旗（上から降りてきてはためく）と、光って現れて消える文字を出す。
-- 取ったときは陣営の色の光、取られたときは少し暗い色。音は Hud が鳴らす（11/28の音のまま）。
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Splash = {}

local SLICES = 12 -- 旗の布を縦に切った数（ずらして揺らすと、はためいて見える）
local GOLD = Color3.fromRGB(226, 190, 112)
local DARK = Color3.fromRGB(16, 12, 20)
local SHOW_SECONDS = 3.2
local FADE_SECONDS = 0.6

export type Options = {
	title: string,
	sub: string,
	note: string?,
	color: Color3, -- 文字の色（味方の青／敵の橙）
	flagColor: Color3?, -- 旗の色（ギルドの色）
	image: number?, -- ギルドの紋章の絵
	icon: string?, -- 絵がないときの図柄
	lost: boolean?,
}

local serial = 0
local flutter: RBXScriptConnection? = nil

local function frame(parent: Instance, name: string, props: { [string]: any }): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.BackgroundTransparency = 1
	f.Active = false
	for k, v in props do
		(f :: any)[k] = v
	end
	f.Parent = parent
	return f
end

local function label(parent: Instance, name: string, props: { [string]: any }, maxSize: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.AnchorPoint = Vector2.new(0.5, 0)
	l.TextScaled = true
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeColor3 = DARK
	l.TextStrokeTransparency = 0.25
	l.Text = ""
	l.Active = false
	for k, v in props do
		(l :: any)[k] = v
	end
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maxSize
	limit.Parent = l
	l.Parent = parent
	return l
end

local function corner(parent: Instance, scale: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scale, 0)
	c.Parent = parent
end

function Splash.build(gui: Instance, touch: boolean): Frame
	local fw, fh = if touch then 92 else 124, if touch then 118 else 158
	local titleH, subH, noteH = if touch then 44 else 60, if touch then 22 else 28, if touch then 18 else 22
	local root = frame(gui, "CaptureSplash", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		-- 象徴を割った人のカメラは象徴を真ん中に写すので、砕ける演出を隠さないよう上寄りに出す
		Position = UDim2.fromScale(0.5, if touch then 0.33 else 0.3),
		Size = UDim2.new(0.92, 0, 0, fh + titleH + subH + noteH + 40),
		Visible = false,
		ZIndex = 41,
	})
	root:SetAttribute("FlagHeight", fh)
	local maxSize = Instance.new("UISizeConstraint")
	maxSize.MaxSize = Vector2.new(780, 460)
	maxSize.Parent = root
	-- 後ろの光（陣営の色。取られたときは暗い色）
	local glow = frame(root, "Glow", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, fh * 0.55),
		Size = UDim2.fromOffset(fh * 2.6, fh * 2.6),
		ZIndex = 41,
	})
	for i, size in { 1, 0.72, 0.46 } do
		local ring = frame(glow, "Light" .. i, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(size, size),
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 41,
		})
		corner(ring, 0.5)
	end
	-- 旗：金の竿に、ギルドの色の布（下が燕尾）と紋章
	local flag = frame(root, "Flag", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 0),
		Size = UDim2.fromOffset(fw, fh),
		ZIndex = 43,
	})
	local pole = frame(flag, "Pole", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, 2),
		Size = UDim2.new(1.3, 0, 0, if touch then 5 else 7),
		BackgroundColor3 = GOLD,
		BackgroundTransparency = 0,
		ZIndex = 45,
	})
	corner(pole, 0.5)
	for _, x in { 0, 1 } do
		local knob = frame(pole, "Finial", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, 0.5),
			Size = UDim2.fromOffset(if touch then 10 else 14, if touch then 10 else 14),
			BackgroundColor3 = GOLD,
			BackgroundTransparency = 0,
			ZIndex = 45,
		})
		corner(knob, 0.5)
	end
	local cloth = frame(flag, "Cloth", { Size = UDim2.fromScale(1, 1), ZIndex = 43 })
	for i = 1, SLICES do
		local u = (i - 0.5) / SLICES
		local length = 0.8 + 0.2 * math.abs(u * 2 - 1) -- 真ん中が短い燕尾
		local slice = frame(cloth, "Slice" .. i, {
			Position = UDim2.fromScale((i - 1) / SLICES, 0),
			Size = UDim2.new(1 / SLICES, 1, length, 0),
			BackgroundColor3 = Color3.new(1, 1, 1),
			ZIndex = 43,
		})
		slice:SetAttribute("Length", length)
		local shade = Instance.new("UIGradient")
		shade.Rotation = 90
		shade.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(170, 170, 170))
		shade.Parent = slice
		frame(slice, "Fringe", {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, if touch then 4 else 5),
			BackgroundColor3 = GOLD,
			ZIndex = 44,
		})
	end
	local crestIcon = label(cloth, "CrestIcon", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.fromScale(0.62, 0.48),
		ZIndex = 45,
	}, 80)
	crestIcon.TextStrokeTransparency = 1
	local crest = Instance.new("ImageLabel")
	crest.Name = "Crest"
	crest.BackgroundTransparency = 1
	crest.AnchorPoint = Vector2.new(0.5, 0.5)
	crest.Position = UDim2.fromScale(0.5, 0.4)
	crest.Size = UDim2.fromScale(0.7, 0.55)
	crest.ScaleType = Enum.ScaleType.Fit
	crest.ZIndex = 46
	crest.Parent = cloth
	-- 文字：旗の下に。光って現れ、少しして消える
	local y = fh + 16
	local title = label(root, "Title", {
		Position = UDim2.new(0.5, 0, 0, y),
		Size = UDim2.new(1, 0, 0, titleH),
		Font = Enum.Font.GothamBlack,
		ZIndex = 46,
	}, if touch then 34 else 52)
	local glowStroke = Instance.new("UIStroke")
	glowStroke.Name = "Glow"
	glowStroke.Thickness = if touch then 2 else 3
	glowStroke.Transparency = 0.45
	glowStroke.Parent = title
	-- 文字の上を光が横切る（同じ文字を白で重ね、細い帯だけ見せる）
	local shine = label(root, "TitleShine", {
		Position = title.Position,
		Size = title.Size,
		Font = Enum.Font.GothamBlack,
		TextStrokeTransparency = 1,
		ZIndex = 47,
	}, if touch then 34 else 52)
	local band = Instance.new("UIGradient")
	band.Name = "Band"
	band.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.15),
		NumberSequenceKeypoint.new(0.58, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	band.Rotation = 20
	band.Parent = shine
	y += titleH + 4
	label(root, "Sub", {
		Position = UDim2.new(0.5, 0, 0, y),
		Size = UDim2.new(0.9, 0, 0, subH),
		Font = Enum.Font.GothamBold,
		TextColor3 = Color3.fromRGB(244, 236, 214),
		ZIndex = 46,
	}, if touch then 18 else 24)
	y += subH + 2
	label(root, "Note", {
		Position = UDim2.new(0.5, 0, 0, y),
		Size = UDim2.new(0.9, 0, 0, noteH),
		Font = Enum.Font.GothamBold,
		TextColor3 = Color3.fromRGB(214, 206, 190),
		ZIndex = 46,
	}, if touch then 15 else 18)
	return root
end

local function tween(target: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?, delay: number?)
	TweenService:Create(target, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out, 0, false, delay or 0), props)
		:Play()
end

function Splash.show(root: Frame, o: Options)
	serial += 1
	local mine = serial
	local fh = tonumber(root:GetAttribute("FlagHeight")) or 150
	local flag = root:FindFirstChild("Flag") :: Frame
	local cloth = flag:FindFirstChild("Cloth") :: Frame
	local glow = root:FindFirstChild("Glow") :: Frame
	local title = root:FindFirstChild("Title") :: TextLabel
	local shine = root:FindFirstChild("TitleShine") :: TextLabel
	local sub = root:FindFirstChild("Sub") :: TextLabel
	local note = root:FindFirstChild("Note") :: TextLabel
	local crest = cloth:FindFirstChild("Crest") :: ImageLabel
	local crestIcon = cloth:FindFirstChild("CrestIcon") :: TextLabel
	local lost = o.lost == true
	local base = o.flagColor or o.color
	if lost then
		base = base:Lerp(DARK, 0.35)
	end
	title.Text, shine.Text, sub.Text, note.Text = o.title, o.title, o.sub, o.note or ""
	note.Visible = o.note ~= nil
	title.TextColor3 = o.color
	local stroke = title:FindFirstChild("Glow") :: UIStroke
	stroke.Color = if lost then DARK else o.color
	crest.Image = if o.image then `rbxthumb://type=Asset&id={o.image}&w=150&h=150` else ""
	crestIcon.Text = if o.image then "" else (o.icon or "🏰")
	-- 光の色：取ったときは陣営の色、取られたときは暗い色
	local light = if lost then Color3.fromRGB(40, 26, 44) else o.color
	for i, ring in glow:GetChildren() do
		if ring:IsA("Frame") then
			ring.BackgroundColor3 = light
			ring.BackgroundTransparency = 1
			tween(ring, 0.5, { BackgroundTransparency = if lost then 0.72 + i * 0.06 else 0.84 + i * 0.04 }, nil, nil, 0.25)
		end
	end
	glow.Size = UDim2.fromOffset(fh * 1.2, fh * 1.2)
	tween(glow, 0.7, { Size = UDim2.fromOffset(fh * 2, fh * 2) }, nil, nil, 0.2)
	-- 旗が上から降りてくる
	for _, slice in cloth:GetChildren() do
		if slice:IsA("Frame") then
			slice.BackgroundColor3 = base
			slice.BackgroundTransparency = 0
			local fringe = slice:FindFirstChild("Fringe") :: Frame?
			if fringe then
				fringe.BackgroundTransparency = 0
			end
		end
	end
	crest.ImageTransparency, crestIcon.TextTransparency = 0, 0
	for _, part in flag:GetDescendants() do
		if part:IsA("Frame") and part.Name ~= "Cloth" and not part.Name:match("^Slice") and part.Name ~= "Fringe" then
			part.BackgroundTransparency = 0
		end
	end
	flag.Position = UDim2.new(0.5, 0, 0, -fh - 160)
	flag.Rotation = 0
	tween(flag, 0.6, { Position = UDim2.new(0.5, 0, 0, 0) }, Enum.EasingStyle.Back)
	-- 文字は少し遅れて、光りながら現れる
	for _, l in { title, sub, note } do
		l.TextTransparency, l.TextStrokeTransparency = 1, 1
		tween(l, 0.45, { TextTransparency = 0, TextStrokeTransparency = 0.25 }, nil, nil, 0.4)
	end
	stroke.Transparency = 1
	tween(stroke, 0.45, { Transparency = 0.45 }, nil, nil, 0.4)
	shine.TextTransparency = 0
	local band = shine:FindFirstChild("Band") :: UIGradient
	band.Offset = Vector2.new(-1, 0)
	tween(band, 0.9, { Offset = Vector2.new(1, 0) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 0.65)
	root.Visible = true
	-- 布をはためかせる
	if flutter then
		flutter:Disconnect()
	end
	local started = os.clock()
	local slices = {}
	for i = 1, SLICES do
		table.insert(slices, cloth:FindFirstChild("Slice" .. i) :: Frame)
	end
	flutter = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		local calm = math.clamp(1 - t / 6, 0.35, 1)
		flag.Rotation = math.sin(t * 2.1) * 2.5 * calm
		for i, slice in slices do
			local wave = math.sin(t * 5.2 - i * 0.6)
			local length = tonumber(slice:GetAttribute("Length")) or 1
			slice.Position = UDim2.new((i - 1) / SLICES, 0, 0, wave * 3.5 * (i / SLICES) * calm)
			slice.Size = UDim2.new(1 / SLICES, 1, length, 0)
			slice.BackgroundColor3 = base:Lerp(DARK, 0.12 + 0.12 * wave)
		end
	end)
	task.delay(SHOW_SECONDS, function()
		if mine ~= serial then
			return
		end
		for _, l in { title, sub, note, shine } do
			tween(l, FADE_SECONDS, { TextTransparency = 1, TextStrokeTransparency = 1 }, nil, Enum.EasingDirection.In)
		end
		tween(stroke, FADE_SECONDS, { Transparency = 1 }, nil, Enum.EasingDirection.In)
		tween(flag, FADE_SECONDS, { Position = UDim2.new(0.5, 0, 0, -24) }, nil, Enum.EasingDirection.In)
		for _, part in flag:GetDescendants() do
			if part:IsA("Frame") and part.Name ~= "Cloth" then
				tween(part, FADE_SECONDS, { BackgroundTransparency = 1 }, nil, Enum.EasingDirection.In)
			end
		end
		tween(crest, FADE_SECONDS, { ImageTransparency = 1 }, nil, Enum.EasingDirection.In)
		tween(crestIcon, FADE_SECONDS, { TextTransparency = 1 }, nil, Enum.EasingDirection.In)
		for _, ring in glow:GetChildren() do
			if ring:IsA("Frame") then
				tween(ring, FADE_SECONDS, { BackgroundTransparency = 1 }, nil, Enum.EasingDirection.In)
			end
		end
		task.delay(FADE_SECONDS + 0.05, function()
			if mine == serial then
				root.Visible = false
				if flutter then
					flutter:Disconnect()
					flutter = nil
				end
			end
		end)
	end)
end

return Splash
