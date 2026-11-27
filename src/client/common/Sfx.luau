--!strict
-- 効果音（設計書 #178：技・当たり・ヒットストップ・状態異常の音を強く）。
-- 音源はクリエイターストアの無料の効果音のうち、Roblox が権利を持つ配布（Pro Sound Effects・APM Music）だけを使う。
-- 2026-10-17 Claude が Studio で全部読み込めることを確かめた。長い音は cut の秒数で切ってフェードする。
-- 音の大きさは設定の「効果音」（ClientSettings.volume）。戦場の遠くの音は小さく聞こえるよう、場所の付いた音にする。
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local ClientSettings = require(script.Parent.ClientSettings)

local Sfx = {}

export type Spec = { id: number, volume: number, cut: number?, pitch: number? }

-- 名前 → 音（id：rbxassetid、volume：基準の大きさ、cut：切る秒数、pitch：再生の速さ）
Sfx.Library = {
	-- 交差する剣の金属音。戦闘開始は通知用の電子音と分ける。
	battleStart = { id = 9119072660, volume = 0.85, pitch = 0.78, cut = 1.8 },
	-- 11/28ユーザー（#440）：城を取った／取られたときの音（前の電子音の代わり）。
	captureWin = { id = 94590027038118, volume = 0.7, cut = 5 }, -- APMOfficial「Victorious Journey Sting」
	captureLoss = { id = 115055593775910, volume = 0.6, cut = 5 }, -- APMOfficial「Downfall StingB」
	-- 振る・斬る
	swing = { id = 9120972321, volume = 0.55 },
	swingHeavy = { id = 9120972444, volume = 0.6, pitch = 0.75 },
	slash = { id = 9114486308, volume = 0.5, cut = 0.5 },
	clang = { id = 9119072660, volume = 0.45 },
	stab = { id = 9116197517, volume = 0.55 },
	knifeThrow = { id = 9125620110, volume = 0.45, cut = 0.55 },
	-- 当たり・ヒットストップ
	punch = { id = 9117969687, volume = 0.6 },
	thud = { id = 9113437465, volume = 0.6 },
	rockThud = { id = 9118616114, volume = 0.55 },
	bodyHit = { id = 9113520892, volume = 0.45 },
	bodyFall = { id = 9113480915, volume = 0.6 },
	-- 弓
	bowDraw = { id = 9125407239, volume = 0.4, cut = 0.6 },
	arrow = { id = 9113166206, volume = 0.45, cut = 0.7 },
	arrowHit = { id = 9113161857, volume = 0.5, cut = 0.6 },
	-- 火・爆発
	fireWhoosh = { id = 9114446852, volume = 0.55 },
	fireBurst = { id = 9117985933, volume = 0.55, cut = 1.2 },
	sizzle = { id = 9119165650, volume = 0.35, cut = 0.8 },
	flameLoop = { id = 9120191206, volume = 0.18 },
	explosion = { id = 9114362615, volume = 0.7, cut = 1.5 },
	explosionBig = { id = 9114362625, volume = 0.8, cut = 2.4 },
	-- 雷・風・地・水・氷
	thunder = { id = 9116282875, volume = 0.6, cut = 1.8 },
	zap = { id = 9114277757, volume = 0.4 },
	wind = { id = 9120769331, volume = 0.5, cut = 1.4 },
	windLight = { id = 9120697823, volume = 0.45, cut = 1.0 },
	quake = { id = 9114224354, volume = 0.65, cut = 2.6 },
	earthCrack = { id = 9114219688, volume = 0.6, cut = 1.6 },
	debris = { id = 9114221862, volume = 0.5, cut = 1.2 },
	water = { id = 9120585252, volume = 0.55, cut = 1.4 },
	splash = { id = 9125703162, volume = 0.45 },
	iceCrack = { id = 9114858761, volume = 0.55, cut = 1.0 },
	iceShatter = { id = 9114855870, volume = 0.6, cut = 1.2 },
	-- 毒・鎖・罠
	bubbles = { id = 9125409840, volume = 0.5 },
	gurgle = { id = 9125498766, volume = 0.4 },
	chains = { id = 9113763364, volume = 0.5, cut = 1.2 },
	chainShort = { id = 9113763590, volume = 0.5 },
	trapSnap = { id = 9116654623, volume = 0.6, cut = 0.7 },
	clamp = { id = 9125689308, volume = 0.4, cut = 0.6 },
	-- 魔法・祈り・影
	spell = { id = 108306323478967, volume = 0.35, cut = 1.2 },
	magicWhoosh = { id = 9125647212, volume = 0.45, cut = 1.0 },
	poof = { id = 9116406610, volume = 0.5 },
	poofShort = { id = 9125640290, volume = 0.5 },
	airy = { id = 9113080102, volume = 0.45, cut = 1.0 },
	whooshSlam = { id = 9126234246, volume = 0.5, cut = 1.0 },
	chime = { id = 9116395089, volume = 0.45, cut = 1.6 },
	bells = { id = 9119447936, volume = 0.4, cut = 1.6 },
	shimmer = { id = 9120296573, volume = 0.45, cut = 1.2 },
	shimmerFall = { id = 9116418035, volume = 0.45, cut = 1.4 },
	dizzy = { id = 9116420454, volume = 0.35, cut = 1.6 },
	birds = { id = 9113844972, volume = 0.3, cut = 1.4 },
	holy = { id = 1841209502, volume = 0.35, cut = 2.0 },
	shards = { id = 9048205538, volume = 0.45, cut = 1.6 },
	roar = { id = 9126100173, volume = 0.55, cut = 1.6 },
}

