--!strict
-- 攻城戦の進行（設計書 3・4.5）。
--  待機（到着待ち）→ カウントダウン → 戦闘 → 結果 → ロビーへ戻る
--  城は誰のものでもない状態から始まり、象徴に最後の一撃を入れたギルドが城主になる。
--  復活地点：城主は象徴の周り、それ以外はスタート地点。
-- Studio で単独起動したときは、2 つのテスト用ギルドに振り分けた練習試合になる（終わると次の試合を始める）。

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local LobbyLayout = require(Shared.LobbyLayout)
local MapGen = require(Shared.MapGen)
local MapGeometry = require(Shared.MapGeometry)
local Scoring = require(Shared.Scoring)
local Defenders = require(Shared.DefenderRules)
local humanTeamsSeen: { [string]: boolean } = {}
local Progression = require(Shared.Progression)
local Quests = require(Shared.Quests)
local ActivityClock = require(Shared.ActivityClock)
local MatchRules = require(Shared.MatchRules)
local AutoMatch = require(Shared.AutoMatch)
local Loadout = require(Shared.Loadout)
local Settings = require(Shared.Settings)
local Net = require(Shared.Net)
local Jobs = require(Shared.Data.Jobs)
local Locale = require(Shared.Locale)
local WorldText = require(Shared.WorldText)
local Weapons = require(Shared.Data.Weapons)
local Passives = require(Shared.Data.Passives)

local Common = game:GetService("ServerScriptService"):WaitForChild("Common")
local Release = require(Shared.ContentRelease)
local ContentAccess = require(Common.ContentAccess)
local PlayerStore = require(Common.PlayerStore)
local GuildStore = require(Common.GuildStore)
local MatchBridge = require(Common.MatchBridge)
local Travel = require(Common.Travel)
local PostLobby = require(Common.PostMatchLobby)

local MapBuilder = require(script.Parent.MapBuilder)
local MedievalArt = require(script.Parent.Parent.Common.MedievalArt)
local GuildChat = require(script.Parent.Parent.Common.GuildChat)
local CombatService = require(Common.CombatService)
local Metrics = require(Common.Metrics)

type Phase = "waiting" | "countdown" | "running" | "ended" | "rooms"

type GuildInfo = {
	id: string,
	name: string,
	color: Color3,
	index: number,
	team: Team,
	temporary: boolean, -- テスト用・臨時フラッグの仮ギルド（永続データに書かない。名前は持ち主の表示名）
	open: boolean, -- 傭兵を受け入れるか（フラッグの参加範囲）
	mark: GuildStore.GuildMark?, -- ギルドマーク（設計書 11.1b B-11）
}

type PlayerInfo = {
	guildId: string, -- チーム（ギルド・同盟・臨時）のID
	realGuildId: string?, -- 本人の選択中のギルド（同盟のチームで戦うときも、試合の結果は自分のギルドに入れる。#92）
	mercenary: boolean,
	joinedAt: number,
	activity: ActivityClock.State,
	contribution: CombatService.Contribution,
	ownerContributionScore: number?,
	lastContributionScore: number?,
	leftRecorded: boolean?,
	occupationSeconds: number?,
	paidMoney: number, -- この試合ですでに渡したお金
	loggedMoney: boolean?, -- この試合のお金を数字の記録に送ったか
	paidStats: { kills: number, assists: number, damage: number, captures: number, support: number }, -- 保存済みの戦績
	job: string,
	actives: { string },
	passives: { string },
	lastSpawnedAt: number?,
	respawnWait: number?,
}

local MatchService = {}

local resetEvent = Instance.new("BindableEvent")
MatchService.Reset = resetEvent.Event -- 新しい城ができたとき

-- Studio で単独起動したとき、または PlaceId が未設定のときは練習試合。
-- 公開後の戦場プレイスに予約サーバー以外から入った人はロビーへ戻す。
local isTest = RunService:IsStudio() or Config.BattlePlaceId == 0
-- 報酬を出すのは本番の大戦と Studio だけ（PlaceId 未設定のまま公開した場合に報酬を稼げないように）
local rewardsEnabled = not isTest or RunService:IsStudio()
local phase: Phase = "waiting"
local phaseEndsAt = 0
local matchInfo: MatchBridge.MatchInfo? = nil
local guilds: { [string]: GuildInfo } = {}
local guildOrder: { string } = {}
local playerInfo: { [number]: PlayerInfo } = {}
local scoring = Scoring.new()
local built: MapBuilder.Built? = nil
local currentMap: MapGen.Map? = nil
local symbol = { hp = Config.Symbol.MaxHp, max = Config.Symbol.MaxHp, invulnerableUntil = 0 }
local directSymbolHits: { [CombatService.Entity]: number } = {}
local symbolHitSerial = 0
local respawnPending: { [Player]: boolean } = {}
local roomCenters: { [string]: Vector3 } = {} -- 試合後の共通雑談広場（全ギルドが同じ場所）
local lastResultSummary: { [string]: any }? = nil
local matchSerial = 0 -- このサーバーで何試合目か（練習試合は続けて何試合もする）

local function currentMatchId(): string
	local base = if matchInfo then matchInfo.matchId elseif game.JobId ~= "" then game.JobId else "local"
	return `{base}#{matchSerial}`
end

local stateEvent: RemoteEvent
local feedEvent: RemoteEvent
local notifyEvent: RemoteEvent
local layoutEvent: RemoteEvent

