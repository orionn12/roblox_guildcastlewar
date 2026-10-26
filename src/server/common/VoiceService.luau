--!strict
-- Q-3/P-13：近距離の声と、所属限定・距離なしの声を別経路にする。
-- VoiceChatServiceのUseAudioApi=Enabled/EnableDefaultVoice=falseはPlace側で設定する。
local Players = game:GetService("Players")
local VoiceChatService = game:GetService("VoiceChatService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Policy = require(Shared.VoicePolicy)
local VoiceService = {}
type Device = {
	input: AudioDeviceInput,
	output: AudioDeviceOutput,
	emitter: AudioEmitter?,
	connections: { [number]: Wire },
	recipientKey: string?,
}
local devices: { [Player]: Device } = {}
local present: { [Player]: boolean } = {}
local started, pending = false, false
local root: Folder?
local function identity(player: Player): Policy.Member
	local mode = player:GetAttribute("VoiceMode")
	return {
		userId = player.UserId,
		mode = (if Policy.valid(mode) then mode else "near") :: Policy.Mode,
		eligible = devices[player] ~= nil,
		guild = player:GetAttribute("VoiceGuildId") :: string?,
		alliance = player:GetAttribute("VoiceAllianceId") :: string?,
		team = player:GetAttribute("GuildId") :: string?,
		zone = player:GetAttribute("LobbyZone") :: string?,
	}
end
local function wire(source: Instance, target: Instance): Wire
	local connection = Instance.new("Wire")
	connection.Name = "GuildVoiceWire"
	connection.SourceInstance, connection.TargetInstance = source, target
	-- 自分の近距離経路だけをクライアントで外せるよう、入力の子に置く。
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
		local key = table.concat(pieces, ",")
		if device.recipientKey ~= key then
			device.input.AccessType = Enum.AccessModifierType.Allow
			device.input:SetUserIdAccessList(ids)
			device.recipientKey = key
		end
	end
	for player, device in devices do
		local source = identity(player)
		local targets: { [number]: Instance } = {}
		if source.mode == "near" then
			if device.emitter and device.emitter.Parent then
				targets[0] = device.emitter
			end
		else
			for _, id in recipients[player] do
				local listener = byId[id]
				local output = if listener then devices[listener] else nil
				if output then
					targets[id] = output.output
				end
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
local function character(player: Player, model: Model)
	local body = model:WaitForChild("HumanoidRootPart", 10)
	local device = devices[player]
	if not body or not device or player.Character ~= model then
		return
	end
	if device.emitter then
		device.emitter:Destroy()
	end
	local emitter = Instance.new("AudioEmitter")
	emitter.Name = "GuildVoiceEmitter"
	emitter:SetDistanceAttenuation({ [0] = 1, [40] = 1, [100] = 0 })
	emitter.Parent = body
	device.emitter = emitter
	schedule()
end
local function join(player: Player)
	present[player] = true
	player:SetAttribute("VoiceReady", false)
	player:SetAttribute("VoiceMode", "near")
	for _, attr in { "VoiceMode", "VoiceGuildId", "VoiceAllianceId", "GuildId", "LobbyZone" } do
		player:GetAttributeChangedSignal(attr):Connect(schedule)
	end
	player.CharacterAdded:Connect(function(model)
		task.spawn(character, player, model)
	end)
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
		if player.Character then
			task.spawn(character, player, player.Character)
		end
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
function VoiceService.start()
	if started then
		return
	end
	started = true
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
		local device = devices[player]
		if device then
			device.input:Destroy()
			device.output:Destroy()
			if device.emitter then
				device.emitter:Destroy()
			end
			devices[player] = nil
		end
		schedule()
	end)
	for _, player in Players:GetPlayers() do
		join(player)
	end
end
return VoiceService