local function settingsVolume(): number
	local ok, v = pcall(function()
		return ClientSettings.get().volume
	end)
	return if ok and type(v) == "number" then v * 2 else 1
end

local function configure(s: Sound, spec: Spec, opts: { [string]: any }?)
	local o: { [string]: any } = opts or {}
	s.SoundId = "rbxassetid://" .. spec.id
	s.Volume = spec.volume * (o.volume or 1) * settingsVolume()
	local jitter = if o.steady then 0 else (math.random() - 0.5) * 0.08
	s.PlaybackSpeed = (o.pitch or spec.pitch or 1) + jitter
end

local function finish(s: Sound, spec: Spec, opts: { [string]: any }?)
	local cut = (opts and opts.cut) or spec.cut
	if cut then
		task.delay(math.max(0.05, cut - 0.25), function()
			if s.Parent then
				TweenService:Create(s, TweenInfo.new(0.25), { Volume = 0 }):Play()
			end
		end)
		Debris:AddItem(s, cut + 0.1)
	else
		Debris:AddItem(s, 8)
	end
end

-- 画面の音（場所なし）。自分に関係する音（自分が当てた・当てられた・自分の技）に使う
function Sfx.play(name: string, opts: { [string]: any }?)
	local spec = (Sfx.Library :: any)[name] :: Spec?
	if not spec then
		return
	end
	local s = Instance.new("Sound")
	configure(s, spec, opts)
	-- 画面の音は SoundService に置く（模擬試験では SoundService が本物でないので workspace）
	s.Parent = if typeof(SoundService) == "Instance" then SoundService else workspace
	-- 開戦音は読み込み後に再生時間を数える。初回の通信待ちで音が切れないようにする。
	if opts and opts.waitLoaded and typeof(SoundService) == "Instance" and not s.IsLoaded then
		task.spawn(function()
			local deadline = os.clock() + 3
			while s.Parent and not s.IsLoaded and os.clock() < deadline do
				task.wait()
			end
			if s.Parent and s.IsLoaded then
				s:Play()
				finish(s, spec, opts)
			else
				s:Destroy()
			end
		end)
		return
	end
	s:Play()
	finish(s, spec, opts)
end

-- 場所の付いた音（その位置から聞こえる。遠いと小さい）
function Sfx.at(name: string, pos: Vector3, opts: { [string]: any }?)
	local spec = (Sfx.Library :: any)[name] :: Spec?
	if not spec then
		return
	end
	local cam = workspace.CurrentCamera
	if cam and (cam.Focus.Position - pos).Magnitude > 160 then
		return -- 遠すぎる音は鳴らさない（大人数の戦場で音が重ならないように）
	end
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	if not terrain then
		Sfx.play(name, opts)
		return
	end
	local anchor = Instance.new("Attachment")
	anchor.Name = "SfxAt"
	anchor.Parent = terrain
	anchor.WorldPosition = pos
	local s = Instance.new("Sound")
	configure(s, spec, opts)
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 30
	s.RollOffMaxDistance = 220
	s.Parent = anchor
	s:Play()
	finish(s, spec, opts)
	Debris:AddItem(anchor, ((opts and opts.cut) or spec.cut or 8) + 0.2)
end

-- 続く音（状態異常の間など）。止める関数を返す
function Sfx.loop(name: string, parent: Instance, opts: { [string]: any }?): () -> ()
	local spec = (Sfx.Library :: any)[name] :: Spec?
	if not spec then
		return function() end
	end
	local s = Instance.new("Sound")
	configure(s, spec, opts)
	s.Looped = true
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 20
	s.RollOffMaxDistance = 120
	s.Parent = parent
	s:Play()
	return function()
		if s.Parent then
			TweenService:Create(s, TweenInfo.new(0.3), { Volume = 0 }):Play()
			Debris:AddItem(s, 0.35)
		end
	end
end

return Sfx
