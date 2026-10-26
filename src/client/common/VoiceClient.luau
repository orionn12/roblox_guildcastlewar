--!strict
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Policy = require(Shared.VoicePolicy)
local Locale = require(Shared.Locale)
local Ui = require(script.Parent.Ui)
local VoiceClient = {}
local started = false
local listener: AudioListener? = nil
local output: AudioDeviceOutput? = nil
local selfConnection: RBXScriptConnection? = nil
local player = Players.LocalPlayer
local function attach(model: Model)
	if player:GetAttribute("VoiceReady") ~= true then
		return
	end
	local body = model:WaitForChild("HumanoidRootPart", 10)
	if not body or player.Character ~= model then
		return
	end
	if listener then
		listener:Destroy()
	end
	if output then
		output:Destroy()
	end
	local ears = Instance.new("AudioListener")
	ears.Name, ears.Parent = "GuildVoiceListener", body
	listener = ears
	local speakers = Instance.new("AudioDeviceOutput")
	speakers.Name, speakers.Player, speakers.Parent = "NearVoiceOutput", player, ears
	output = speakers
	local connection = Instance.new("Wire")
	connection.SourceInstance, connection.TargetInstance, connection.Parent = ears, speakers, ears
end
local function ready()
	if selfConnection then
		selfConnection:Disconnect()
		selfConnection = nil
	end
	if player:GetAttribute("VoiceReady") ~= true then
		return
	end
	-- 公式の自己音声対策：自分のマイク→自分の空間の声だけ、ローカルで外す。
	local input = player:FindFirstChild("GuildVoiceInput")
	if input then
		local function suppress(item: Instance)
			if item:IsA("Wire") and item.Name == "GuildVoiceWire" and item.TargetInstance and item.TargetInstance:IsA("AudioEmitter") then
				item:Destroy()
			end
		end
		for _, child in input:GetDescendants() do
			suppress(child)
		end
		-- Parent変更のイベント内で同じWireを破棄するとStudioで再入警告になる。
		selfConnection = input.DescendantAdded:Connect(function(item)
			task.defer(function()
				if item.Parent then
					suppress(item)
				end
			end)
		end)
	end
	if player.Character then
		task.spawn(attach, player.Character)
	end
end
function VoiceClient.start()
	if started then
		return
	end
	started = true
	player:GetAttributeChangedSignal("VoiceReady"):Connect(ready)
	player.CharacterAdded:Connect(function(model)
		task.spawn(attach, model)
	end)
	ready()
end
function VoiceClient.buttons(parent: Instance, order: number)
	if player:GetAttribute("VoiceReady") ~= true then
		return
	end
	Ui.text(parent, Locale.t("voice.title"), { LayoutOrder = order, TextSize = 15 })
	Ui.text(parent, Locale.t("voice.note"), { LayoutOrder = order, TextSize = 12, TextWrapped = true, Size = UDim2.new(1, 0, 0, 44) })
	for i, mode in Policy.Modes do
		local key = if mode == "guild" then "VoiceGuildId" elseif mode == "alliance" then "VoiceAllianceId" else "GuildId"
		local id = player:GetAttribute(key)
		local available = mode == "near" or (id ~= nil and id ~= "")
		local button = Ui.button(parent, Locale.t("voice." .. mode) .. (if available then "" else Locale.t("voice.noGroup")), function()
			if available then
				Net.event("VoiceMode"):FireServer(mode)
			end
		end, { Name = "VoiceMode_" .. mode, LayoutOrder = order + i, BackgroundColor3 = Ui.Theme.panel2 })
		local function update()
			local current = player:GetAttribute(key)
			available = mode == "near" or (type(current) == "string" and current ~= "")
			button.Text = Locale.t("voice." .. mode) .. (if available then "" else Locale.t("voice.noGroup"))
			button.BackgroundColor3 = if player:GetAttribute("VoiceMode") == mode then Ui.Theme.accent2 else Ui.Theme.panel2
		end
		local conn = player:GetAttributeChangedSignal("VoiceMode"):Connect(update)
		local groupConnection = player:GetAttributeChangedSignal(key):Connect(update)
		button.Destroying:Connect(function()
			conn:Disconnect()
			groupConnection:Disconnect()
		end)
		update()
	end
end
return VoiceClient
