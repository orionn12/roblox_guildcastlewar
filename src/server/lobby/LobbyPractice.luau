--!strict
-- ロビーのかかし（技の試し撃ち場）。設計書 4.8：待ち時間の過ごし方と技の練習を兼ねる。
-- ・大広間の南の専用練習室に入ると、戦場と同じ技ボタンが使える（今の職業と装備で）
-- ・かかしは動かない的。倒されてもすぐに起き上がる。プレイヤー同士には当たらない
-- ・練習場を出ると元に戻る

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Loadout = require(Shared.Loadout)
local Jobs = require(Shared.Data.Jobs)
local WorldText = require(Shared.WorldText)
local AdminLayout = require(Shared.AdminLayout)
local Config = require(Shared.Config)
local Settings = require(Shared.Settings)

local Common = game:GetService("ServerScriptService"):WaitForChild("Common")
local CombatService = require(Common.CombatService)
local PlayerStore = require(Common.PlayerStore)

local LobbyPractice = {}
local running = false
local generation = 0
local removingBound = false
local settingsBound = false

local PEN_CENTER = require(Shared.LobbyLayout).PracticeCenter
local PEN_SIZE = Vector2.new(60, 34) -- x, z
local DUMMY_HP = 1500
local PLAYER_GUILD = "LOBBY"
local DUMMY_GUILD = "DUMMY"

local inside: { [Player]: Model } = {}
local buttonOrders: { [Player]: string } = {}

local function orderKey(data: PlayerStore.Data): string
	return table.concat(Settings.sanitize(data.settings).buttonOrder, ",")
end

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function inPen(pos: Vector3, admin: boolean?): boolean
	local center = if admin and AdminLayout.contains(pos) then AdminLayout.Practice else PEN_CENTER
	return math.abs(pos.X - center.X) <= PEN_SIZE.X / 2 and math.abs(pos.Z - center.Z) <= PEN_SIZE.Y / 2
end