local TEAM_BRICKS = {
	"Bright red",
	"Bright blue",
	"Bright green",
	"Bright yellow",
	"Royal purple",
	"Neon orange",
	"Cyan",
	"Hot pink",
	"White",
	"Black",
}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function rgb(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- ギルド -------------------------------------------------------------

local Corps = require(Shared.CorpsRules)

local function fallbackMark(index: number): GuildStore.GuildMark
	return { symbol = ((index - 1) % #Progression.MarkSymbols) + 1, bg = 1, color = ((index - 1) % Config.Guild.MarkColors) + 1 }
end

local function ensureGuild(id: string, name: string, color: Color3, temporary: boolean): GuildInfo
	local g = guilds[id]
	if g then
		return g
	end
	local corps = Corps.definition(id)
	if corps then
		name, color, temporary = corps.name, rgb(corps.rgb), true
	end
	local index = #guildOrder + 1
	local team = Instance.new("Team")
	team.Name = name
	team.AutoAssignable = false
	-- 同じ TeamColor のチームがあると不具合が出るので、使われていない色を選ぶ
	local used: { [string]: boolean } = {}
	for _, other in guilds do
		used[other.team.TeamColor.Name] = true
	end
	local brick = BrickColor.new(color)
	if used[brick.Name] then
		local found = false
		for _, n in TEAM_BRICKS do
			if not used[n] then
				brick = BrickColor.new(n :: any)
				found = true
				break
			end
		end
		-- 1 試合のギルド数に上限はない（設計書 11.1b）。10 色で足りなければ Roblox の 128 色から探す
		-- （同じ色のチームがあると、チームの区別とギルドのチャットが混ざる）
		if not found then
			for i = 0, 127 do
				local ok, candidate = pcall(BrickColor.palette, i)
				if ok and not used[candidate.Name] then
					brick = candidate
					break
				end
			end
		end
	end
	team.TeamColor = brick
	team:SetAttribute("GuildId", id)
	team.Parent = Teams
	local dbGuild = if corps or id:sub(1, 4) == "tmp_" then nil else GuildStore.get(id)
	local mark = if dbGuild and dbGuild.mark then dbGuild.mark else Corps.mark(id) or fallbackMark(index)
	local info: GuildInfo = {
		id = id,
		name = name,
		color = color,
		index = index,
		team = team,
		temporary = temporary,
		open = true,
		mark = mark,
	}
	guilds[id] = info
	table.insert(guildOrder, id)
	return info
end

local function guildIndex(id: string): number
	local g = guilds[id]
	return if g then g.index else 0
end

local function playersOf(guildId: string): number
	local n = 0
	for _, p in Players:GetPlayers() do
		local info = playerInfo[p.UserId]
		if info and info.guildId == guildId then
			n += 1
		end
	end
	return n
end

-- 状態の送信 ---------------------------------------------------------

local function buildState(): { [string]: any }
	local list = {}
	for _, id in guildOrder do
		local g = guilds[id]
		table.insert(list, {
			id = id,
			name = g.name,
			color = g.color,
			temporary = g.temporary and string.sub(id, 1, 4) == "tmp_",
			points = math.floor(scoring.points[id] or 0),
			players = playersOf(id),
		})
	end
	local owner = scoring.owner
	return {
		phase = phase,
		endsAt = phaseEndsAt,
		owner = owner,
		ownerName = if owner and guilds[owner] then guilds[owner].name else nil,
		symbolHp = symbol.hp,
		symbolMax = symbol.max,
		invulnerableUntil = symbol.invulnerableUntil,
		heldSince = if owner then scoring.heldSince else nil,
		holdToWin = Config.Match.HoldToWinSeconds,
		guilds = list,
		seed = if currentMap then currentMap.seed else 0,
		test = isTest,
		result = lastResultSummary,
	}
end

local function broadcast()
	workspace:SetAttribute("CastleOwnerGuildId", scoring.owner)
	stateEvent:FireAllClients(buildState())
end

local function feed(data: { [string]: any })
	feedEvent:FireAllClients(data)
end

local function sendLayout(player: Player?)
	local map = currentMap
	if not map or not built then
		return
	end
	local cells = {}
	for i, c in map.cells do
		cells[i] = c.feature
	end
	local edges = table.clone(map.edges)
	local payload = {
		width = map.width,
		height = map.height,
		cellSize = built.dims.cellSize,
		startDepth = built.dims.startDepth,
		plazaDepth = built.dims.plazaDepth,
		cells = cells,
		edges = edges,
		entrances = map.entrances,
		symbol = map.symbol,
		seed = map.seed,
	}
	if player then
		layoutEvent:FireClient(player, payload)
	else
		layoutEvent:FireAllClients(payload)
	end
end

-- フラッグ（象徴の横と四隅の塔）を城主の色にする
local function updateFlags()
	if not built then
		return
	end
	local owner = scoring.owner
	local g = if owner then guilds[owner] else nil
	-- 12/2（#459）：象徴の結晶を城主の色に（見た目だけ。当たり判定・HPは変えない）
	local heart = built.symbol
	if heart and heart.Parent then
		heart.Color = MatchRules.keepheartColor(if g then g.color else nil)
		local glow = heart:FindFirstChildOfClass("PointLight")
		if glow then
			glow.Color = heart.Color
		end
	end
	-- 大旗：持ち主のマーク（図柄）・色・名前。空き城なら無地
	local icon = nil
	if g then
		local mark = g.mark or { symbol = 1 }
		local def = Progression.MarkSymbols[mark.symbol]
		icon = if def then def.icon else nil
	end
	for _, banner in built.banners do
		MedievalArt.setBanner(banner, if g then { name = g.name, color = g.color, symbolIcon = icon, imageId = g.mark and g.mark.image } else nil)
	end
	for _, label in built.flagLabels do
		if g and Corps.definition(g.id) then
			WorldText.set(label, Corps.definition(g.id).key)
		elseif g and g.temporary and string.sub(g.id, 1, 4) == "tmp_" then
			WorldText.set(label, "flag.tempName", { name = g.name })
		elseif g then
			WorldText.raw(label, g.name)
		else
			WorldText.raw(label, "")
		end
	end
	built.symbol.Color = Color3.fromRGB(70, 205, 235) -- 象徴は固定色。城主の識別は旗で行う（#118）。
end

-- 出撃・復活 ---------------------------------------------------------

local function spawnCFrame(player: Player): CFrame
	local b = built :: MapBuilder.Built
	local info = playerInfo[player.UserId]
	local list = if info and scoring.owner == info.guildId then b.ownerSpawns else b.startSpawns
	local cf = list[math.random(1, #list)]
	return cf + Vector3.new(math.random(-20, 20) / 10, 0, math.random(-20, 20) / 10)
end

local function spawnPlayer(player: Player)
	if not player.Parent or not built then
		return
	end
	respawnPending[player] = nil
	player:SetAttribute("RespawnAt", nil)
	player:LoadCharacterAsync()
end

-- 3つの装備セット一覧（設計書 4.3・4.5 E-9）
local function setsSummary(player: Player): { { index: number, job: string, label: string? } }
	local data = PlayerStore.get(player)
	local list = {}
	if not data or not data.equipmentSets then
		return list
	end
	for i = 1, 3 do
		local s = data.equipmentSets[i]
		if s then
			table.insert(list, { index = i, job = s.job })
		end
	end
	return list
end

local function calculateRespawnSeconds(player: Player): number
	local info = playerInfo[player.UserId]
	if not info then
		return Config.Match.RespawnSeconds
	end
	local t = now()
	local survived = math.max(0, t - (info.lastSpawnedAt or t))
	local reduction = math.floor(survived / Config.Match.RespawnSurvivalWindow) * Config.Match.RespawnReduction
	-- 設計書 11.1b G-10：1回目は基本の5秒。倒されるたびに次回の待ち時間が+3秒（最大15秒）、
	-- 前回の復活から60秒生き延びるごとに3秒ずつ減る（5秒より下にはならない）
	local current = info.respawnWait or Config.Match.RespawnSeconds
	local wait = math.max(Config.Match.RespawnSeconds, current - reduction)
	info.respawnWait = math.min(Config.Match.MaxRespawnSeconds, wait + Config.Match.RespawnPenalty)
	return wait
end

local function scheduleRespawn(player: Player)
	if respawnPending[player] then
		return
	end
	respawnPending[player] = true
	local wait = calculateRespawnSeconds(player)
	local info = playerInfo[player.UserId]
	-- 倒れる直前まで行動していた人は、復活待ちの時間も行動時間に数える（お金。設計書 6 の仮決定）
	if info and info.activity.activeUntil >= now() then
		info.activity.activeUntil = math.max(info.activity.activeUntil, now() + wait + Config.Money.ActivityGraceSeconds)
	end
	local respawnTime = now() + wait
	player:SetAttribute("RespawnAt", respawnTime)
	local data = PlayerStore.get(player)
	feedEvent:FireClient(player, {
		t = "respawn",
		at = respawnTime,
		sets = setsSummary(player),
		activeSet = if data then data.activeSet else 1,
		job = if info then info.job else nil,
	})
	task.delay(wait, function()
		if respawnPending[player] and player.Parent and (phase == "running" or phase == "countdown" or phase == "waiting") then
			spawnPlayer(player)
		end
	end)
end

-- 技ボタンの割り当て（2026-10-20 会社。保存は PlayerStore の settings.buttonOrder）
local function buttonOrderOf(player: Player): { number }
	local data = PlayerStore.get(player) :: any
	return Settings.sanitize(if data then data.settings else nil).buttonOrder
end

local function onCharacterAdded(player: Player, character: Model)
	local info = playerInfo[player.UserId]
	if not info or not built then
		return
	end
	info.lastSpawnedAt = now()
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not root then
		return
	end
	local roomCenter = if phase == "rooms" then roomCenters[info.guildId] else nil
	if roomCenter then
		player:SetAttribute("SocialRoom", true)
		character:PivotTo(CFrame.new(roomCenter + Vector3.new(math.random(-5, 5), 4, math.random(-3, 3))))
		MatchService.decorate(character, info.guildId, nil, info.job)
		return -- 雑談中の再出現を戦闘エンティティとして登録しない。
	else
		character:PivotTo(spawnCFrame(player))
	end
	-- CharacterAdded can run before Roblox completes its SpawnLocation placement.
	-- Reapply after that placement, using current ownership rather than the death-time team.
	task.defer(function()
		RunService.Heartbeat:Wait()
		if player.Character == character and phase ~= "rooms" and character.Parent and built then
			character:PivotTo(spawnCFrame(player))
			CombatService.graceMovement(character, 2)
		end
	end)
	local isOwner = scoring.owner == info.guildId
	CombatService.register(character, {
		player = player,
		name = player.DisplayName,
		guildId = info.guildId,
		-- 技ボタンの割り当て（2026-10-20 会社）：ボタンの順に並べ替えて登録する
		actives = Settings.ordered(info.actives, buttonOrderOf(player)),
		passives = info.passives,
		contribution = info.contribution,
		noProtection = not isOwner, -- 守り側（象徴の後方）だけ動くまで無敵。攻め側はスタート地点の無敵エリアで保護（設計書 11.1b G-11）
	})

	-- 頭上の名前をギルド色に
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
		humanoid.NameDisplayDistance = 60
		humanoid.HealthDisplayDistance = 60
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOn
	end
	MatchService.decorate(character, info.guildId, nil, info.job)
end

-- 陣営の見た目：ギルド色の輪郭と、頭上のギルドマーク＋職業マーク＋ギルド名の札（設計書 11.1b B-11）。
-- 札の「Side」「Mark」「Job」欄は各クライアントが味方／敵の印やマークを入れる（client/battle/GuildTags）
function MatchService.decorate(model: Model, guildId: string, _title: string?, job: string?)
	local g = guilds[guildId]
	if not g then
		return
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "SideOutline"
	highlight.FillTransparency = 1
	highlight.OutlineColor = Color3.fromRGB(170, 170, 170) -- クライアントが味方青／敵橙に変更する。
	highlight.OutlineTransparency = 0.2
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = model
	local head = model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")
	if not head then
		return
	end
	local tag = Instance.new("BillboardGui")
	tag.Name = "GuildTag"
	tag.AlwaysOnTop = false -- 標準の吹き出しより旗が手前に出ないようにする（#376）。
	tag.Adornee = head :: BasePart
	tag.Size = UDim2.fromOffset(60, 60) -- 旗と同じ真四角。端末ごとの大きさは GuildTags が決める
	tag.StudsOffset = Vector3.new(0, 1.2, 0) -- カメラが近いので頭のすぐ上（2026-10-22）
	tag.MaxDistance = 90
	tag.LightInfluence = 0
	tag:SetAttribute("GuildId", guildId)
	tag:SetAttribute("Job", job or "warrior")
	local mark = g.mark or fallbackMark(g.index)
	tag:SetAttribute("Symbol", mark.symbol)
	tag:SetAttribute("BgPattern", mark.bg)
	tag:SetAttribute("MarkColor", mark.color)

	local bg = Instance.new("Frame")
	bg.Name = "Plate"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(40, 44, 50)
	bg.BackgroundTransparency = 1
	bg.BorderSizePixel = 0
	bg.Parent = tag
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = bg
	local side = Instance.new("TextLabel")
	side.Name = "Side"
	side.BackgroundTransparency = 1
	side.Size = UDim2.new(0, 18, 1, 0)
	side.Text = ""
	side.Visible = false
	side.TextColor3 = Color3.new(1, 1, 1)
	side.TextStrokeTransparency = 0.3
	side.Font = Enum.Font.GothamBlack
	side.TextScaled = true
	side.Parent = bg
	local markLabel = Instance.new("TextLabel")
	markLabel.Name = "Mark"
	markLabel.BackgroundTransparency = 1
	markLabel.AnchorPoint = Vector2.new(0.5, 0)
	markLabel.Position = UDim2.fromScale(0.5, 0)
	markLabel.Size = UDim2.fromScale(1, 1)
	markLabel.SizeConstraint = Enum.SizeConstraint.RelativeYY
	markLabel.Text = ""
	markLabel.TextColor3 = Color3.new(1, 1, 1)
	markLabel.TextStrokeTransparency = 0.3
	markLabel.Font = Enum.Font.GothamBold
	markLabel.TextScaled = true
	markLabel.Parent = bg
	-- ギルドの画像（デカール）があれば図柄の上に重ねる。読み込めないときは透けて図柄が見える（#108）
	local imageId: number? = if g.mark then g.mark.image else nil
	if imageId then
		local markImage = Instance.new("ImageLabel")
		markImage.Name = "MarkImage"
		markImage.BackgroundTransparency = 1
		markImage.Position = markLabel.Position
		markImage.AnchorPoint = markLabel.AnchorPoint
		markImage.Size = markLabel.Size
		markImage.SizeConstraint = Enum.SizeConstraint.RelativeYY
		markImage.ScaleType = Enum.ScaleType.Crop
		markImage.Image = `rbxthumb://type=Asset&id={imageId}&w=150&h=150` -- 48四方の指定は読み込めない（11/28 Studioで確認）
		markImage.ZIndex = markLabel.ZIndex + 1
		markImage.Parent = bg
	end
	local jobLabel = Instance.new("TextLabel")
	jobLabel.Name = "Job"
	jobLabel.BackgroundTransparency = 1
	jobLabel.AnchorPoint = Vector2.new(1, 1)
	jobLabel.Position = UDim2.fromScale(1, 1)
	jobLabel.Size = UDim2.fromScale(0.55, 0.55)
	jobLabel.SizeConstraint = Enum.SizeConstraint.RelativeYY -- 札の高さに合わせた正方形
	jobLabel.BackgroundTransparency = 0.1
	jobLabel.BackgroundColor3 = Color3.fromRGB(20, 27, 37)
	jobLabel.ZIndex = 4
	jobLabel.Text = ""
	jobLabel.TextColor3 = Color3.new(1, 1, 1)
	jobLabel.TextStrokeTransparency = 0.3
	jobLabel.Font = Enum.Font.GothamBold
	jobLabel.TextScaled = true
	jobLabel.Parent = bg

	tag.Parent = model
end

-- 参加者の受け入れ ---------------------------------------------------

local testSide = 0
local admissionOwner: Player? = nil
local automaticClosed = false

local function mergeTemporary(oldId: string, target: GuildInfo)
	local old = guilds[oldId]
	if not old then
		return
	end
	-- 11/14 Claude（A/B実機v164）：始まる前は保持の起点（ownerSince）が0のままなので、ここで進めると
	-- 「時刻0からの経過」が城主（守備兵団）の点数に入り、盤面に17億点以上が出た。進めるのは試合中だけ
	if phase == "running" then
		Scoring.tick(scoring, now())
	end
	for _, metric in { scoring.points, scoring.holdSeconds, scoring.captures, scoring.kills } do
		metric[target.id] = (metric[target.id] or 0) + (metric[oldId] or 0)
		metric[oldId] = nil
	end
	if scoring.owner == oldId then
		scoring.owner = target.id
	end
	target.index = old.index
	local oldIndex = table.find(guildOrder, oldId)
	local targetIndex = table.find(guildOrder, target.id)
	if targetIndex then
		table.remove(guildOrder, targetIndex)
	end
	if oldIndex then
		guildOrder[oldIndex] = target.id
	end
	guilds[oldId], humanTeamsSeen[oldId] = nil, nil
	for _, p in Players:GetPlayers() do
		local member = playerInfo[p.UserId]
		if member and member.guildId == oldId then
			member.guildId, member.mercenary, member.realGuildId = target.id, true, nil
			p.Team = target.team
			p:SetAttribute("GuildId", target.id)
			p:SetAttribute("GuildName", target.name)
			local allyId = currentMatchId() .. ":" .. target.id
			p:SetAttribute("AllyChatId", allyId)
			PlayerStore.update(p, function(d)
				d.lastBattleTeam = { id = allyId }
			end)
			CombatService.removePlaceablesOfPlayer(p)
			local entity = CombatService.entityOf(p)
			if entity then
				entity.guildId = target.id
			end
			if p.Character then
				for _, child in p.Character:GetChildren() do
					if child.Name == "GuildTag" or child.Name == "SideOutline" then
						child:Destroy()
					end
				end
				MatchService.decorate(p.Character, target.id, nil, member.job)
			end
		end
	end
	old.team:Destroy()
	if matchInfo then
		matchInfo.flags[oldId] = nil
		for uid, id in matchInfo.members do
			if id == oldId then
				matchInfo.members[uid], matchInfo.mercenaries[uid] = target.id, true
			end
		end
	end
	updateFlags()
end

local function resolveGuild(player: Player): (string?, string?, Color3?, boolean, boolean)
	-- 戻り値：guildId, name, color, mercenary, temporary
	if isTest then
		local owner = tonumber(workspace:GetAttribute("PrivateDebugOwner"))
		if owner and player.UserId ~= owner and not table.find(Config.AdminUserIds, player.UserId) then
			return nil, nil, nil, false, false
		end
		local team = workspace:GetAttribute("PrivateDebugTeam")
		if owner and not RunService:IsStudio() then
			local latest = MatchBridge.getMatch(game.PrivateServerId)
			if latest and latest.debugOwner == owner then
				team = latest.members[tostring(player.UserId)] or team
			end
		end
		if team == "TEST_A" then
			return "TEST_A", "Test Red", Color3.fromRGB(200, 60, 60), false, true
		elseif team == "TEST_B" then
			return "TEST_B", "Test Blue", Color3.fromRGB(60, 110, 210), false, true
		end
		testSide += 1
		if testSide % 2 == 1 then
			return "TEST_A", "Test Red", Color3.fromRGB(200, 60, 60), false, true
		end
		return "TEST_B", "Test Blue", Color3.fromRGB(60, 110, 210), false, true
	end
	local info = matchInfo
	local uid = tostring(player.UserId)
	if phase ~= "running" and phase ~= "waiting" and phase ~= "countdown" then
		return nil, nil, nil, false, false
	end
	if info and info.members[uid] then
		local gid = info.members[uid]
		local f = info.flags[gid]
		local others = 0
		for _, p in Players:GetPlayers() do
			local admitted = playerInfo[p.UserId]
			if p ~= player and admitted and admitted.guildId == gid then
				others += 1
			end
		end
		if not f or others >= Config.Match.MaxPerTeam or #Players:GetPlayers() > Config.Server.MaxPlayers then
			return nil, nil, nil, false, false
		end
		return gid, f.name, rgb(f.color), info.mercenaries[uid] == true, string.sub(gid, 1, 4) == "tmp_"
	end
	-- 途中参加の参加券
	local ticket = MatchBridge.takeTicket(player.UserId)
	if ticket and ticket.privateServerId == game.PrivateServerId then
		local counts: { [string]: number } = {}
		for id in guilds do
			counts[id] = playersOf(id)
		end
		local total = #Players:GetPlayers() - 1
		-- ロビーで確認したあとに人数が変わっているかもしれないので、ここでも確かめる
		local open: { [string]: boolean } = {}
		for id, g in guilds do
			open[id] = g.open
		end
		local battleInfo = {
			remainingSeconds = if phase == "running" then phaseEndsAt - now() else Config.Match.DurationSeconds,
			totalPlayers = total,
			flags = counts,
			open = open,
		}
		if phase ~= "running" and phase ~= "waiting" and phase ~= "countdown" then
			return nil, nil, nil, false, false
		end
		local choice: AutoMatch.Choice? = nil
		local ok, flag = MatchRules.canJoin(battleInfo, if ticket.mercenary then nil else ticket.guildId)
		if ticket.automatic then
			if total >= Config.Server.NewTeamJoinLimit or battleInfo.remainingSeconds <= Config.Match.JoinCutoffSeconds then
				automaticClosed = true
			end
			local reserved = MatchBridge.hasBattleReservation(game.PrivateServerId, player.UserId)
			local automaticInfo: AutoMatch.Battle = {
				remainingSeconds = battleInfo.remainingSeconds,
				totalPlayers = total,
				flags = counts,
				open = open,
				autoClosed = automaticClosed,
				reserved = reserved,
			}
			choice = AutoMatch.choose(automaticInfo, if ticket.mercenary then nil else ticket.guildId, ticket.open)
			ok, flag = choice ~= nil, if choice then choice.guildId else nil
		end
		-- 傭兵が参加先（受け入れのギルド・臨時ギルドA〜E）を選んで来たときは、その参加先に入れる（設計書 4.11）
		if not ticket.automatic and ticket.mercenary and ticket.chosen and ticket.guildId ~= "" then
			local chosenOk = if ticket.requeue then MatchRules.canJoin(battleInfo, ticket.guildId) else MatchRules.canJoinAs(battleInfo, ticket.guildId)
			ok, flag = chosenOk, if chosenOk then ticket.guildId else nil
		end
		if ticket.inviterId then
			local host = playerInfo[ticket.inviterId]
			ok = host ~= nil
				and host.guildId == ticket.guildId
				and (phase == "running" or phase == "countdown")
				and (counts[ticket.guildId] or 0) < Config.Match.MaxPerTeam
				and #Players:GetPlayers() <= Config.Server.MaxPlayers
			flag = if ok then ticket.guildId else nil
		end
		if ok and flag then
			local existing = guilds[flag]
			if existing then
				return flag, existing.name, existing.color, ticket.mercenary, existing.temporary
			end
			local temp = string.sub(flag, 1, 4) == "tmp_"
			local name = if temp then (MatchRules.tempLetterOf(flag) or ticket.guildName) else ticket.guildName
			local g = ensureGuild(flag, name, rgb(ticket.color), temp)
			if choice and choice.replaces then
				mergeTemporary(choice.replaces, g)
			end
			g.open = ticket.open ~= false
			return flag, g.name, g.color, ticket.mercenary, g.temporary
		end
	end
	return nil, nil, nil, false, false
end

local function onPlayerAdded(player: Player)
	local joinOk, joined: any = pcall(function()
		return player:GetJoinData()
	end)
	if joinOk and not isTest and joined.SourcePlaceId ~= Config.LobbyPlaceId then
		local friends = require(Common.FriendService)
		local inviter = friends.inviter(player)
		for _ = 1, 10 do
			if inviter or not player.Parent then
				break
			end
			task.wait(1)
			inviter = friends.inviter(player)
		end
		if inviter and friends.routeToLobby(player) then
			return
		end
	end
	local data = PlayerStore.get(player) or PlayerStore.load(player)
	if not data then
		return
	end
	while admissionOwner do
		task.wait()
	end
	admissionOwner = player
	local guildId, name, color, mercenary, temporary = resolveGuild(player)
	if not guildId or not name or not color then
		admissionOwner = nil
		notifyEvent:FireClient(player, { key = "notify.cannotJoinBattle" }, "error")
		task.wait(2)
		if not Travel.toLobby({ player }) then
			player:Kick(Locale.t("kick.noBattle", nil, Locale.preferredLanguage(data.settings and data.settings.language, player.LocaleId)))
		end
		return
	end
	local g = ensureGuild(guildId, name, color, temporary)
	humanTeamsSeen[guildId] = true
	if rewardsEnabled then
		Metrics.onboarding(player, "EnterBattle")
	end
	player.Team = g.team
	player:SetAttribute("GuildId", guildId)
	local allyId = currentMatchId() .. ":" .. guildId
	player:SetAttribute("AllyChatId", allyId)
	PlayerStore.update(player, function(d)
		d.lastBattleTeam = { id = allyId }
	end)
	player:SetAttribute("GuildName", name)
	-- 初めての大戦なら、画面で操作ガイドを最初に開く（設計書 4.1・#109）
	local joinedData = PlayerStore.get(player)
	-- 戦場の文字チャットは全体・味方の2つ（設計書4.7・11/4）。ギルドチャットは作らない
	if joinedData and joinedData.guildId ~= "" and table.find(joinedData.guildIds or {}, joinedData.guildId) then
		local mainGuild = GuildStore.get(joinedData.guildId)
		task.spawn(GuildChat.syncAlliance, player, if mainGuild then mainGuild.allianceId else nil)
	end
	player:SetAttribute("FirstBattle", joinedData ~= nil and (joinedData.stats.matches or 0) == 0)
	-- 練習試合に職業を選ばずに入ったときは、戦士の初期装備を持たせる
	if not data.starterChosen and isTest then
		PlayerStore.update(player, function(d)
			PlayerStore.chooseStarter(d, Jobs.starterJob)
		end)
	end
	local jobId = if Jobs.byId[data.job] and Release.job(data.job) then data.job else Jobs.starterJob
	local lo = Loadout.autoFill(jobId, data.loadouts[jobId], data.items)
	if not data.starterChosen then
		-- 本番で職業を選ばずに来た人（通常はロビーで止まるので起きない）：この試合だけ戦士の初期装備を貸す。
		-- 保存はしないので、ロビーでの最初の職業選びはそのまま残る
		jobId = Jobs.starterJob
		lo = Loadout.starterKit(jobId) or lo
	end
	player:SetAttribute("Job", jobId)
	local storeData = PlayerStore.get(player)
	playerInfo[player.UserId] = {
		guildId = guildId,
		realGuildId = if not mercenary and storeData and storeData.guildId ~= "" then storeData.guildId else nil,
		mercenary = mercenary,
		joinedAt = now(),
		activity = ActivityClock.new(now(), 0),
		contribution = CombatService.newContribution(),
		paidMoney = 0,
		paidStats = { kills = 0, assists = 0, damage = 0, captures = 0, support = 0 },
		job = jobId,
		actives = lo.actives,
		passives = lo.passives,
	}
	admissionOwner = nil
	if matchInfo and not isTest then
		matchInfo.flags[guildId] = { name = name, color = { color.R * 255, color.G * 255, color.B * 255 }, temporary = temporary, open = g.open }
		matchInfo.members[tostring(player.UserId)] = guildId
		if mercenary then
			matchInfo.mercenaries[tostring(player.UserId)] = true
		end
		task.spawn(MatchBridge.setMatch, game.PrivateServerId, matchInfo)
	end
	require(Common.Statistics).add("deployed." .. jobId)
	player.CharacterAdded:Connect(function(c)
		onCharacterAdded(player, c)
	end)
	sendLayout(player)
	broadcast()
	if phase ~= "ended" then
		spawnPlayer(player)
	end
end

local unsafeOnPlayerAdded = onPlayerAdded
onPlayerAdded = function(player: Player)
	local ok, err = pcall(unsafeOnPlayerAdded, player)
	if admissionOwner == player then
		admissionOwner = nil
	end
	if not ok then
		warn("[MatchService] Admission failed:", err)
		if player.Parent then
			Travel.toLobby({ player })
		end
	end
end

-- 象徴 ---------------------------------------------------------------

local function symbolAttackable(attacker: CombatService.Entity): boolean
	if phase ~= "running" then
		return false
	end
	if now() < symbol.invulnerableUntil then
		return false
	end
	return scoring.owner ~= attacker.guildId
end

local function trackOwnerContribution(info: PlayerInfo)
	local c = info.contribution
	local score = Progression.contribution({
		damage = c.damage,
		structureDamage = c.structureDamage,
		symbolDamage = c.symbolDamage,
		kills = c.kills,
		assists = c.assists,
		support = c.support,
	})
	local delta = math.max(0, score - (info.lastContributionScore or 0))
	if scoring.owner == info.guildId then
		info.ownerContributionScore = (info.ownerContributionScore or 0) + delta
	end
	info.lastContributionScore = score
end

local function capture(attacker: CombatService.Entity, cause: string?)
	local t = now()
	require(Common.Statistics).add("symbol.capture." .. (cause or "direct"))
	table.clear(directSymbolHits)
	for _, info in playerInfo do
		trackOwnerContribution(info)
	end
	if attacker.guardNumber ~= nil and Corps.definition(attacker.guildId) then
		require(Common.Statistics).add("guard.recaptured")
	end
	Scoring.capture(scoring, attacker.guildId, t)
	symbol.hp = symbol.max
	symbol.invulnerableUntil = t + Config.Symbol.InvulnerableSeconds
	attacker.contribution.captures += 1
	local g = guilds[attacker.guildId]
	feed({
		t = "capture",
		guild = g.name,
		color = g.color,
		by = attacker.name,
		guildId = attacker.guildId,
		byGuardNumber = attacker.guardNumber,
		byJob = attacker.job,
		-- 12/2（#458）：知らせに取ったギルドの旗（紋章の絵か図柄）を出す
		icon = (function()
			local def = g.mark and Progression.MarkSymbols[g.mark.symbol]
			return if def then def.icon else nil
		end)(),
		image = if g.mark then g.mark.image else nil,
	})
	-- 設計書 11.1b G-4: 象徴が割られたら、割ったギルド以外の全員をスタート地点（無敵エリア）に戻す
	if built then
		for _, player in Players:GetPlayers() do
			local pInfo = playerInfo[player.UserId]
			if pInfo and pInfo.guildId ~= attacker.guildId then
				local c = player.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				if h and h.Health > 0 then
					CombatService.graceMovement(c, 2)
					local list = built.startSpawns
					local cf = list[math.random(1, #list)]
					c:PivotTo(cf + Vector3.new(math.random(-20, 20) / 10, 0, math.random(-20, 20) / 10))
				end
			end
		end
		-- 11/28（#439）：兵士も同じ。新しい城主の兵士以外は、城の中に残さずスタート地点へ戻す。
		for _, e in CombatService.allEntities() do
			if not e.player and e.alive and e.guildId ~= attacker.guildId and e.model and e.model.Parent then
				local list = built.startSpawns
				e.model:PivotTo(list[math.random(1, #list)] + Vector3.new(math.random(-30, 30) / 10, 0, math.random(-30, 30) / 10))
			end
		end
	end
	updateFlags()
	broadcast()
end

local function onSymbolHit(attacker: CombatService.Entity, amount: number)
	if amount > 0 then
		symbolHitSerial += 1
		directSymbolHits[attacker] = symbolHitSerial
	end
	if built then
		Net.event("Fx"):FireAllClients({
			t = "hit",
			pos = built.symbolPosition,
			victim = built.symbol,
			attacker = attacker.model,
			amount = math.floor(amount),
			symbol = true,
		})
	end
	symbol.hp -= amount
	if symbol.hp <= 0 then
		capture(attacker)
	end
end

-- #351：象徴室の中にいる攻め手で一定の削り。直接攻撃の履歴は今も在室するキャラだけ有効。
local function erodeSymbol(dt: number)
	if not built or not currentMap or dt <= 0 then
		return
	end
	local center = built.symbolPosition
	local cx, cz = MapGeometry.cellCenter(built.dims, currentMap.symbol.x, currentMap.symbol.y)
	local half = built.dims.cellSize / 2 - 1
	local nearest: CombatService.Entity? = nil
	local lastHitter: CombatService.Entity? = nil
	local nearestDistance, lastSerial = math.huge, -math.huge
	for _, e in CombatService.allEntities() do
		if e.alive and e.root and e.root.Parent and e.stealthUntil <= workspace:GetServerTimeNow() and symbolAttackable(e) then
			local pos = e.root.Position
			if math.abs(pos.X - cx) < half and math.abs(pos.Z - cz) < half and math.abs(pos.Y - center.Y) <= 12 then
				local distance = (pos - center).Magnitude
				if distance < nearestDistance then
					nearest, nearestDistance = e, distance
				end
				local serial = directSymbolHits[e]
				if serial and serial > lastSerial then
					lastHitter, lastSerial = e, serial
				end
			end
		end
	end
	if not nearest then
		return
	end
	-- 削りは人数に依存せず、直接攻撃の貢献度に加えない。
	symbol.hp -= math.min(Config.Symbol.SiegePerSecond * dt, math.max(0, symbol.hp))
	if symbol.hp <= 0 then
		capture(lastHitter or nearest, "erosion")
	end
end

-- 撃破 ---------------------------------------------------------------

local function onDeath(victim: CombatService.Entity, killer: CombatService.Entity?, assisters: { CombatService.Entity })
	if killer and phase == "running" then
		local stats = require(Common.Statistics)
		local kind = if victim.player then "human" else "guard"
		local source = if killer.player then "human" else "guard"
		stats.add("kills." .. source .. "." .. kind .. "." .. tostring(killer.job or "unknown") .. "." .. tostring(victim.lastAttackSkill or "unknown"))
		stats.add("deaths." .. kind .. "." .. tostring(victim.job or "unknown"))
	end
	if killer and phase == "running" then
		Scoring.kill(scoring, killer.guildId)
	end
	local kg = if killer then guilds[killer.guildId] else nil
	local vg = guilds[victim.guildId]
	feed({
		t = "kill",
		killer = if killer then killer.name else nil,
		killerGuardNumber = if killer then killer.guardNumber else nil,
		killerGuardJob = if killer then killer.job else nil,
		victimGuardNumber = victim.guardNumber,
		victimJob = victim.job,
		-- 自分かどうかは ID で見分ける（表示名は同じ人がいることがある）。bot は nil
		killerId = if killer and killer.player then killer.player.UserId else nil,
		victimId = if victim.player then victim.player.UserId else nil,
		killerGuildId = if killer then killer.guildId else nil,
		killerGuildName = if kg then kg.name else nil,
		killerUsername = if killer and killer.player then killer.player.Name else nil,
		killerJob = if killer then victim.lastAttackJob else nil,
		killerSkill = if killer then victim.lastAttackSkill else nil,
		killerColor = if kg then kg.color else nil,
		victim = victim.name,
		victimGuildId = victim.guildId,
		victimColor = if vg then vg.color else nil,
		assists = #assisters,
	})
	for _, a in assisters do
		if a.player then
			feedEvent:FireClient(a.player, { t = "assist", victim = victim.name, victimGuardNumber = victim.guardNumber, victimJob = victim.job })
		end
	end
	if victim.player then
		scheduleRespawn(victim.player)
	elseif victim.model.Parent then
		task.delay(3, function()
			victim.model:Destroy()
		end)
	end
end

-- 結果 ---------------------------------------------------------------

local function saveWeaponStats()
	local stats = CombatService.takeWeaponDamage()
	if isTest or next(stats) == nil then
		return
	end
	task.spawn(function()
		pcall(function()
			local ds = DataStoreService:GetDataStore("WeaponStats_v1")
			ds:UpdateAsync("day_" .. Progression.dayNumber(os.time()), function(old: any)
				local t = old or {}
				for id, dmg in stats do
					t[id] = (t[id] or 0) + dmg
				end
				return t
			end)
		end)
	end)
end

-- 行動からお金を計算して、まだ渡していない分を渡す（試合中は 15 秒ごと、終わりに最後の分。設計書 11.1b M-2）
local function activityOf(
	c: CombatService.Contribution,
	won: boolean?,
	activeSeconds: number?,
	active: boolean?,
	dailyBattle: boolean?,
	dailyWin: boolean?,
	guildBonus: boolean?,
	fullTime: boolean?
): Progression.Activity
	return {
		active = active,
		contributionScore = Progression.contribution({
			damage = c.damage,
			structureDamage = c.structureDamage,
			symbolDamage = c.symbolDamage,
			kills = c.kills,
			assists = c.assists,
			support = c.support,
			damageTaken = c.damageTaken,
		}),
		damageDealt = c.damage + c.symbolDamage + c.structureDamage,
		damageTaken = c.damageTaken,
		support = c.support,
		moved = c.moved,
		kills = c.kills,
		assists = c.assists,
		captures = c.captures,
		won = won,
		activeSeconds = activeSeconds,
		matchDurationSeconds = Config.Match.DurationSeconds,
		dailyBattle = dailyBattle,
		dailyWin = dailyWin,
		guild = guildBonus,
		fullTime = fullTime,
	}
end

-- 所属の情報は互換のため渡すが、#370では全陣営の所属倍率は1倍。
local function fightsAsGuild(info: PlayerInfo): boolean
	local g = guilds[info.guildId]
	return g ~= nil and not g.temporary
end

local function activityObserved(c: CombatService.Contribution): number
	-- 被ダメージだけでは放置中の時間を増やさない。
	return c.moved + c.damage + c.symbolDamage + c.structureDamage + c.support + c.kills + c.assists + c.captures
end

local function sampleActivity(player: Player)
	local info = playerInfo[player.UserId]
	if not info then
		return
	end
	trackOwnerContribution(info)
	local entity = CombatService.entityOf(player)
	local beforeSeconds = info.activity.seconds
	ActivityClock.step(
		info.activity,
		now(),
		activityObserved(info.contribution),
		phase == "running" and ((entity ~= nil and entity.alive) or respawnPending[player] == true),
		Config.Money.ActivityGraceSeconds
	)
	if phase == "running" and scoring.owner == info.guildId then
		info.occupationSeconds = (info.occupationSeconds or 0) + math.max(0, info.activity.seconds - beforeSeconds)
	end
end

-- 行動時間と城主中の貢献で確定した額だけを差額払いする。
-- 最終順位・勝敗に依存させず、離脱時も獲得済みのお金を減らさない。
local function creditMoney(player: Player, won: boolean?, active: boolean?, dailyBattle: boolean?, dailyWin: boolean?, fullTime: boolean?)
	local info = playerInfo[player.UserId]
	if not info or not rewardsEnabled then
		return
	end
	sampleActivity(player)
	local activity = activityOf(info.contribution, won == true, info.activity.seconds, active == true, dailyBattle, dailyWin, fightsAsGuild(info), fullTime)
	activity.ownerContributionScore = info.ownerContributionScore or 0
	activity.occupationSeconds = info.occupationSeconds or 0
	local data = PlayerStore.get(player)
	if data then
		activity.dailyBattle = data.lastMatchDay ~= Progression.dayNumber(os.time())
	end
	activity.premium = Progression.hasRewardMembership(player)
	local total = Progression.money(activity)
	local delta = total - info.paidMoney
	if delta > 0 then
		if not PlayerStore.get(player) then
			return
		end
		info.paidMoney = total
		PlayerStore.update(player, function(d)
			d.gold.free += delta
		end)
		feedEvent:FireClient(player, { t = "money", total = total })
	end
end

-- 試合で入ったお金を 1 回だけ記録する（15 秒ごとの小分けの支払いを毎回送らない。設計書 11.10 O-2）
local function logMoney(player: Player)
	local info = playerInfo[player.UserId]
	if not info or not rewardsEnabled or info.loggedMoney then
		return
	end
	info.loggedMoney = true
	local data = PlayerStore.get(player)
	Metrics.gold(player, true, info.paidMoney, if data then data.gold.free + data.gold.paid else 0, "Gameplay", "match")
end

-- 試合ID：ロビーが決めた対戦ID（練習試合はサーバーID）＋このサーバーでの通し番号。
-- 結果の保存に付けて、同じ試合の結果を二重に反映しないようにする

-- 個人の戦績（撃破・ダメージなど）のうち、まだ保存していない分を足す。
-- 途中で抜けた人の分も残すため、抜けるときと試合終了時に呼ぶ（試合数・勝利数は終了時だけ）
local function flushStats(player: Player)
	local info = playerInfo[player.UserId]
	if not info or not rewardsEnabled or not PlayerStore.get(player) then
		return
	end
	local c = info.contribution
	local now_ = { kills = c.kills, assists = c.assists, damage = math.floor(c.damage), captures = c.captures, support = math.floor(c.support) }
	local paid = info.paidStats
	local d = {
		kills = now_.kills - paid.kills,
		assists = now_.assists - paid.assists,
		damage = now_.damage - paid.damage,
		captures = now_.captures - paid.captures,
		support = now_.support - paid.support,
	}
	info.paidStats = now_
	PlayerStore.update(player, function(data)
		data.stats.kills += d.kills
		data.stats.assists = (data.stats.assists or 0) + d.assists
		data.stats.damage += d.damage
		data.stats.captures += d.captures
		data.stats.support = (data.stats.support or 0) + d.support
	end)
end

-- 戦績が届いた実績を達成にして、本人に知らせる（設計書 11.4 E-3）
-- 試合の中で起きた戦闘の量（与えた・受けたダメージの合計）。増えたら「戦闘あり」（#106）

local function finishMatch(reason: string)
	local aggregate = require(Common.Statistics)
	if scoring.owner and Corps.definition(scoring.owner) and playersOf(scoring.owner) == 0 then
		aggregate.add("guard.defended")
	else
		aggregate.add("guard.defeated")
	end
	for _, player in Players:GetPlayers() do
		sampleActivity(player)
	end
	phase = "ended"
	phaseEndsAt = now() + Config.Match.ResultSeconds
	for _, entity in CombatService.allEntities() do
		entity.model:SetAttribute("MatchFinished", true)
		entity.root.Anchored = true
		entity.humanoid.WalkSpeed = 0
	end
	local result = Scoring.finish(scoring, guildOrder, now())
	local winner = result.winner
	for _, player in Players:GetPlayers() do
		local info = playerInfo[player.UserId]
		Net.event("Feed"):FireClient(player, { t = "outcome", draw = winner == nil, won = info ~= nil and winner == info.guildId })
	end
	local ranking = {}
	for _, r in result.ranking do
		local g = guilds[r.guildId]
		table.insert(
			ranking,
			{ id = r.guildId, name = g.name, temporary = g.temporary and string.sub(r.guildId, 1, 4) == "tmp_", color = g.color, points = r.points }
		)
	end
	local summary = {
		winner = winner,
		winnerName = if winner and guilds[winner] then guilds[winner].name else nil,
		ranking = ranking,
		reason = reason, -- 新しい試合は "time"（時間切れ）。旧結果の翻訳キーは互換のため維持。
		matchId = currentMatchId(),
	}
	lastResultSummary = summary

	-- 個人の貢献度とお金
	local perGuild: { [string]: { { player: Player, score: number } } } = {}
	for _, player in Players:GetPlayers() do
		local info = playerInfo[player.UserId]
		if info then
			local c = info.contribution
			local score = Progression.contribution({
				damage = c.damage,
				structureDamage = c.structureDamage,
				symbolDamage = c.symbolDamage,
				kills = c.kills,
				assists = c.assists,
				support = c.support,
				damageTaken = c.damageTaken,
			})
			perGuild[info.guildId] = perGuild[info.guildId] or {}
			table.insert(perGuild[info.guildId], { player = player, score = score })
		end
	end
	-- 全員の成績表と表彰（設計書 11.8 U-5 の仮決定：結果画面に全員分と MVP・最多撃破・最多支援）
	local board = {}
	for gid, list in perGuild do
		for _, entry in list do
			local c = playerInfo[entry.player.UserId].contribution
			table.insert(board, {
				userId = entry.player.UserId,
				name = entry.player.DisplayName,
				guildName = guilds[gid].name,
				color = guilds[gid].color,
				kills = c.kills,
				assists = c.assists,
				deaths = c.deaths,
				damage = math.floor(c.damage + c.symbolDamage + c.structureDamage),
				damageTaken = math.floor(c.damageTaken or 0),
				symbolDamage = math.floor(c.symbolDamage or 0),
				support = math.floor(c.support),
				score = entry.score,
			})
		end
	end
	table.sort(board, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.userId < b.userId
	end)
	while #board > Config.Match.ResultBoardRows do
		table.remove(board)
	end
	summary.board = board
	-- DataStore accepts plain data, whereas the live scoreboard contains Color3 values.
	local function savedRows(rows: { any }): { any }
		local copies = {}
		for _, row in rows do
			local copy = table.clone(row)
			if typeof(copy.color) == "Color3" then
				copy.color = { math.round(copy.color.R * 255), math.round(copy.color.G * 255), math.round(copy.color.B * 255) }
			end
			table.insert(copies, copy)
		end
		return copies
	end
	local savedRanking, savedBoard = savedRows(ranking), savedRows(board)

	-- 活躍（設計書 6・11.1b M-2 の仮決定）：その試合に出た全員のうち、貢献度の上位 3 割（最低 1 人）。同点は含める
	local scores = {}
	for _, list in perGuild do
		for _, entry in list do
			table.insert(scores, entry.score)
		end
	end
	table.sort(scores, function(a, b)
		return a > b
	end)
	local activeLine = scores[math.max(1, math.ceil(#scores * Config.Money.ActiveTopRatio))] or math.huge
	-- 結果画面の「活躍した人」（お金の活躍と同じ線。設計書 5章・#110）
	for _, row in board do
		row.active = row.score >= activeLine
	end

	local guildXp: { [string]: number } = {}
	for gid, list in perGuild do
		table.sort(list, function(a, b)
			if a.score ~= b.score then
				return a.score > b.score
			end
			return a.player.UserId < b.player.UserId
		end)
		local rank = 0
		for i, entry in list do
			-- 同点は同じ順位（1位・2位・2位・4位）
			if i == 1 or entry.score ~= list[i - 1].score then
				rank = i
			end
			local player = entry.player
			local info = playerInfo[player.UserId]
			local c = info.contribution
			local won = winner == gid
			local active = entry.score >= activeLine

			local data = PlayerStore.get(player)
			local curDay = Progression.dayNumber(os.time())
			local isDailyBattle = false
			local isDailyWin = false
			if rewardsEnabled and data then
				local hasMoved = c.moved >= Config.Money.ActiveMovementThreshold
				local hasCombat = c.damage + c.symbolDamage + c.structureDamage + c.support + c.kills + c.assists + c.captures > 0
				if (hasMoved or hasCombat) and data.lastMatchDay ~= curDay then
					isDailyBattle = true
				end
				if won and (hasMoved or hasCombat) and data.lastDailyWinDay ~= curDay then
					isDailyWin = true
				end
			end

			-- 10 分死守のボーナス：城主として 10 分守り切って勝ち、その間に戦闘があった（#105）
			local fullTime = false
			creditMoney(player, won, active, isDailyBattle, isDailyWin, fullTime)
			local activity = activityOf(c, won, info.activity.seconds, active, isDailyBattle, isDailyWin, fightsAsGuild(info), fullTime)
			activity.ownerContributionScore = info.ownerContributionScore or 0
			activity.occupationSeconds = info.occupationSeconds or 0
			activity.premium = Progression.hasRewardMembership(player)
			local total, lines = Progression.money(activity)
			if not rewardsEnabled then
				total, lines = 0, { { key = "money.practice", amount = 0 } }
			end
			local personal = {
				won = won,
				draw = winner == nil,
				guildName = guilds[gid].name,
				winnerName = summary.winnerName,
				ranking = savedRanking,
				board = savedBoard,
				reason = reason,
				contribution = entry.score,
				rank = rank,
				money = total,
				moneyLines = lines,
				kills = c.kills,
				assists = c.assists,
				damage = math.floor(c.damage + c.symbolDamage + c.structureDamage),
				-- 結果の詳細タブ用（成績表に載らない人数のときも、自分の分は出せるように）
				deaths = c.deaths,
				damageTaken = math.floor(c.damageTaken or 0),
				symbolDamage = math.floor(c.symbolDamage or 0),
				support = math.floor(c.support),
				at = os.time(),
				matchId = summary.matchId,
			}
			flushStats(player)
			logMoney(player)
			if rewardsEnabled then
				Metrics.onboarding(player, "FinishBattle")
				Metrics.event(player, "MatchFinished", math.floor(now() - info.joinedAt), {
					reason = reason,
					result = if winner == nil then "draw" elseif won then "win" else "lose",
					guilds = #guildOrder,
					players = #Players:GetPlayers(),
				})
				Metrics.matchJobResult(player, info.job, info.actives, won, math.floor(now() - info.joinedAt))
				local skillMetrics = CombatService.basicMetrics(info.contribution)
				Metrics.event(player, "MatchStealthSeconds", skillMetrics.stealthSeconds, { job = info.job })
				Metrics.event(player, "MatchPlaceableActivations", skillMetrics.placeActivations, { job = info.job })
				Metrics.event(player, "MatchPhysicalEvades", skillMetrics.evades, { job = info.job })
			end
			PlayerStore.update(player, function(d)
				if d.lastResult and d.lastResult.matchId == personal.matchId then
					return -- 反映済み
				end
				local participated = rewardsEnabled
					and info.activity.seconds >= Config.Quests.ActiveSeconds
					and (c.moved >= Config.Money.ActiveMovementThreshold or c.damage + c.symbolDamage + c.structureDamage + c.support + c.kills + c.assists > 0)
				local questGold = 0
				d.quests, questGold = Quests.apply(
					d.quests,
					os.time(),
					personal.matchId,
					{ matches = if participated then 1 else 0, contribution = if participated then entry.score else 0 }
				)
				if questGold > 0 then
					d.gold.free += questGold
					personal.money += questGold
					table.insert(personal.moneyLines, { key = "money.quests", amount = questGold })
					Metrics.gold(player, true, questGold, d.gold.free + d.gold.paid, "Gameplay", "quest")
				end
				d.stats.matches += 1
				d.stats.wins += if won then 1 else 0
				if isDailyBattle then
					d.lastMatchDay = curDay
				end
				if isDailyWin then
					d.lastDailyWinDay = curDay
				end
				d.lastResult = personal
			end)
			-- ギルドの経験値は本人の選択中のギルドへ（同盟のチームでも自分のギルド。#92）
			local xpGuild = info.realGuildId or gid
			if isDailyBattle and Config.Guild.DailyBattleXp then
				guildXp[xpGuild] = (guildXp[xpGuild] or 0) + Config.Guild.DailyBattleXp
			end
			if isDailyWin and Config.Guild.DailyWinXp then
				guildXp[xpGuild] = (guildXp[xpGuild] or 0) + Config.Guild.DailyWinXp
			end
			local msg = table.clone(personal)
			msg.t = "result"
			feedEvent:FireClient(player, msg)
			if not info.mercenary then
				guildXp[xpGuild] = (guildXp[xpGuild] or 0) + entry.score
			end
		end
	end
	-- 同盟のチーム（ID が al_）は、チームの結果を、そのチームで戦った人の選択中のギルドそれぞれに入れる（#92）
	local realGuildsOf: { [string]: { [string]: boolean } } = {}
	for _, info in playerInfo do
		if info.realGuildId and string.sub(info.guildId, 1, 3) == "al_" then
			realGuildsOf[info.guildId] = realGuildsOf[info.guildId] or {}
			realGuildsOf[info.guildId][info.realGuildId] = true
		end
	end
	for gid, g in guilds do
		if not g.temporary then
			local won = winner == gid
			local caps = scoring.captures[gid] or 0
			-- 戦闘がなくて解散した試合（#106）は、ギルドランキングのポイントに加えない（お金は勝利とみなす）
			local pts = if reason == "idle" then 0 else math.floor(scoring.points[gid] or 0)
			local targets: { string } = {}
			if string.sub(gid, 1, 3) == "al_" then
				local reals: { [string]: boolean } = realGuildsOf[gid] or {}
				for real in reals do
					table.insert(targets, real)
				end
			else
				table.insert(targets, gid)
			end
			for _, target in targets do
				local eligible = false
				for enemy in humanTeamsSeen do
					if enemy ~= gid then
						eligible = true
						break
					end
				end
				local guildResult = {
					xp = guildXp[target] or 0,
					won = won and eligible,
					captures = if won and not eligible then 0 else caps,
					points = if won and not eligible then 0 else pts,
				}
				task.spawn(function()
					local ok, why = GuildStore.addResult(target, guildResult, summary.matchId)
					if not ok and why == "failed" then
						-- 何度やり直しても反映できなかった：順番待ちに入れ、ロビーのサーバーがあとで反映する
						GuildStore.queueResult(target, guildResult, summary.matchId)
					end
				end)
			end
		end
	end
	saveWeaponStats()
	feed({ t = "end", winner = summary.winnerName, reason = reason })
	broadcast()
end

-- 試合後のギルド雑談ルーム（設計書 4.7。仕組みは D-10 の仮決定）
--  戦場の予約サーバーを試合後の共通広場として再利用する。全参加者が集まり、戦闘はしない。
--  「ロビーへ戻る」で抜け、全員が抜けるとサーバーは閉じる。練習試合では一定時間で次の試合へ
local roomFolder: Folder? = nil

local function postTeams(): { PostLobby.TeamInfo }
	local teams = {}
	for _, gid in guildOrder do
		if Corps.definition(gid) and playersOf(gid) == 0 then
			continue
		end
		local i = #teams + 1
		local g = guilds[gid]
		local flagGuildId: string? = nil
		if string.sub(gid, 1, 3) == "al_" then
			for _, info in playerInfo do
				if info.guildId == gid and info.realGuildId and (not flagGuildId or info.realGuildId < flagGuildId) then
					flagGuildId = info.realGuildId
				end
			end
		elseif not g.temporary then
			flagGuildId = gid
		end
		local flag = if flagGuildId then GuildStore.get(flagGuildId) else nil
		local name = if flag then flag.name else g.name
		local color = if flag
			then Progression.FlagColors[flag.colorIndex].rgb
			else { math.round(g.color.R * 255), math.round(g.color.G * 255), math.round(g.color.B * 255) }
		table.insert(teams, { id = gid, name = name, color = color, room = i, flagGuildId = flagGuildId, mark = g.mark or fallbackMark(g.index) })
	end
	return teams
end
local function studioPractice(): any
	local modules = game:GetService("ServerScriptService"):FindFirstChild("Lobby") or game:GetService("ServerScriptService"):FindFirstChild("LobbyPreview")
	assert(modules, "Studio lobby modules")
	local loadModule = require :: any
	return loadModule((modules :: any):FindFirstChild("LobbyPractice"))
end
local function buildRooms()
	local modules = game:GetService("ServerScriptService"):FindFirstChild("Lobby") or game:GetService("ServerScriptService"):FindFirstChild("LobbyPreview")
	assert(modules, "Studio lobby modules")
	local loadModule = require :: any
	local world = loadModule((modules :: any):FindFirstChild("LobbyWorld"))
	roomFolder = world.build()
	world.setFlagRooms(postTeams())
	studioPractice().start(roomFolder)
	table.clear(roomCenters)
	for _, team in postTeams() do
		roomCenters[team.id] = LobbyLayout.roomCenter(team.room)
	end
	if built and built.folder.Parent then
		for _, piece in built.folder:GetDescendants() do
			if piece:IsA("BasePart") then
				piece.CFrame += Vector3.new(0, -3000, 0)
			end
		end
	end
end

local function moveToRoom(player: Player)
	local info = playerInfo[player.UserId]
	local c = player.Character
	local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not info or not root then
		return
	end
	local center = roomCenters[info.guildId]
	if center then
		local character = c :: Model
		CombatService.graceMovement(character, 3)
		character:PivotTo(CFrame.new(center + Vector3.new(math.random(-6, 6), 4, math.random(-3, 3))))
	end
end

local function openRooms()
	phase = "rooms"
	for _, entity in CombatService.allEntities() do
		entity.model:SetAttribute("MatchFinished", nil)
		entity.root.Anchored = false
	end
	phaseEndsAt = now() + (if isTest then Config.Match.RoomSecondsInTest else 0)
	MatchBridge.removeBattle(game.PrivateServerId)
	CombatService.clearAll()
	if not RunService:IsStudio() then
		for _, player in Players:GetPlayers() do
			Net.event("TravelScreen"):FireClient(player, true, Config.LobbyPlaceId)
		end
		local members = {}
		for _, p in Players:GetPlayers() do
			local info = playerInfo[p.UserId]
			if info then
				members[tostring(p.UserId)] = info.guildId
			end
		end
		local lobby = PostLobby.create(currentMatchId(), members, postTeams())
		local players = Players:GetPlayers()
		if #players > 0 and (not lobby or not PostLobby.send(players, lobby, isTest)) then
			Travel.toLobby(players, isTest)
		end
		feed({ t = "rooms" })
		broadcast()
		return
	end
	buildRooms()
	for _, player in Players:GetPlayers() do
		player:SetAttribute("SocialRoom", true)
		respawnPending[player] = nil
		local c = player.Character
		if c then
			CombatService.unregister(c)
		end
		local h = c and c:FindFirstChildOfClass("Humanoid")
		if not h or h.Health <= 0 then
			spawnPlayer(player) -- 倒れていた人は部屋で起こす（CharacterAdded で部屋へ移す）
		else
			moveToRoom(player)
		end
	end
	feed({ t = "rooms" })
	broadcast()
	if RunService:IsStudio() then
		workspace:SetAttribute("PrivateDebugOwner", nil)
		workspace:SetAttribute("PrivateDebugTeam", nil)
		workspace:SetAttribute("PrivateDebugBots", nil)
		for _, p in Players:GetPlayers() do
			p:SetAttribute("StudioBattle", false)
		end
	end
end

-- 試合の準備 ---------------------------------------------------------

local function setupMatch(seed: number)
	automaticClosed = false
	for _, player in Players:GetPlayers() do
		player:SetAttribute("SocialRoom", false)
	end
	matchSerial += 1
	scoring = Scoring.new()
	table.clear(humanTeamsSeen)
	local counts: { [string]: number } = {}
	local open: { [string]: boolean } = {}
	for id, g in guilds do
		counts[id], open[id] = playersOf(id), g.open
	end
	local seeded: { [string]: number } = if matchInfo and matchInfo.initialOwner then counts else Corps.seed(counts, open)
	if not (matchInfo and matchInfo.initialOwner) then
		seeded[Corps.Defender] = seeded[Corps.Defender] or 0
	end
	for id in seeded do
		local team = Corps.definition(id)
		if team then
			ensureGuild(id, team.name, rgb(team.rgb), true).open = true
		end
	end
	scoring.owner = if matchInfo and matchInfo.initialOwner and guilds[matchInfo.initialOwner] then matchInfo.initialOwner else Defenders.GuildId
	table.clear(directSymbolHits)
	symbolHitSerial = 0
	symbol.max = Config.Symbol.MaxHp
	symbol.hp = symbol.max
	symbol.invulnerableUntil = 0
	lastResultSummary = nil
	currentMap = MapGen.generate(seed)
	local map = currentMap :: MapGen.Map
	print(`[Match] seed={map.seed} attempt={map.attempt} dist={map.stats.distance} routes={map.stats.routes} gates={map.stats.gates}`)
	built = MapBuilder.build(map)
	CombatService.clearAll()
	updateFlags()
	sendLayout(nil)
	resetEvent:Fire()
end

-- スタート地点の出口をふさぐ柵（戦闘開始で外す）
local startGate: Part? = nil
local function setStartGate(closed: boolean)
	if closed and not startGate and built then
		local minX, maxX = -built.dims.width * built.dims.cellSize / 2, built.dims.width * built.dims.cellSize / 2
		local p = Instance.new("Part")
		p.Name = "StartGate"
		p.Anchored = true
		p.Size = Vector3.new(maxX - minX, 12, 1)
		p.CFrame = CFrame.new(0, 6, 1)
		p.Transparency = 0.6
		p.Color = Color3.fromRGB(255, 220, 120)
		p.Material = Enum.Material.ForceField
		p.Parent = built.folder
		startGate = p
	elseif not closed and startGate then
		startGate:Destroy()
		startGate = nil
	end
end

local function publishBattle()
	if #Players:GetPlayers() >= Config.Server.NewTeamJoinLimit or (phase == "running" and phaseEndsAt - now() <= Config.Match.JoinCutoffSeconds) then
		automaticClosed = true
	end
	if isTest or not matchInfo then
		return
	end
	local counts: { [string]: number } = {}
	local names: { [string]: string } = {}
	local open: { [string]: boolean } = {}
	for id, g in guilds do
		counts[id] = playersOf(id)
		names[id] = g.name
		open[id] = g.open
	end
	local present: { [string]: boolean } = {}
	for uid in playerInfo do
		if Players:GetPlayerByUserId(uid) then
			present[tostring(uid)] = true
		end
	end
	MatchBridge.publishBattle({
		privateServerId = game.PrivateServerId,
		matchId = matchInfo.matchId,
		createdAt = matchInfo.createdAt,
		autoClosed = automaticClosed,
		present = present,
		accessCode = matchInfo.accessCode,
		remainingSeconds = if phase == "running" then math.max(0, phaseEndsAt - now()) else Config.Match.DurationSeconds,
		totalPlayers = #Players:GetPlayers(),
		flags = counts,
		names = names,
		open = open,
		owner = scoring.owner,
		updatedAt = os.time(),
	})
end

local function expectedArrivals(): number
	if not matchInfo then
		return 1
	end
	local n = 0
	for _ in matchInfo.members do
		n += 1
	end
	return n
end

local function phaseIs(expected: string): boolean
	return phase == expected
end

local function runLoop()
	local generation = matchSerial
	while true do
		-- 待機：全員の到着か時間切れまで
		phase = "waiting"
		phaseEndsAt = now() + (if isTest then 3 else Config.Match.ArrivalWaitSeconds)
		setStartGate(true)
		broadcast()
		while now() < phaseEndsAt and phaseIs("waiting") and generation == matchSerial do
			if not isTest and #Players:GetPlayers() >= expectedArrivals() then
				break
			end
			task.wait(0.5)
		end
		if not phaseIs("waiting") or generation ~= matchSerial then
			return
		end
		if not isTest and #Players:GetPlayers() == 0 then
			-- 誰も来なかった
			MatchBridge.removeBattle(game.PrivateServerId)
			return
		end
		phase = "countdown"
		phaseEndsAt = now() + Config.Match.CountdownSeconds
		broadcast()
		feed({ t = "announce", key = "announce.soon" })
		task.wait(Config.Match.CountdownSeconds)
		if not phaseIs("countdown") or generation ~= matchSerial then
			return
		end

		phase = "running"
		for _, info in playerInfo do
			info.activity = ActivityClock.new(now(), activityObserved(info.contribution))
		end
		phaseEndsAt = now() + Config.Match.DurationSeconds
		setStartGate(false)
		scoring.ownerSince = now()
		scoring.heldSince = now()
		feed({ t = "announce", key = "announce.start" })
		broadcast()
		local lastBroadcast = 0
		local lastPublish = 0
		local lastCredit = now()
		local reason = "time"
		local lastErode = now()
		while now() < phaseEndsAt and phaseIs("running") and generation == matchSerial do
			local t = now()
			erodeSymbol(t - lastErode)
			lastErode = t
			for _, p in Players:GetPlayers() do
				sampleActivity(p)
			end
			Scoring.tick(scoring, t)
			if t - lastBroadcast >= 1 then
				lastBroadcast = t
				broadcast()
			end
			if t - lastPublish >= 10 then
				lastPublish = t
				task.spawn(publishBattle)
			end
			if t - lastCredit >= 15 then
				lastCredit = t
				for _, p in Players:GetPlayers() do
					task.spawn(creditMoney, p)
				end
			end
			task.wait(0.25)
		end

		if not phaseIs("running") or generation ~= matchSerial then
			return
		end
		finishMatch(reason)
		task.wait(Config.Match.ResultSeconds)
		if generation ~= matchSerial or not phaseIs("ended") then
			return
		end
		openRooms()

		-- 自動再戦・次試合の予約は廃止。Studioも通常の出撃操作で次戦を始める。
		return
	end
end

local function configureCombat()
	CombatService.start({
		canFight = function()
			return phaseIs("running")
		end,
		symbolAttackable = symbolAttackable,
		symbolPosition = function()
			return if built then built.symbolPosition else nil
		end,
		onSymbolHit = onSymbolHit,
		symbolHealth = function()
			return symbol.hp
		end,
		onDeath = onDeath,
		guildIndex = guildIndex,
		isStartArea = function(pos)
			if not built then
				return false
			end
			return MapGeometry.isStartArea(built.dims, pos.X, pos.Z)
		end,
		isOwnerGuild = function(guildId)
			return scoring.owner == guildId
		end,
	})
end

function MatchService.start()
	stateEvent = Net.event("BattleState")
	feedEvent = Net.event("Feed")
	notifyEvent = Net.event("Notify")
	layoutEvent = Net.event("MapLayout")

	local seed = math.random(1, 2 ^ 30)
	if not RunService:IsStudio() and game.PrivateServerId ~= "" then
		local debugInfo = MatchBridge.getMatch(game.PrivateServerId)
		if debugInfo and debugInfo.debugOwner and table.find(Config.AdminUserIds, debugInfo.debugOwner) then
			matchInfo = debugInfo
			isTest, rewardsEnabled = true, false
			workspace:SetAttribute("PrivateDebugOwner", tostring(debugInfo.debugOwner))
			workspace:SetAttribute("PrivateDebugBots", debugInfo.debugBots or 0)
			workspace:SetAttribute("PrivateDebugTeam", debugInfo.members[tostring(debugInfo.debugOwner)])
			Net.setup()
		end
	end
	if not isTest then
		for _ = 1, 10 do
			matchInfo = MatchBridge.getMatch(game.PrivateServerId)
			if matchInfo then
				break
			end
			task.wait(1)
		end
		if matchInfo then
			seed = matchInfo.seed
			for gid, f in matchInfo.flags do
				local g = ensureGuild(gid, f.name, rgb(f.color), f.temporary == true or string.sub(gid, 1, 4) == "tmp_")
				g.open = f.open ~= false
			end
		else
			warn("[Match] 対戦情報が見つかりません。参加者はロビーへ戻します")
		end
	end

	configureCombat()
	setupMatch(seed)

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in Players:GetPlayers() do
		task.spawn(onPlayerAdded, p)
	end
	Players.PlayerRemoving:Connect(function(p)
		GuildChat.remove(p)
		respawnPending[p] = nil
		CombatService.removePlaceablesOfPlayer(p)
		task.defer(broadcast)
	end)
	PlayerStore.onBeforeRelease(function(p)
		if phase == "running" then
			creditMoney(p)
			flushStats(p)
			logMoney(p)
			local info = playerInfo[p.UserId]
			if info and rewardsEnabled and not PlayerStore.isClosing() then
				if not info.leftRecorded then
					local data = PlayerStore.get(p)
					local activity = activityOf(
						info.contribution,
						false,
						info.activity.seconds,
						nil,
						data ~= nil and data.lastMatchDay ~= Progression.dayNumber(os.time()),
						false,
						fightsAsGuild(info),
						false
					)
					activity.ownerContributionScore = info.ownerContributionScore or 0
					activity.occupationSeconds = info.occupationSeconds or 0
					activity.premium = Progression.hasRewardMembership(p)
					local _, lines = Progression.money(activity)
					info.leftRecorded = true
					PlayerStore.update(p, function(d)
						if not d.lastResult or d.lastResult.matchId ~= currentMatchId() then
							d.stats.matches += 1
						end
						local participated = info.activity.seconds >= Config.Quests.ActiveSeconds and activityObserved(info.contribution) > 0
						local questGold = 0
						d.quests, questGold = Quests.apply(d.quests, os.time(), currentMatchId(), {
							matches = if participated then 1 else 0,
							contribution = if participated then info.lastContributionScore or 0 else 0,
						})
						if questGold > 0 then
							d.gold.free += questGold
							table.insert(lines, { key = "money.quests", amount = questGold })
							Metrics.gold(p, true, questGold, d.gold.free + d.gold.paid, "Gameplay", "quest")
						end
						d.lastResult = {
							won = false,
							draw = false,
							reason = "leftEarly",
							matchId = currentMatchId(),
							at = os.time(),
							guildName = guilds[info.guildId].name,
							money = info.paidMoney + questGold,
							moneyLines = lines,
							contribution = info.lastContributionScore or 0,
							kills = info.contribution.kills,
							assists = info.contribution.assists,
							deaths = info.contribution.deaths,
							damage = info.contribution.damage,
							support = info.contribution.support,
							rank = 0,
						}
						if info.paidMoney > 0 then
							d.lastMatchDay = Progression.dayNumber(os.time())
						end
					end)
				end
				Metrics.event(p, "MatchLeftEarly", math.floor(now() - info.joinedAt))
			end
		end
	end)
	-- 復活待ちの間（と開始前）だけ、装備セット・職業を変えられる。次に出たときから新しいセット（設計書 4.3・4.5 E-9）
	-- 連打の制限（開始前の切り替えはキャラを作り直すので、連打でサーバーを重くさせない）
	local setLimiter = Net.rateLimiter(2, 3)
	local function applySetOrJob(player: Player, payload: any)
		if not setLimiter(player) then
			return
		end
		local info = playerInfo[player.UserId]
		local data = PlayerStore.get(player)
		if not info or not data then
			return
		end
		local waiting = phase == "waiting" or phase == "countdown"
		if not respawnPending[player] and not waiting then
			return
		end
		local targetJob = ""
		local targetSetIndex: number? = nil
		if typeof(payload) == "number" then
			local setIdx = math.floor(payload)
			if setIdx < 1 or setIdx > 3 then
				return
			end
			local s = data.equipmentSets and data.equipmentSets[setIdx]
			if not s then
				return
			end
			targetJob = s.job
			targetSetIndex = setIdx
		else
			-- 設計書 11.1b E-9：戦場で変えられるのは 3 つの装備セットの切り替えだけ（職業を直接選ぶことはできない）
			return
		end

		if targetJob == "" or not Release.job(targetJob) then
			return
		end

		if targetSetIndex then
			PlayerStore.update(player, function(d)
				PlayerStore.setActiveSet(d, targetSetIndex)
			end)
		else
			PlayerStore.update(player, function(d)
				d.job = targetJob
				if d.equipmentSets and d.equipmentSets[d.activeSet] then
					d.equipmentSets[d.activeSet].job = targetJob
				end
			end)
		end

		local lo = Loadout.autoFill(targetJob, data.loadouts[targetJob], data.items)
		if targetJob ~= info.job then
			-- C-43: 職業が変わった場合、旧職の設置物（バリケード・罠等）を即座に撤去し職跨ぎの設置物濫用を防止
			CombatService.removePlaceablesOfPlayer(player)
		end
		info.job = targetJob
		info.actives = lo.actives
		info.passives = lo.passives
		player:SetAttribute("Job", targetJob)
		if targetSetIndex then
			player:SetAttribute("ActiveSet", targetSetIndex)
		end
		local char = player.Character
		if char then
			local tag = char:FindFirstChild("GuildTag", true) :: BillboardGui?
			if tag then
				tag:SetAttribute("Job", targetJob)
			end
		end
		feedEvent:FireClient(player, { t = "setChanged", setIndex = targetSetIndex or data.activeSet, job = targetJob })
		feedEvent:FireClient(player, { t = "jobChanged", job = targetJob })
		if waiting and not respawnPending[player] then
			spawnPlayer(player) -- 開始前はその場で着替える
		end
	end

	Net.event("ChangeJob").OnServerEvent:Connect(applySetOrJob)
	if Net.event("SelectSet") then
		Net.event("SelectSet").OnServerEvent:Connect(applySetOrJob)
	end
	-- 更新などでサーバーが閉じるとき（設計書 11.10 O-4 の仮決定）：知らせてロビーへ戻す。
	-- それまでのお金・戦績は移動の前に保存される（PlayerStore の onBeforeRelease）。試合数・勝敗・ギルドの戦績は数えない
	game:BindToClose(function()
		PlayerStore.markClosing()
		if isTest then
			return
		end
		local list = Players:GetPlayers()
		if #list == 0 then
			return
		end
		notifyEvent:FireAllClients({ key = "notify.serverClosing" }, "info")
		pcall(Travel.toLobby, list)
	end)
	local leaveLimiter = Net.rateLimiter(1, 2)
	Net.func("NextMatch").OnServerInvoke = function(_player: Player)
		return { ok = false, message = { key = "room.notInRoom" } }
	end
	Net.event("LeaveRoom").OnServerEvent:Connect(function(player: Player)
		if not leaveLimiter(player) then
			return
		end
		if phase ~= "rooms" and phase ~= "ended" then
			return
		end
		if not Travel.toLobby({ player }) then
			notifyEvent:FireClient(player, { key = "notify.noTeleportInStudio" }, "info")
		end
	end)
	task.spawn(runLoop)
end

function MatchService.restartFromLobby(): boolean
	if not RunService:IsStudio() or phase ~= "rooms" then
		return false
	end
	studioPractice().stop()
	configureCombat()
	if roomFolder then
		roomFolder:Destroy()
		roomFolder = nil
	end
	table.clear(roomCenters)
	for _, p in Players:GetPlayers() do
		local info = playerInfo[p.UserId]
		if info then
			info.contribution = CombatService.newContribution()
			info.paidMoney = 0
			info.occupationSeconds = 0
			info.loggedMoney = nil
			info.leftRecorded = nil
			info.ownerContributionScore = 0
			info.lastContributionScore = 0
			info.paidStats = { kills = 0, assists = 0, damage = 0, captures = 0, support = 0 }
			info.joinedAt = now()
			info.activity = ActivityClock.new(now(), 0)
		end
		p:SetAttribute("StudioBattle", true)
	end
	setupMatch(math.random(1, 2 ^ 30))
	for _, p in Players:GetPlayers() do
		spawnPlayer(p)
	end
	task.spawn(runLoop)
	return true
end

function MatchService.humanTeams(): { [string]: number }
	local result = {}
	for _, p in Players:GetPlayers() do
		local info = playerInfo[p.UserId]
		if info then
			result[info.guildId] = (result[info.guildId] or 0) + 1
			humanTeamsSeen[info.guildId] = true
		end
	end
	return result
end

-- 兵士だけの陣営も含める。人の枠/報酬/戦績へ兵士を足さない。
function MatchService.soldierTeams(): { { id: string, name: string, color: Color3, humans: number, icon: string?, image: number? } }
	local result = {}
	for id, g in guilds do
		local humans = playersOf(id)
		if Corps.definition(id) or humans > 0 then
			local mark = g.mark and Progression.MarkSymbols[g.mark.symbol]
			table.insert(result, {
				id = id,
				name = g.name,
				color = g.color,
				humans = humans,
				icon = if mark then mark.icon else nil,
				image = if g.mark then g.mark.image else nil,
			})
		end
	end
	table.sort(result, function(a, b)
		return a.id < b.id
	end)
	return result
end

-- bot から使う
function MatchService.ensureGuild(id: string, name: string, color: Color3): number
	return ensureGuild(id, name, color, true).index
end

function MatchService.getPhase(): Phase
	return phase
end

function MatchService.getOwner(): string?
	return scoring.owner
end

function MatchService.getMap(): (MapGen.Map?, MapBuilder.Built?)
	return currentMap, built
end

-- 練習試合用：残り時間を変える
function MatchService.setRemaining(seconds: number): boolean
	if phase ~= "running" then
		return false
	end
	phaseEndsAt = now() + math.max(1, seconds)
	broadcast()
	return true
end

-- 練習試合用：職業を変える（すべての装備を持っている前提で自動で付ける）
function MatchService.setTestJob(player: Player, jobId: string): boolean
	local info = playerInfo[player.UserId]
	if not isTest or not info or not Jobs.byId[jobId] then
		return false
	end
	local testing = ContentAccess.test(player)
	if not Release.job(jobId) and not testing then
		return false
	end
	local all: { [string]: boolean } = {}
	for _, w in Weapons.list do
		all[w.id] = true
	end
	for _, a in Passives.list do
		all[a.id] = true
	end
	local lo = Loadout.starterKit(jobId)
	if testing then
		local catalog = require(Shared.SystemCatalog)
		local testLoadout: Loadout.JobLoadout = { actives = {}, passives = {} }
		for _, system in Jobs.byId[jobId].systems do
			for _, kind in { "active", "passive" } do
				local ids = {}
				for id, item in catalog do
					if item.system == system and item.kind == kind then
						table.insert(ids, id)
					end
				end
				table.sort(ids)
				for i = 1, 2 do
					table.insert(if kind == "active" then testLoadout.actives else testLoadout.passives, ids[i] or "")
				end
			end
		end
		lo = testLoadout
	end
	if not lo then
		return false
	end
	if jobId ~= info.job then
		CombatService.removePlaceablesOfPlayer(player)
	end
	info.job = jobId
	info.actives = lo.actives
	info.passives = lo.passives
	player:SetAttribute("Job", jobId)
	spawnPlayer(player)
	return true
end

-- 練習試合（Studio・本人のテスト）だけ：好きな技を4枠まで装備して出直す（技の演出・音の確認用。#177）
function MatchService.setTestSkills(player: Player, ids: any): boolean
	local info = playerInfo[player.UserId]
	if not isTest or not info or typeof(ids) ~= "table" then
		return false
	end
	local actives: { string } = {}
	for i = 1, 4 do
		local id = ids[i]
		if typeof(id) == "string" and Weapons.byId[id] and (Release.item(id) or ContentAccess.test(player)) then
			table.insert(actives, id)
		end
	end
	if #actives == 0 then
		return false
	end
	CombatService.removePlaceablesOfPlayer(player)
	info.actives = actives
	spawnPlayer(player)
	return true
end

function MatchService.returnFromTest(player: Player): boolean
	if not isTest then
		return false
	end
	if not RunService:IsStudio() then
		if not table.find(Config.AdminUserIds, player.UserId) then
			return false
		end
		return Travel.toLobby({ player }, true)
	end
	if phase ~= "ended" and phase ~= "rooms" then
		finishMatch("debugReturn")
	end
	if phase == "ended" then
		openRooms()
	end
	return phase == "rooms"
end

function MatchService.isTest(): boolean
	return isTest
end

function MatchService.guildIds(): { string }
	return table.clone(guildOrder)
end

function MatchService.spawnCFrameFor(guildId: string): CFrame?
	if not built then
		return nil
	end
	local list = if scoring.owner == guildId then built.ownerSpawns else built.startSpawns
	return list[math.random(1, #list)]
end

-- 練習試合/テスト用：象徴のHPを設定してアラートや攻略のシミュレーションを行う
function MatchService.symbolHpForTest(): number
	return symbol.hp
end

function MatchService.setSymbolHpForTest(hp: number, maxHp: number?): boolean
	if not isTest then
		return false
	end
	if maxHp and maxHp > 0 then
		symbol.max = maxHp
	end
	symbol.hp = math.clamp(hp, 0, symbol.max)
	return true
end

-- 練習試合/テスト用：象徴にダメージを与えて危機アラートや占領を検証する
function MatchService.hitSymbolForTest(player: Player, amount: number): boolean
	if not isTest then
		return false
	end
	local entity = CombatService.entityOf(player)
	if not entity then
		return false
	end
	onSymbolHit(entity, amount)
	return true
end

return MatchService
