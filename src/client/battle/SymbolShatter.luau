--!strict
-- 12/2ユーザー（#459）：象徴が割れたとき（城主が替わるとき）の演出。手元の画面だけで描く。
--   ①ひびが入って震える ②爆発・画面揺れとともに破片と光が散る ③1.6秒の間を置き、光が集まって結晶に戻る（約4.2秒）
-- 結晶そのものの色は固定（#118：象徴が分かりやすいように）。城主の色は演出のあいだだけ使う。
-- 本物の象徴は演出のあいだ見えなくするだけで、当たり判定・HPには触れない。
-- 割れた直後から15秒は攻撃を受け付けない（Config.Symbol.InvulnerableSeconds）ので、演出の途中で殴られることはない。
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MatchRules = require(ReplicatedStorage.Shared.MatchRules)
local Net = require(ReplicatedStorage.Shared.Net)
local ShatterLight = require(script.Parent.SymbolShatterLight)

local Shatter = {}

Shatter.CRACK = 0.45
Shatter.BURST = 0.85
Shatter.HANG = 1.6 -- 爆発の余韻を置いてから再構築する
Shatter.GATHER = 0.9
Shatter.SETTLE = 0.4
Shatter.TOTAL = Shatter.CRACK + Shatter.BURST + Shatter.HANG + Shatter.GATHER + Shatter.SETTLE
local SHARDS = 28

-- A single damped impulse, attenuated with distance. Never changes player movement.
function Shatter.cameraShake(elapsed: number, distance: number): CFrame
	if elapsed < 0 or elapsed >= 0.8 then
		return CFrame.identity
	end
	local strength = (1 - elapsed / 0.8) ^ 2 * math.clamp(1 - distance / 120, 0, 1)
	return CFrame.new(math.sin(elapsed * 67) * 0.9 * strength, math.cos(elapsed * 83) * 0.65 * strength, 0)
		* CFrame.Angles(0, 0, math.sin(elapsed * 49) * 0.025 * strength)
