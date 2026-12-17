--!strict
-- 12/1（#456）：光と闇のフィールドを、術者を中心にした地面の円で見せる（前は画面全体の四角い幕）。
-- 目くらましにかかった人には円の中を濃く覆い（#429の濃さ）、円の外へ向かって少しずつ薄れる帯をつける。
-- かかっていない人には円の縁だけをぼんやり光らせる（光）・暗くする（闇）。闇は敵には見せない（前と同じ）。
-- 画面の横長の帯を行ごとに並べ、地面の円を画面に写した形に合わせる（遠近で上下がゆがんでも円に見える）。
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Rules = require(game:GetService("ReplicatedStorage").Shared.SkillRules)

local Fields = {}

export type Field = {
	kind: "light" | "dark",
	pos: Vector3,
	radius: number,
	startedAt: number,
	endsAt: number,
	model: Model?,
	guild: string?,
}

local BAND = 8 -- 縁の帯の幅（外へ向かって薄れる）
local ROW_PIXELS = 3 -- 1行の高さ（細かいほど縁がなめらか）
local MAX_ROWS = 260
local SEGMENTS = 48
local LOOK = {
	dark = {
		color = Color3.fromRGB(12, 8, 22),
		allyColor = Color3.fromRGB(55, 35, 95),
		core = 0.06,
		edge = 0.06,
		watchCore = 0.88,
		watchEdge = 0.5,
	},
	light = {
		color = Color3.fromRGB(245, 248, 255),
		allyColor = Color3.fromRGB(255, 240, 190),
		core = 0.06,
		edge = 0.06,
		watchCore = 0.9,
		watchEdge = 0.45,
	},
}

local active: { Field } = {}

function Fields.add(d: any, kind: "light" | "dark")
	local model = if typeof(d.model) == "Instance" and d.model:IsA("Model") then d.model :: Model else nil
	local pos = if typeof(d.pos) == "Vector3" then d.pos else nil
	if not pos and model then
		local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
		pos = root and root.Position
	end
	if not pos then
		return
	end
	local now = os.clock()
	local duration = math.max(0.4, tonumber(d.duration) or 5)
	table.insert(active, {
		kind = kind,
		pos = pos,
		radius = tonumber(d.radius) or Rules.FieldRadius,
		startedAt = now,
		endsAt = now + duration,
		model = model,
		guild = if typeof(d.guild) == "string" then d.guild else nil,
	})
end

-- 今の中心（光は術者についていく。闇は置いた場所のまま）
local function center(f: Field): Vector3?
	if f.model then
		local ok, parent = pcall(function()
			return (f.model :: Model).Parent
		end)
		if not ok or not parent then
			return nil
		end
		local cancelled = if f.kind == "dark" then f.model:GetAttribute("DarkFieldUntil") == 0 else f.model:GetAttribute("LightFieldUntil") == 0
		if cancelled then
			return nil
		end
		if f.kind == "light" then
			local root = f.model:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				return root.Position
			end
		end
	end
	return f.pos
end

-- 多角形の、画面の高さ y での左右の端
local function span(points: { Vector2 }, y: number): (number?, number?)
	local lo, hi = nil, nil
	local n = #points
	for i = 1, n do
		local a, b = points[i], points[i % n + 1]
		if (a.Y <= y and b.Y > y) or (b.Y <= y and a.Y > y) then
			local x = a.X + (y - a.Y) / (b.Y - a.Y) * (b.X - a.X)
			lo = if lo then math.min(lo, x) else x
			hi = if hi then math.max(hi, x) else x
		end
	end
	return lo, hi
end

local function project(camera: Camera, c: Vector3, r: number): ({ Vector2 }?, number, number)
	local points = {}
	local top, bottom = math.huge, -math.huge
	for i = 1, SEGMENTS do
		local a = (i - 1) / SEGMENTS * math.pi * 2
		local p = camera:WorldToViewportPoint(c + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r))
		if p.Z <= 0 then
			return nil, 0, 0
		end
		table.insert(points, Vector2.new(p.X, p.Y))
		top, bottom = math.min(top, p.Y), math.max(bottom, p.Y)
	end
	return points, top, bottom
end

