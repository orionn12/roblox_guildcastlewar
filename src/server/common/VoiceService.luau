--!strict
-- ボイスの届く範囲（設計書4.7・11/4 ユーザー決定）。サーバーが決め、プレイヤーは切り替えられない。
--  ・戦場：同じサーバーの味方だけ
--  ・ロビー：いまいる場所の全員（大広間・旗の部屋1〜16・管理者の部屋は LobbyZone ごと。ギルド/個別ルームは部屋の全員）
--  ・大広間だけは近くの人ほど大きく聞こえる（Robloxの標準ボイスの距離の減り方）。ほかは距離に関係なく同じ音量
-- VoiceChatServiceのUseAudioApi=Enabled/EnableDefaultVoice=trueはPlace側で設定する。
-- EnableDefaultVoice=falseだと、クライアントがマイクを開かず声が送られない（11/4 実機で確認・設計書D-10）。
-- 標準ボイスが作る距離つきの声（AudioDeviceInput）は、大広間にいる間だけ大広間の人に届け、ほかでは誰にも届けない。
-- 大広間以外の声は、下の GuildVoiceInput から相手の出力へ直接つなぐ線だけで届ける。
local Players = game:GetService("Players")
local VoiceChatService = game:GetService("VoiceChatService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Policy = require(Shared.VoicePolicy)
local VoiceService = {}
type Device = {
	input: AudioDeviceInput,
	output: AudioDeviceOutput,
	connections: { [number]: Wire },
	recipientKey: string?,
}
local devices: { [Player]: Device } = {}
local present: { [Player]: boolean } = {}
local started, pending = false, false
local root: Folder?
local inLobby = false
-- 標準ボイスの入力（距離つき）と、その届け先。大広間にいる間だけ相手が入る
local defaults: { [Player]: { AudioDeviceInput } } = {}
local defaultAccess: { [Player]: { number } } = {}
local function applyDefault(player: Player)
	local list: { AudioDeviceInput } = defaults[player] or {}
	for _, default in list do
		if default.Parent then
			if default.AccessType ~= Enum.AccessModifierType.Allow then
				default.AccessType = Enum.AccessModifierType.Allow
			end
			default:SetUserIdAccessList(defaultAccess[player] or {})
		end
	end
end
-- 声が届く組。同じ値の人どうしだけが話せる。分からないとき（nil）は誰にもつながない。
local function groupOf(player: Player): string?
	if not inLobby then
		return require(script.Parent.Communication).allyId(player)
	end
	local lobby = workspace:FindFirstChild("Lobby")
	if lobby and lobby:GetAttribute("RoomKind") then
		return "room:" .. game.JobId -- ギルド/個別ルームは部屋の全員
	end
	local zone = player:GetAttribute("LobbyZone")
	return if type(zone) == "string" and zone ~= "" then "zone:" .. zone else nil
end
local function identity(player: Player): Policy.Member
	return {
		userId = player.UserId,
		mode = "team",
		eligible = devices[player] ~= nil,
		guild = player:GetAttribute("VoiceGuildId") :: string?,
		alliance = player:GetAttribute("VoiceAllianceId") :: string?,
		team = groupOf(player),
		zone = player:GetAttribute("LobbyZone") :: string?,
	}
end
local function wire(source: Instance, target: Instance): Wire
	local connection = Instance.new("Wire")
	connection.Name = "GuildVoiceWire"
	connection.SourceInstance, connection.TargetInstance = source, target
	-- Each microphone owns only its direct allied output connections.
	connection.Parent = source
	return connection
end
function VoiceService.refresh()
	if not root then
		return
	end
	local members: { Policy.Member } = {}
	local byId: { [number]: Player } = {}
	local recipients: { [Player]: { number } } = {}
	for _, player in Players:GetPlayers() do
		table.insert(members, identity(player))
		byId[player.UserId] = player
	end
	-- 最初にアクセスを更新し、所属を失った人への音声を止める。
	for player, device in devices do
		local ids = Policy.recipients(identity(player), members)
		table.sort(ids)
		recipients[player] = ids
		local pieces: { string } = {}
		for _, id in ids do
			table.insert(pieces, tostring(id))
		end
		-- 大広間は標準ボイス（距離つき）で届け、直接の線は使わない
		local near = groupOf(player) == "zone:hall"
		local key = (if near then "near:" else "") .. table.concat(pieces, ",")
		if device.recipientKey ~= key then
			-- Robloxのクライアントは、話す本人が自分の許可リストに入っているときだけマイクの録音を始める
			-- （11/4 実機A/Bで確認・設計書D-10）。聞ける味方が1人以上いるときだけ本人を加える。
			-- 本人の出力への線は引かないので、自分の声は自分に聞こえない。
			local access = table.clone(ids)
			if #ids > 0 then
				table.insert(access, player.UserId)
			end
			device.input.AccessType = Enum.AccessModifierType.Allow
			device.input:SetUserIdAccessList(if near then {} else access)
			defaultAccess[player] = if near then access else {}
			applyDefault(player)
			device.recipientKey = key
		end
	end
	for player, device in devices do
		local targets: { [number]: Instance } = {}
		local direct = string.sub(device.recipientKey or "", 1, 5) ~= "near:"
		local targetIds: { number } = if direct then recipients[player] else {}
		for _, id in targetIds do
			local listener = byId[id]
			local output = if listener then devices[listener] else nil
			if output then
				targets[id] = output.output
			end
		end
		-- Retain unchanged routes: one setting change must not recreate all 2450 wires.
		for id, connection in device.connections do
			if not connection.Parent or connection.TargetInstance ~= targets[id] then
				connection:Destroy()
				device.connections[id] = nil
			end
		end
		for id, target in targets do
			if not device.connections[id] then
				device.connections[id] = wire(device.input, target)
			end
		end
	end
end
local function schedule()
	if pending then
		return
	end
	pending = true
	task.defer(function()
		pending = false
		VoiceService.refresh()
	end)
end
-- 標準ボイスが作る AudioDeviceInput（距離つきの声）は、大広間にいる間だけ大広間の人に届ける。
-- それ以外では届け先を空にして誰にも届けない（消すとクライアントが録音しない恐れがあるので残す）。
local function trackDefault(player: Player, child: Instance)
	if not child:IsA("AudioDeviceInput") or child.Name == "GuildVoiceInput" then
		return
	end
	local default = child :: AudioDeviceInput
	defaults[player] = defaults[player] or {}
	table.insert(defaults[player], default)
	applyDefault(player)
	default:GetPropertyChangedSignal("AccessType"):Connect(function()
		applyDefault(player)
	end)
end
local function join(player: Player)
	present[player] = true
	if typeof(player) == "Instance" then -- 模擬検査の仮のプレイヤー（表）には子がない
		for _, child in player:GetChildren() do
			trackDefault(player, child)
		end
		player.ChildAdded:Connect(function(child)
			trackDefault(player, child)
		end)
	end
	player:SetAttribute("VoiceReady", false)
	player:SetAttribute("VoiceMode", "team")
	for _, attr in { "VoiceMode", "VoiceGuildId", "VoiceAllianceId", "GuildId", "LobbyZone", "VoiceAllyId", "AllyChatId" } do
		player:GetAttributeChangedSignal(attr):Connect(schedule)
	end
	task.spawn(function()
		local ok, eligible = false, false
		player:SetAttribute("VoiceConnectionState", "checking")
		for attempt = 1, 3 do
			if not present[player] or not player.Parent then
				return
			end
			ok, eligible = pcall(function()
				return VoiceChatService:IsVoiceEnabledForUserIdAsync(player.UserId)
			end)
			if ok then
				break -- 資格なしの正常な結果を再試行して覆さない。
			end
			if attempt < 3 then
				task.wait(attempt * 2)
			end
		end
		if not ok or not eligible or not player.Parent or not present[player] or not root then
			if player.Parent and present[player] then
				player:SetAttribute("VoiceConnectionState", if ok then "notEligible" else "eligibilityCheckFailed")
			end
			return
		end
		local input = Instance.new("AudioDeviceInput")
		input.Name = "GuildVoiceInput"
		input.Player = player
		input.AccessType = Enum.AccessModifierType.Allow
		input:SetUserIdAccessList({})
		input.Parent = player
		local output = Instance.new("AudioDeviceOutput")
		output.Name = "VoiceOutput_" .. player.UserId
		output.Player, output.Parent = player, root
		devices[player] = { input = input, output = output, connections = {} }
		player:SetAttribute("VoiceReady", true)
		player:SetAttribute("VoiceConnectionState", "ready")
		schedule()
	end)
end
function VoiceService.select(player: Player, mode: any): boolean
	if not Policy.valid(mode) or not Policy.available(identity(player), mode :: Policy.Mode) then
		return false
	end
	player:SetAttribute("VoiceMode", mode)
	VoiceService.refresh()
	return true
end
-- lobby=true：ロビーのプレイス（声の届く範囲を「いまいる場所の全員」にする）
function VoiceService.start(lobby: boolean?)
	if started then
		return
	end
	started = true
	inLobby = lobby == true
	local folder = Instance.new("Folder")
	folder.Name, folder.Parent = "GuildVoiceRoutes", workspace
	root = folder
	local limit = Net.rateLimiter(1, 3)
	Net.event("VoiceMode").OnServerEvent:Connect(function(player: Player, mode: any)
		if limit(player) and not VoiceService.select(player, mode) then
			Net.event("Notify"):FireClient(player, { key = "voice.unavailable" }, "info")
		end
	end)
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(function(player)
		present[player] = nil
		defaults[player], defaultAccess[player] = nil, nil
		local device = devices[player]
		if device then
			device.input:Destroy()
			device.output:Destroy()
			devices[player] = nil
		end
		schedule()
	end)
	for _, player in Players:GetPlayers() do
		join(player)
	end
end
return VoiceService