local function buildPen(root: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Practice"
	folder.Parent = root
	part(
		folder,
		"Floor",
		Vector3.new(PEN_SIZE.X, 0.2, PEN_SIZE.Y),
		CFrame.new(PEN_CENTER + Vector3.new(0, 0.15, 0)),
		Color3.fromRGB(170, 140, 100),
		Enum.Material.Sand
	)
	-- 低い柵（入口は北側の中央）
	local hx, hz = PEN_SIZE.X / 2, PEN_SIZE.Y / 2
	local fence = Color3.fromRGB(120, 85, 50)
	part(folder, "Fence", Vector3.new(PEN_SIZE.X, 2.5, 0.6), CFrame.new(PEN_CENTER + Vector3.new(0, 1.25, hz)), fence, Enum.Material.Wood)
	part(folder, "Fence", Vector3.new(0.6, 2.5, PEN_SIZE.Y), CFrame.new(PEN_CENTER + Vector3.new(-hx, 1.25, 0)), fence, Enum.Material.Wood)
	part(folder, "Fence", Vector3.new(0.6, 2.5, PEN_SIZE.Y), CFrame.new(PEN_CENTER + Vector3.new(hx, 1.25, 0)), fence, Enum.Material.Wood)
	for _, side in { -1, 1 } do
		local w = hx - 6
		part(folder, "Fence", Vector3.new(w, 2.5, 0.6), CFrame.new(PEN_CENTER + Vector3.new(side * (6 + w / 2), 1.25, -hz)), fence, Enum.Material.Wood)
	end
	return folder
end

local function spawnDummy(folder: Instance, pos: Vector3)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("[Practice] かかしを作れませんでした:", model)
		return
	end
	local m = model :: Model
	m.Name = "Scarecrow"
	local _, bounds = m:GetBoundingBox()
	local pivotOffset = m:GetPivot().Position.Y - select(1, m:GetBoundingBox()).Position.Y
	local stand = pos + Vector3.new(0, bounds.Y / 2 + pivotOffset + 0.3, 0)
	m:PivotTo(CFrame.lookAt(stand, stand + Vector3.new(0, 0, -10)))
	m.Parent = folder
	local root = m:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.Anchored = true -- 動かない的
	end
	-- R15の組み立て・体格補正が完了した後にも接地を補正する。
	task.delay(0.3, function()
		if m.Parent then
			local cf, size = m:GetBoundingBox()
			local delta = pos.Y + 0.3 - (cf.Position.Y - size.Y / 2)
			m:PivotTo(m:GetPivot() + Vector3.new(0, delta, 0))
			CombatService.graceMovement(m, 1)
		end
	end)
	local e = CombatService.register(m, { player = nil, name = "Scarecrow", guildId = DUMMY_GUILD, actives = {}, passives = {}, noProtection = true })
	e.humanoid.MaxHealth = DUMMY_HP
	e.humanoid.Health = DUMMY_HP
	e.humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	e.humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOn

	-- かかし頭上の看板・DPSメーター
	local head = (m:FindFirstChild("Head") or root) :: BasePart?
	if head then
		local bb = Instance.new("BillboardGui")
		bb.Name = "PracticeGui"
		-- Keep adjacent dummy labels apart at the PC client's minimum width.
		bb.Size = UDim2.new(0, 120, 0, 24)
		bb.StudsOffset = Vector3.new(0, 4.0, 0)
		bb.AlwaysOnTop = true
		bb.MaxDistance = 60
		bb.Parent = head

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(24, 20, 28)
		bg.BackgroundTransparency = 0.25
		bg.Parent = bb
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = bg
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(255, 210, 120)
		stroke.Thickness = 1.2
		stroke.Transparency = 0.3
		stroke.Parent = bg

		local titleLabel = Instance.new("TextLabel")
		titleLabel.Name = "DummyName"
		titleLabel.Size = UDim2.new(1, -8, 0, 20)
		titleLabel.Position = UDim2.fromOffset(4, 2)
		titleLabel.BackgroundTransparency = 1
		titleLabel.Font = Enum.Font.GothamBold
		titleLabel.TextSize = 13
		titleLabel.TextColor3 = Color3.fromRGB(255, 230, 150)
		titleLabel.TextStrokeTransparency = 0.4
		titleLabel.Parent = bg
		WorldText.set(titleLabel, "practice.dummyName")
	end
end

local function getActiveLoadout(data: PlayerStore.Data): (string, Loadout.JobLoadout)
	local set = if data.equipmentSets then data.equipmentSets[data.activeSet] else nil
	local jobId = if set and Jobs.byId[set.job] then set.job elseif Jobs.byId[data.job] then data.job else Jobs.starterJob
	local rawLoadout = if set and set.job == jobId then set.loadout else data.loadouts[jobId]
	local lo = Loadout.autoFill(jobId, rawLoadout, data.items)
	return jobId, { actives = Settings.ordered(lo.actives, Settings.sanitize(data.settings).buttonOrder), passives = lo.passives }
end

local function enter(player: Player, character: Model)
	local data = PlayerStore.get(player)
	if not data then
		return
	end
	local _jobId, lo = getActiveLoadout(data)
	inside[player] = character
	buttonOrders[player] = orderKey(data)
	CombatService.register(character, {
		player = player,
		name = player.DisplayName,
		guildId = PLAYER_GUILD,
		actives = lo.actives,
		passives = lo.passives,
		noProtection = true,
	})
	player:SetAttribute("InPractice", true)
end

-- 練習場内にいるプレイヤーの職業・装備セットを即座に更新する（ロビーでセットや装備を変更した際）
local function refresh(player: Player)
	local character = inside[player]
	if not character then
		return
	end
	local e = CombatService.entityOf(player)
	if not e then
		return
	end
	local data = PlayerStore.get(player)
	if not data then
		return
	end
	local _jobId, lo = getActiveLoadout(data)
	buttonOrders[player] = orderKey(data)
	CombatService.updateLoadout(e, lo.actives, lo.passives)
end

local function leave(player: Player)
	local character = inside[player]
	inside[player] = nil
	buttonOrders[player] = nil
	if character then
		CombatService.unregister(character)
	end
	player:SetAttribute("InPractice", nil)
end

function LobbyPractice.start(root: Instance)
	if running then
		return
	end
	generation += 1
	local thisGeneration = generation
	running = true
	local adminOnly = root:GetAttribute("RoomKind") ~= nil
	local folder: Folder
	if adminOnly then
		folder = Instance.new("Folder")
		folder.Name, folder.Parent = "Practice", root
	else
		folder = buildPen(root)
	end
	CombatService.start({
		canFight = function()
			return true
		end,
		symbolAttackable = function()
			return false
		end,
		symbolPosition = function()
			return nil
		end,
		onSymbolHit = function() end,
		onDeath = function(victim)
			-- かかしはすぐに起き上がる（作り直す）
			if victim.player == nil and victim.guildId == DUMMY_GUILD then
				local pos = victim.root.Position - Vector3.new(0, 3, 0)
				task.delay(1.5, function()
					if not running or generation ~= thisGeneration or not folder.Parent then
						return
					end
					victim.model:Destroy()
					spawnDummy(folder, pos)
				end)
			end
		end,
		guildIndex = function(guildId: string)
			return if guildId == DUMMY_GUILD then 2 else 1
		end,
	})
	for i = -1, 1 do
		if not adminOnly then
			spawnDummy(folder, PEN_CENTER + Vector3.new(i * 14, 0, 9))
		end
		spawnDummy(folder, AdminLayout.Practice + Vector3.new(i * 14, 0, 9))
	end
	if not removingBound then
		removingBound = true
		Players.PlayerRemoving:Connect(function(p)
			inside[p] = nil
			buttonOrders[p] = nil
		end)
	end
	if not settingsBound then
		settingsBound = true
		PlayerStore.Changed:Connect(function(player: Player, data: PlayerStore.Data)
			-- Volume, currency and other profile changes must not interrupt practice.
			if inside[player] and buttonOrders[player] ~= orderKey(data) then
				refresh(player)
			end
		end)
	end
	task.spawn(function()
		while running and generation == thisGeneration do
			task.wait(0.4)
			if not running or generation ~= thisGeneration then
				break
			end
			for _, p in Players:GetPlayers() do
				local c = p.Character
				local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
				local h = c and c:FindFirstChildOfClass("Humanoid")
				local admin = table.find(Config.AdminUserIds, p.UserId) ~= nil
				local isIn = r ~= nil
					and h ~= nil
					and h.Health > 0
					and inPen(r.Position, admin)
					and (not adminOnly or (admin and AdminLayout.contains(r.Position)))
				if isIn and inside[p] ~= c then
					if inside[p] then
						leave(p)
					end
					enter(p, c :: Model)
				elseif not isIn and inside[p] then
					leave(p)
				end
			end
		end
	end)
end

LobbyPractice.inPen = inPen
function LobbyPractice.stop()
	generation += 1
	running = false
	for p in table.clone(inside) do
		leave(p)
	end
	local folder = workspace:FindFirstChild("Lobby")
	local pen = folder and folder:FindFirstChild("Practice")
	if pen then
		for _, model in pen:GetChildren() do
			if model:IsA("Model") then
				CombatService.unregister(model)
			end
		end
	end
end
LobbyPractice.refresh = refresh
function LobbyPractice.setTestSkill(player: Player, id: string): boolean
	if not table.find(Config.AdminUserIds, player.UserId) or not require(Shared.Data.Weapons).byId[id] then
		return false
	end
	local character = player.Character
	if not character then
		return false
	end
	if not running then
		local root = workspace:FindFirstChild("Lobby")
		if not root then
			return false
		end
		LobbyPractice.start(root)
	end
	if not inside[player] then
		enter(player, character)
	end
	local entity = CombatService.entityOf(player)
	if not entity then
		return false
	end
	-- 運営専用の試し撃ち台では前に試した技のCTを引き継がない。
	-- 通常の装備変更はCombatService.updateLoadoutの制限を維持する。
	if entity.skillClock then
		entity.skillClock.ready[id] = workspace:GetServerTimeNow()
		entity.skillClock.tornado = 0
	end
	entity.gcdUntil = 0
	CombatService.updateLoadout(entity, { id, "", "", "" }, {})
	return true
end

return LobbyPractice
