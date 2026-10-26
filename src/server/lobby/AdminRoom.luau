--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Layout = require(Shared.AdminLayout)
local Net = require(Shared.Net)
local Policy = require(Shared.ChatPolicy)
local Room = {}
Room.FastWalkSpeed = Layout.FastWalkSpeed
local started = false
function Room.allowed(player: Player): boolean
	return table.find(Config.AdminUserIds, player.UserId) ~= nil
end
function Room.start()
	if started then
		return
	end
	started = true
	-- Geometry and labels are created on the authorized client only.
	local floor = Instance.new("Part")
	floor.Name, floor.Anchored, floor.Transparency = "AdminCollisionFloor", true, 1
	floor.Size, floor.CFrame = Vector3.new(Layout.Size.X, 2, Layout.Size.Z), CFrame.new(Layout.Center - Vector3.new(0, 1, 0))
	floor.Parent = workspace
	local function move(player: Player, destination: Vector3)
		local character = player.Character
		if character then
			character:SetAttribute("AdminRoomHidden", Layout.contains(destination))
			require(script.Parent.Parent.Common.CombatService).graceMovement(character, 2)
			character:PivotTo(CFrame.new(destination))
		end
	end
	-- 管理者の部屋へ通すのは、最初に接続したときと、テストの試合から戻ったときだけ（2026-10-20 会社）。
	-- ふつうの試合から戻ったときは、ほかの人と同じくギルドごとの部屋へ（PostMatchLobby が置く）
	local function joined(player: Player)
		if not Room.allowed(player) then
			return
		end
		local fromBattle, fromTest, fromLobby = false, false, false
		pcall(function()
			local join = player:GetJoinData()
			fromBattle = join.SourcePlaceId ~= nil and join.SourcePlaceId == Config.BattlePlaceId
			fromLobby = join.SourcePlaceId == Config.LobbyPlaceId
			local data = join.TeleportData
			fromTest = type(data) == "table" and (data :: any).fromTest == true
		end)
		local pending = (not fromBattle and not fromLobby and game.PrivateServerId == "") or fromTest
		local function spawn(character: Model)
			if not pending then
				return
			end
			task.delay(0.4, function()
				if pending and player.Character == character and not player:GetAttribute("StudioBattle") then
					pending = false
					move(player, Layout.Spawn)
				end
			end)
		end
		player.CharacterAdded:Connect(spawn)
		if player.Character then
			spawn(player.Character)
		end
		-- Studio の試し撃ち（同じ場所の中のテストの試合）から戻ったときも管理者の部屋へ
		player:GetAttributeChangedSignal("StudioBattle"):Connect(function()
			if not player:GetAttribute("StudioBattle") then
				pending = true
				if player.Character then
					spawn(player.Character)
				end
			end
		end)
	end
	Players.PlayerAdded:Connect(joined)
	for _, player in Players:GetPlayers() do
		joined(player)
	end
	local limit = Net.rateLimiter(2, 3)
	Net.func("AdminRoom").OnServerInvoke = function(player: Player, action: any, mode: any, zone: any)
		if not Room.allowed(player) or not limit(player) or player:GetAttribute("StudioBattle") then
			return false
		end
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			return false
		end
		local inside = Layout.contains(root.Position)
		local lobby = workspace:FindFirstChild("Lobby")
		local kind = if lobby then lobby:GetAttribute("RoomKind") else nil
		local door = Layout.doorFor(kind)
		if action == "enter" and not kind and (root.Position - door).Magnitude < 20 then
			move(player, Layout.Spawn)
			return true
		elseif action == "exit" and inside then
			move(player, door + Vector3.new(0, 0, if kind then -6 else 8))
			return true
		elseif action == "showcase" and inside and typeof(mode) == "string" then
			for index, item in require(Shared.ShowcaseCatalog).list do
				if item.id == mode then
					move(player, Layout.showcasePosition(index) + Vector3.new(0, 4, 18))
					return true
				end
			end
			return false
		elseif action == "chat" and inside then
			if typeof(mode) ~= "string" or not table.find({ "near", "guild", "alliance", "team" }, mode) then
				return false
			end
			if typeof(zone) ~= "string" or (zone ~= "hall" and not string.match(zone, "^room%d+$")) then
				return false
			end
			return Policy.preview(mode, zone)
		elseif action == "skill" and inside and typeof(mode) == "string" then
			if not require(Shared.Data.Weapons).byId[mode] then
				return false
			end
			local weapon = require(Shared.Data.Weapons).byId[mode]
			local distance = if weapon.kind == "ground" then weapon.range * 0.6 elseif weapon.kind == "melee" then math.clamp(weapon.range * 0.6, 4, 8) else 18
			move(player, Layout.Practice + Vector3.new(0, 4, 9 - distance))
			return require(script.Parent.LobbyPractice).setTestSkill(player, mode)
		end
		return false
	end
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < 0.25 then
			return
		end
		elapsed = 0
		for _, player in Players:GetPlayers() do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") and not Room.allowed(player) and Layout.contains(root.Position) then
				local lobby = workspace:FindFirstChild("Lobby")
				move(player, if lobby and lobby:GetAttribute("RoomKind") then Vector3.new(0, 4, 12) else Vector3.new(0, 4, 40))
			elseif root and root:IsA("BasePart") and Room.allowed(player) then
				local inside = Layout.contains(root.Position) and not player:GetAttribute("StudioBattle")
				local character = root.Parent :: Model
				character:SetAttribute("AdminRoomHidden", inside)
				-- 管理者の部屋の中は運営だけ速く移動できる（巨大化したため。2026-10-20 会社）
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					if inside and not character:GetAttribute("AdminFast") then
						character:SetAttribute("AdminFast", humanoid.WalkSpeed)
						humanoid.WalkSpeed = Room.FastWalkSpeed
					elseif inside and not character:GetAttribute("Combatant") then
						humanoid.WalkSpeed = Room.FastWalkSpeed
					elseif not inside and character:GetAttribute("AdminFast") then
						humanoid.WalkSpeed = tonumber(character:GetAttribute("AdminFast")) or 16
						character:SetAttribute("AdminFast", nil)
					end
				end
			end
		end
	end)
end
return Room
