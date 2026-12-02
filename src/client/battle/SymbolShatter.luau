--!strict
-- 12/2ユーザー（#459）：象徴が割れたとき（城主が替わるとき）の演出。手元の画面だけで描く。
--   ①ひびが入って震える（0.4秒） ②砕けて破片と光が散る ③破片が新しい城主の色の光になって集まり、結晶に戻る（合わせて約2.8秒）
-- 結晶そのものの色は固定（#118：象徴が分かりやすいように）。城主の色は演出のあいだだけ使う。
-- 本物の象徴は演出のあいだ見えなくするだけで、当たり判定・HPには触れない。
-- 割れた直後から15秒は攻撃を受け付けない（Config.Symbol.InvulnerableSeconds）ので、演出の途中で殴られることはない。
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MatchRules = require(ReplicatedStorage.Shared.MatchRules)
local Net = require(ReplicatedStorage.Shared.Net)

local Shatter = {}

Shatter.CRACK = 0.4
Shatter.BURST = 1.0 -- 破片が飛び散って止まるまで
Shatter.HANG = 0.35
Shatter.GATHER = 0.75
Shatter.SETTLE = 0.3
Shatter.TOTAL = Shatter.CRACK + Shatter.BURST + Shatter.HANG + Shatter.GATHER + Shatter.SETTLE
local SHARDS = 16

local playing: { stop: () -> () }? = nil

local function heart(): BasePart?
	local tagged = CollectionService:GetTagged("Keepheart")
	local p = tagged[1]
	if p and p:IsA("BasePart") and p:IsDescendantOf(workspace) then
		return p
	end
	return nil
end

local function piece(folder: Instance, class: string, size: Vector3, cf: CFrame, color: Color3): BasePart
	local p = Instance.new(class) :: BasePart
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Material = Enum.Material.Neon
	p.Size, p.CFrame, p.Color = size, cf, color
	p.Parent = folder
	return p
end

local function ease(t: number): number
	return 1 - (1 - t) ^ 3
end