end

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
	local updateLight = ShatterLight.create(folder, home, newColor)
	local function hideCrystal(amount: number)
		real.LocalTransparencyModifier = amount
		for _, child in real:GetChildren() do
			if child:IsA("CornerWedgePart") and child.Name == "CrystalFacet" then
				child.LocalTransparencyModifier = amount
			end
		end
	end
	hideCrystal(1)
	-- 手元の写しの結晶（ひびと震え用）
	local crystal = piece(folder, "Part", size, home, oldColor)
	crystal.Name = "ShatterCrystal"
	local cracks = {}
	for i = 1, 5 do
		local a = i * 1.37
		local crack = piece(folder, "Part", Vector3.new(0.08, size.Y * (0.45 + 0.1 * (i % 3)), 0.08), home, Color3.new(1, 1, 1))
		crack.Name = "Crack"
		crack.Transparency = 1
		crack:SetAttribute("Offset", CFrame.new(math.cos(a) * size.X * 0.51, 0, math.sin(a) * size.Z * 0.51) * CFrame.Angles(0, a, math.rad(25 - i * 10)))
		local leak = Instance.new("PointLight")
		leak.Name, leak.Color, leak.Range, leak.Brightness, leak.Parent = "CrackLeak", Color3.new(1, 1, 1), 4, 0, crack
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
			out = dir.Unit * rng:NextNumber(11, 18),
			spin = Vector3.new(rng:NextNumber(-15, 15), rng:NextNumber(-15, 15), rng:NextNumber(-15, 15)),
			start = home * CFrame.new(rng:NextNumber(-0.6, 0.6), rng:NextNumber(-1.4, 1.4), rng:NextNumber(-0.6, 0.6)),
		})
	end
	local wave = piece(folder, "Part", Vector3.new(1, 1, 1), home, Color3.new(1, 1, 1))
	wave.Name = "Shockwave"
	(wave :: Part).Shape = Enum.PartType.Ball
	wave.Transparency = 1

	local started = os.clock()
	local connection: RBXScriptConnection? = nil
	local shakenCamera: Camera? = nil
	local appliedCamera: CFrame? = nil
	local cameraBase: CFrame? = nil
	local function undoShake()
		-- A controller may already have written the next frame, or switched cameras.
		if shakenCamera and appliedCamera and cameraBase then
			local current = shakenCamera.CFrame
			-- Engine CFrame storage can round the offset; do not require exact equality.
			if
				(current.Position - appliedCamera.Position).Magnitude < 0.0001
				and (current.LookVector - appliedCamera.LookVector).Magnitude < 0.0001
				and (current.UpVector - appliedCamera.UpVector).Magnitude < 0.0001
			then
				shakenCamera.CFrame = cameraBase
			end
		end
		shakenCamera, appliedCamera, cameraBase = nil, nil, nil
	end
	local function stop()
		undoShake()
		if connection then
			connection:Disconnect()
			connection = nil
		end
		folder:Destroy()
		if real.Parent then
			hideCrystal(0)
		end
		playing = nil
	end
	local handle = { stop = stop }
	playing = handle
	local function step()
		undoShake()
		local t = os.clock() - started
		local crackEnd = Shatter.CRACK
		local burstEnd = crackEnd + Shatter.BURST
		local hangEnd = burstEnd + Shatter.HANG
		local gatherEnd = hangEnd + Shatter.GATHER
		if t < crackEnd then
			updateLight("crack", t / crackEnd)
			-- ①ひびが入って震える
			local k = t / crackEnd
			local shake = 0.08 + 0.22 * k
			crystal.CFrame = home * CFrame.new(rng:NextNumber(-shake, shake), rng:NextNumber(-shake, shake), rng:NextNumber(-shake, shake))
			crystal.Color = oldColor:Lerp(Color3.new(1, 1, 1), 0.5 * k)
			light.Brightness = 2 + 4 * k
			for i, crack in cracks do
				local amount = math.clamp((k - (i - 1) / #cracks) * 4, 0, 1)
				crack.Transparency = 1 - amount
				local leak = crack:FindFirstChild("CrackLeak") :: PointLight
				leak.Brightness = amount * 1.5 * k
				crack.CFrame = crystal.CFrame * (crack:GetAttribute("Offset") :: CFrame)
			end
		elseif t < burstEnd then
			-- ②砕けて破片と光が散る
			crystal.Transparency = 1
			for _, crack in cracks do
				crack.Transparency = 1
				(crack:FindFirstChild("CrackLeak") :: PointLight).Brightness = 0
			end
			local k = (t - crackEnd) / Shatter.BURST
			updateLight("burst", k)
			local camera = workspace.CurrentCamera
			if camera then
				cameraBase = camera.CFrame
				local offset = Shatter.cameraShake(t - crackEnd, (camera.CFrame.Position - home.Position).Magnitude)
				appliedCamera = camera.CFrame * offset
				shakenCamera = camera
				camera.CFrame = appliedCamera
			end
			local e = ease(k)
			light.Brightness = 18 * (1 - k) ^ 3 + 1
			light.Range = 35
			light.Parent = wave
			wave.Size = Vector3.one * (2 + 12 * e)
			wave.Transparency = 0.85 + 0.15 * k
			wave.Color = oldColor:Lerp(Color3.new(1, 1, 1), 0.6)
			for _, s in shards do
				s.part.Transparency = 0.05
				local spin = s.spin * t
				s.part.CFrame = (s.start + s.out * e - Vector3.new(0, 1.2 * k * k, 0)) * CFrame.Angles(spin.X, spin.Y, spin.Z)
				s.part.Color = oldColor:Lerp(Color3.new(1, 1, 1), 0.3 * (1 - k))
			end
		elseif t < hangEnd then
			updateLight("hang", 0)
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
			updateLight("gather", k)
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
			updateLight("settle", 0)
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