local function sequence(points: { { number } }): NumberSequence
	local keys = {}
	local last = -1
	for _, p in points do
		local t = math.clamp(p[1], 0, 1)
		if t <= last then
			t = math.min(1, last + 0.0005)
		end
		if t > last then
			table.insert(keys, NumberSequenceKeypoint.new(t, math.clamp(p[2], 0, 1)))
			last = t
		end
	end
	if keys[1].Time > 0 then
		table.insert(keys, 1, NumberSequenceKeypoint.new(0, 1))
	end
	if keys[#keys].Time < 1 then
		table.insert(keys, NumberSequenceKeypoint.new(1, 1))
	end
	return NumberSequence.new(keys)
end

function Fields.start()
	local player = Players.LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name, gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.DisplayOrder = "SpellVision", true, false, 1
	gui.Parent = player:WaitForChild("PlayerGui")
	local strips: { { frame: Frame, gradient: UIGradient } } = {}
	local function strip(i: number): { frame: Frame, gradient: UIGradient }
		local existing = strips[i]
		if existing then
			return existing
		end
		local f = Instance.new("Frame")
		f.Name = "VisionVeil"
		f.BorderSizePixel = 0
		f.BackgroundTransparency = 0
		f.Active, f.Selectable = false, false
		f.Parent = gui
		local g = Instance.new("UIGradient")
		g.Parent = f
		local made = { frame = f, gradient = g }
		strips[i] = made
		return made
	end

	RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		local character = player.Character
		local now = os.clock()
		local mine = player:GetAttribute("GuildId")
		local sight = character ~= nil and character:GetAttribute("TrueSight") == true
		local blind = not sight and character ~= nil and character:GetAttribute("Blinded") == true
		local dark = not sight and character ~= nil and character:GetAttribute("Darkened") == true
		-- 描く円の一覧（終わった・打ち消されたものは捨てる）
		local draw: { { c: Vector3, r: number, look: any, affected: boolean, alpha: number } } = {}
		local covered = { light = false, dark = false }
		for i = #active, 1, -1 do
			local f = active[i]
			local c = if now < f.endsAt then center(f) else nil
			if not c then
				table.remove(active, i)
				continue
			end
			local ally: boolean = f.guild ~= nil and f.guild == mine
			local affected: boolean = not ally and (if f.kind == "dark" then dark else blind)
			if f.kind == "dark" and not ally and not affected then
				continue -- 敵には闇の範囲そのものを見せない
			end
			if affected then
				covered[f.kind] = true
			end
			local alpha = math.clamp((now - f.startedAt) / 0.2, 0, 1) * math.clamp((f.endsAt - now) / 0.35, 0, 1)
			table.insert(draw, { c = c - Vector3.new(0, 2.9, 0), r = f.radius, look = LOOK[f.kind], affected = affected, alpha = alpha })
		end
		-- 範囲の分からない目くらまし（入る前にかかった等）は、自分のまわりの円で見せる
		local own = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		for _, kind in { "dark", "light" } do
			local on = if kind == "dark" then dark else blind
			if on and not (covered :: any)[kind] and own then
				table.insert(draw, { c = own.Position - Vector3.new(0, 2.9, 0), r = Rules.FieldRadius, look = LOOK[kind], affected = true, alpha = 1 })
			end
		end
		local used = 0
		if camera and #draw > 0 then
			for _, d in draw do
				local inner, itop, ibottom = project(camera, d.c, d.r)
				local outer, otop, obottom = project(camera, d.c, d.r + BAND)
				if not inner or not outer then
					continue
				end
				local look = d.look
				local core = if d.affected then look.core else look.watchCore
				local edge = if d.affected then look.edge else look.watchEdge
				local function fade(t: number): number
					return 1 - (1 - t) * d.alpha
				end
				local rows = math.clamp(math.ceil((obottom - otop) / ROW_PIXELS), 1, MAX_ROWS)
				local h = (obottom - otop) / rows
				for row = 1, rows do
					-- 行の上下を整数のピクセルにそろえ、隣の行と重ならないようにする（重なると細い線が出る）
					local y0, y1 = math.floor(otop + (row - 1) * h + 0.5), math.floor(otop + row * h + 0.5)
					if y1 <= y0 then
						continue
					end
					local y = (y0 + y1) / 2
					local ol, orr = span(outer, y)
					if not ol or not orr or orr - ol < 1 then
						continue
					end
					used += 1
					local s = strip(used)
					local w = orr - ol
					s.frame.Visible = true
					s.frame.BackgroundColor3 = if d.affected then look.color else look.allyColor
					s.frame.Position = UDim2.fromOffset(ol, y0)
					s.frame.Size = UDim2.fromOffset(w, y1 - y0)
					local il, ir = span(inner, y)
					if il and ir and ir > il then
						local a, b = (il - ol) / w, (ir - ol) / w
						local rim = math.min((b - a) * 0.5, (ir - il) * 0.12 / w)
						s.gradient.Transparency = sequence({
							{ 0, 1 },
							{ a, fade(edge) },
							{ a + rim, fade(core) },
							{ b - rim, fade(core) },
							{ b, fade(edge) },
							{ 1, 1 },
						})
					else
						-- 円の上下の帯：内側の円から離れるほど薄く
						local depth = if y < itop then (itop - y) / math.max(1, itop - otop) else (y - ibottom) / math.max(1, obottom - ibottom)
						local mid = edge + (1 - edge) * math.clamp(depth, 0, 1)
						s.gradient.Transparency = sequence({ { 0, 1 }, { 0.5, fade(mid) }, { 1, 1 } })
					end
				end
			end
		end
		for i = used + 1, #strips do
			strips[i].frame.Visible = false
		end
		gui.Enabled = used > 0
	end)
end

return Fields