-- 象徴の演出を流す。newOwnerColor は新しい城主のギルドの色。
function Shatter.play(newOwnerColor: Color3?)
	local target = heart()
	if not target then
		return
	end
	if playing then
		playing.stop()
	end
	local real = target
	local home = real.CFrame
	local size = real.Size
	local oldColor = real.Color
	local newColor = MatchRules.keepheartColor(newOwnerColor)
	local folder = Instance.new("Folder")
	folder.Name = "SymbolShatterFx"
	folder.Parent = workspace
	real.LocalTransparencyModifier = 1
	-- 手元の写しの結晶（ひびと震え用）
	local crystal = piece(folder, "Part", size, home, oldColor)
	crystal.Name = "ShatterCrystal"
	local cracks = {}
	for i = 1, 5 do
		local a = i * 1.37
		local crack = piece(folder, "Part", Vector3.new(0.12, size.Y * (0.45 + 0.1 * (i % 3)), 0.12), home, Color3.new(1, 1, 1))
		crack.Name = "Crack"
		crack.Transparency = 1
		crack:SetAttribute("Offset", CFrame.new(math.cos(a) * size.X * 0.3, 0, math.sin(a) * size.Z * 0.3) * CFrame.Angles(0, a, math.rad(25 - i * 10)))
		table.insert(cracks, crack)
	end
	local light = Instance.new("PointLight")
	light.Range, light.Brightness, light.Color = 22, 2, oldColor
	light.Parent = crystal
	-- 破片（飛ぶ先と回り方は決めておく）
	local rng = Random.new(os.clock() * 1000)
	local shards = {}
	for i = 1, SHARDS do
		local s = rng:NextNumber(0.45, 1.15)
		local class = if i % 3 == 0 then "WedgePart" else "Part"
		local p = piece(folder, class, Vector3.new(s * 0.6, s, s * 0.45), home, oldColor)
		p.Name = "Shard"
		p.Transparency = 1
		local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.2, 1), rng:NextNumber(-1, 1))
		if dir.Magnitude < 0.1 then
			dir = Vector3.new(0, 1, 0)
		end
		table.insert(shards, {
			part = p,
			out = dir.Unit * rng:NextNumber(5, 9),
			spin = Vector3.new(rng:NextNumber(-8, 8), rng:NextNumber(-8, 8), rng:NextNumber(-8, 8)),
			start = home * CFrame.new(rng:NextNumber(-0.6, 0.6), rng:NextNumber(-1.4, 1.4), rng:NextNumber(-0.6, 0.6)),
		})
	end
	local wave = piece(folder, "Part", Vector3.new(1, 1, 1), home, Color3.new(1, 1, 1))
	wave.Name = "Shockwave"
	(wave :: Part).Shape = Enum.PartType.Ball
	wave.Transparency = 1

	local started = os.clock()
	local connection: RBXScriptConnection? = nil
	local function stop()
		if connection then
			connection:Disconnect()
			connection = nil
		end
		folder:Destroy()
		if real.Parent then
			real.LocalTransparencyModifier = 0
		end
		playing = nil
	end
	local handle = { stop = stop }
	playing = handle
	local function step()
		local t = os.clock() - started
		local crackEnd = Shatter.CRACK
		local burstEnd = crackEnd + Shatter.BURST
		local hangEnd = burstEnd + Shatter.HANG
		local gatherEnd = hangEnd + Shatter.GATHER
		if t < crackEnd then
			-- ①ひびが入って震える
			local k = t / crackEnd
			local shake = 0.08 + 0.22 * k
			crystal.CFrame = home * CFrame.new(rng:NextNumber(-shake, shake), rng:NextNumber(-shake, shake), rng:NextNumber(-shake, shake))
			crystal.Color = oldColor:Lerp(Color3.new(1, 1, 1), 0.5 * k)
			light.Brightness = 2 + 4 * k
			for i, crack in cracks do
				crack.Transparency = if k > (i - 1) / #cracks then 0.1 else 1
				crack.CFrame = crystal.CFrame * (crack:GetAttribute("Offset") :: CFrame)
			end
		elseif t < burstEnd then
			-- ②砕けて破片と光が散る
			crystal.Transparency = 1
			for _, crack in cracks do
				crack.Transparency = 1
			end
			local k = (t - crackEnd) / Shatter.BURST
			local e = ease(k)
			light.Brightness = 8 * (1 - k) + 1
			light.Parent = wave
			wave.Size = Vector3.one * (2 + 12 * e)
			wave.Transparency = 0.7 + 0.3 * k
			wave.Color = oldColor:Lerp(Color3.new(1, 1, 1), 0.6)
			for _, s in shards do
				s.part.Transparency = 0.05
				local spin = s.spin * t
				s.part.CFrame = (s.start + s.out * e - Vector3.new(0, 1.2 * k * k, 0)) * CFrame.Angles(spin.X, spin.Y, spin.Z)
				s.part.Color = oldColor:Lerp(Color3.new(1, 1, 1), 0.3 * (1 - k))
			end
		elseif t < hangEnd then
			-- 宙に止まり、色が新しい城主のものへ変わり始める
			wave.Transparency = 1
			local k = (t - burstEnd) / Shatter.HANG
			light.Parent = crystal
			light.Color = newColor
			light.Brightness = 1 + k
			for _, s in shards do
				local spin = s.spin * (burstEnd + (t - burstEnd) * 0.3)
				s.part.CFrame = (s.start + s.out - Vector3.new(0, 1.2, 0) + Vector3.new(0, 0.4 * k, 0)) * CFrame.Angles(spin.X, spin.Y, spin.Z)
				s.part.Color = oldColor:Lerp(newColor, k * 0.5)
			end
		elseif t < gatherEnd then
			-- ③破片が集まり、結晶の形に戻る
			local k = (t - hangEnd) / Shatter.GATHER
			local e = k * k
			for _, s in shards do
				local spin = s.spin * (burstEnd + Shatter.HANG * 0.3) * (1 - e)
				local from = s.start.Position + s.out - Vector3.new(0, 0.8, 0)
				local pos = from:Lerp(home.Position, e)
				s.part.CFrame = CFrame.new(pos) * (home - home.Position) * CFrame.Angles(spin.X, spin.Y, spin.Z)
				s.part.Color = oldColor:Lerp(newColor, 0.5 + 0.5 * k)
				s.part.Transparency = 0.05 + 0.6 * math.max(0, k - 0.6) / 0.4
			end
			crystal.Transparency = 1 - math.clamp((k - 0.55) / 0.45, 0, 1)
			crystal.Color = newColor:Lerp(Color3.new(1, 1, 1), 0.6 * (1 - k))
			crystal.CFrame = home
			crystal.Size = size * (0.35 + 0.65 * ease(k))
			light.Brightness = 2 + 4 * k
		elseif t < Shatter.TOTAL then
			-- 戻った結晶が一度光って落ち着く
			local k = (t - gatherEnd) / Shatter.SETTLE
			for _, s in shards do
				s.part.Transparency = 1
			end
			crystal.Transparency = 0
			crystal.Size = size
			-- 象徴の色は固定（#118）。新しい城主の色の光から、元の結晶の色へ落ち着く
			crystal.Color = newColor:Lerp(oldColor, k)
			light.Color = newColor:Lerp(oldColor, k)
			light.Brightness = 6 - 4 * k
		else
			stop()
		end
	end
	connection = RunService.RenderStepped:Connect(step)
	step()
end

function Shatter.isPlaying(): boolean
	return playing ~= nil
end

function Shatter.start()
	Net.event("Feed").OnClientEvent:Connect(function(d: any)
		if typeof(d) == "table" and d.t == "capture" then
			Shatter.play(if typeof(d.color) == "Color3" then d.color else nil)
		end
	end)
end

return Shatter
