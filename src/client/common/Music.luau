--!strict
-- 音楽と環境音（設計書 2.2）。クリエイターストアの無料の音源（Roblox が権利を持つ APM・DistroKid・Pro Sound Effects の配布）。
--  ロビー：リュートの穏やかな曲＋鳥の声　戦場：勇ましい管弦楽
-- 大きさは設定の「音楽」（0 で消す）。曲はゆっくり入れ替える。
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")

local ClientSettings = require(script.Parent.ClientSettings)

local Music = {}

-- rbxassetid の番号（2026-10-08 Claude がクリエイターストアで選んだもの）
Music.Tracks = {
	lobby = { id = 93176902923482, volume = 0.35 }, -- Medieval_Ambient_Lute（DistroKid）
	rooms = { id = 93176902923482, volume = 0.3 },
	battle = { id = 9046506025, volume = 0.3 }, -- Imminent Closure (Underscore C)（APM Music）
}
Music.BattlePlaylist = { 9046506025, 122783941148304, 109921146358885, 100928644425277 }
Music.Ambience = {
	lobby = { id = 9112832288, volume = 0.25 }, -- Mountain Birds 1（Pro Sound Effects）
	battle = { id = 9116258071, volume = 0.08 }, -- Leaves Rustle Wind Blowing Through Trees 1（Pro Sound Effects・無料）
}

local playing: { Sound } = {}
local spatial: { [Sound]: boolean } = {}
local audition = false

local function make(name: string, id: number): Sound
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = "rbxassetid://" .. id
	s.Looped = true
	s.Volume = 0
	-- 置き場所がなくても（模擬環境など）止まらないように
	s.Parent = if typeof(SoundService) == "Instance" then SoundService else workspace
	return s
end

local function apply()
	local level = if audition then 0 else ClientSettings.get().music or 0.5
	for _, s in playing do
		local base = s:GetAttribute("BaseVolume") :: number? or 0.3
		pcall(function()
			TweenService:Create(s, TweenInfo.new(if audition then 0 else 0.6), { Volume = base * level * 2 }):Play()
		end)
	end
	for sound in spatial do
		local ok, attached = pcall(function()
			return sound:IsDescendantOf(workspace)
		end)
		if not ok or not attached then
			spatial[sound] = nil
		else
			local base = sound:GetAttribute("BaseVolume") :: number? or 0.06
			TweenService:Create(sound, TweenInfo.new(if audition then 0 else 0.6), { Volume = base * level * 2 }):Play()
		end
	end
end

function Music.setAudition(active: boolean)
	audition = active
	apply()
end

local function registerSpatial(item: Instance)
	if item:IsA("Sound") and item:GetAttribute("EnvironmentalAudio") == true and not spatial[item] then
		spatial[item] = true
		apply()
	end
end

local function listenAtAvatar(model: Model)
	local body = model:WaitForChild("HumanoidRootPart", 10)
	if body and body:IsA("BasePart") and Players.LocalPlayer.Character == model then
		pcall(function()
			SoundService:SetListener(Enum.ListenerType.ObjectPosition, body)
		end)
	end
end

local currentPlace: string? = nil
local connected = false
function Music.start(place: string)
	if currentPlace == place then
		return
	end
	if not (Music.Tracks :: any)[place] then
		return
	end
	currentPlace = place
	for _, sound in playing do
		pcall(function()
			sound:Stop()
		end)
		sound:Destroy()
	end
	table.clear(playing)
	local track = (Music.Tracks :: any)[place]
	if track then
		local index = math.random(1, #Music.BattlePlaylist)
		local s = make("BGM", if place == "battle" then Music.BattlePlaylist[index] else track.id)
		if place == "battle" then
			-- 2026-10-21 会社：戦闘中に曲が途中で切れる不具合。曲の終わり（Ended）だけに頼らず、
			-- 鳴っていない・読み込めない曲を見張って次の曲へ送る（読み込み失敗や途中停止でも無音にしない）
			s.Looped = false
			local startedAt = os.clock()
			local silentSince: number? = nil
			local function nextTrack()
				if currentPlace ~= place or not s.Parent then
					return
				end
				index = (index + math.random(1, #Music.BattlePlaylist - 1) - 1) % #Music.BattlePlaylist + 1
				s.SoundId = "rbxassetid://" .. Music.BattlePlaylist[index]
				startedAt, silentSince = os.clock(), nil
				pcall(function()
					s.TimePosition = 0
					s:Play()
				end)
			end
			s.Ended:Connect(nextTrack)
			task.spawn(function()
				while currentPlace == place and s.Parent do
					task.wait(1)
					if currentPlace ~= place or not s.Parent then
						break
					end
					local ok, loaded, isPlaying = pcall(function()
						return s.IsLoaded, s.IsPlaying
					end)
					if not ok then
						break
					end
					if not loaded then
						-- 8秒たっても読み込めない曲は飛ばす
						if os.clock() - startedAt > 8 then
							nextTrack()
						end
					elseif not isPlaying then
						silentSince = silentSince or os.clock()
						if os.clock() - (silentSince :: number) >= 2 then
							nextTrack()
						end
					else
						silentSince = nil
					end
				end
			end)
		end
		s:SetAttribute("BaseVolume", track.volume)
		table.insert(playing, s)
	end
	local amb = (Music.Ambience :: any)[place]
	if amb then
		local s = make("Ambience", amb.id)
		s:SetAttribute("BaseVolume", amb.volume)
		table.insert(playing, s)
	end
	for _, s in playing do
		pcall(function()
			s:Play()
		end)
	end
	apply()
	if not connected then
		connected = true
		ClientSettings.Changed:Connect(apply)
		workspace.DescendantAdded:Connect(registerSpatial)
		for _, item in workspace:GetDescendants() do
			registerSpatial(item)
		end
		Players.LocalPlayer.CharacterAdded:Connect(function(model)
			task.spawn(listenAtAvatar, model)
		end)
		if Players.LocalPlayer.Character then
			task.spawn(listenAtAvatar, Players.LocalPlayer.Character)
		end
	end
end

return Music
