--!strict
local Players = game:GetService("Players")
local Chat = game:GetService("TextChatService")
local Locale = require(game:GetService("ReplicatedStorage").Shared.Locale)
local Channels = {}
local started = false
local Input = game:GetService("UserInputService")
local Ui = require(script.Parent.Ui)
local Presentation = require(game:GetService("ReplicatedStorage").Shared.ChatPresentation)
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
function Channels.fit()
	local phone = Input.TouchEnabled and not Input.KeyboardEnabled and not Input.GamepadEnabled
	pcall(function()
		local window = Chat.ChatWindowConfiguration
		-- These are multipliers of Roblox's default window, not viewport fractions.
		window.WidthScale, window.HeightScale = if phone then 1 else 2, if phone then 1 else 1.3
		window.TextSize = if phone then 16 elseif Ui.isGamepad() then 26 else 22
		Chat.ChatInputBarConfiguration.TextSize = window.TextSize
		Chat.ChannelTabsConfiguration.TextSize = if phone then 16 else 22
		window.BackgroundTransparency = 0.12
	end)
end
-- 11/3：チャット欄は使わないと自動で消える。入力欄を使っている間と、そのあと少しの間を「入力中」とみなす
-- （戦場の味方一覧が、PC・ゲーム機で左側のチャット欄に重ならないよう隠すのに使う）。
Channels.FocusGraceSeconds = 4
function Channels.inputActive(chatActive: boolean, windowEnabled: boolean, windowWidth: number, sinceFocused: number): boolean
	return chatActive and windowEnabled and windowWidth > 0 and sinceFocused < Channels.FocusGraceSeconds
end
local composing = false
-- いまチャットに入力中か（Hud が参照する）
function Channels.composing(): boolean
	return composing
end
local refresh: () -> () = function() end
-- 送り先の名前と最初の送り先を付け直す
function Channels.refresh()
	refresh()
end
function Channels.start()
	if started then
		return
	end
	started = true
	require(script.Parent.ChatOverlay).start()
	Channels.fit()
	Input.LastInputTypeChanged:Connect(Channels.fit)
	pcall(function()
		-- 11/8：Robloxの新しいチャット画面（0.746）は、体験のチャンネルを「友達」の横のタブとして出す。
		-- 標準タブを止めると体験のチャットそのものが出ず、A/Bの実機で何も送れなかった。タブは止めない。
		Chat.ChannelTabsConfiguration.Enabled = true
		Chat.BubbleChatConfiguration.Enabled = true
		Chat.BubbleChatConfiguration.AdorneeName = Presentation.BubbleAdorneeName
		-- 11/8：見下ろしのカメラはキャラクターから約48離れ、標準の縮む距離（40）を超えて吹き出しが常に「…」だった。
		Chat.BubbleChatConfiguration.MinimizeDistance = Config.Communication.BubbleMinimizeDistance
		Chat.BubbleChatConfiguration.MaxDistance = Config.Communication.BubbleMaxDistance
		Chat.BubbleChatConfiguration.VerticalStudsOffset = Config.Communication.BubbleVerticalOffset
		Chat.OnBubbleAdded = function(message: TextChatMessage)
			local properties = Instance.new("BubbleChatMessageProperties")
			properties.BackgroundColor3 = Presentation.color(Presentation.kind(message.TextChannel))
			properties.TextColor3 = Color3.fromRGB(24, 32, 40)
			properties.BackgroundTransparency = 0.04
			return properties
		end
	end)
	-- 11/9 ユーザー決定（D-14）：送り先はRobloxの標準タブだけで選ぶ（ゲームのボタンは出さない）。
	-- タブは「最後に入ったチャンネルほど前」に並ぶので、サーバーが全体へ最後に入れて 全体→ギルド／全体→味方 にする（Communication.raisePublic）。
	local lastSet: Instance? = nil
	local function setTarget(channel: TextChannel)
		lastSet = channel
		Chat.ChatInputBarConfiguration.TargetTextChannel = channel
	end
	local focusedAt = -math.huge
	task.spawn(function()
		while true do
			pcall(function()
				local window, input = Chat.ChatWindowConfiguration, Chat.ChatInputBarConfiguration
				local activeOk, active = pcall(function()
					return game:GetService("StarterGui"):GetCore("ChatActive")
				end)
				local focusOk, focused = pcall(function()
					return input.IsFocused
				end)
				if focusOk and focused then
					focusedAt = os.clock()
				end
				composing = Channels.inputActive(activeOk and active == true, window.Enabled, window.AbsoluteSize.X, os.clock() - focusedAt)
			end)
			task.wait(0.2)
		end
	end)
	local function apply(channel: Instance)
		if not channel:IsA("TextChannel") or not channel.Parent then
			return
		end
		local mode = channel:GetAttribute("ChatDestination")
		if not mode and (channel.Name == "RBXGeneral" or channel.Name == "Global") then
			for _, candidate in channel.Parent:GetChildren() do
				if candidate ~= channel and candidate:GetAttribute("ChatDestination") == "public" then
					if Chat.ChatInputBarConfiguration.TargetTextChannel == channel then
						setTarget(candidate :: TextChannel)
					end
					channel:Destroy()
					return
				end
			end
		end
		local kind = if channel:GetAttribute("GuildId")
			then "guild"
			elseif mode == "team" then "team"
			elseif mode == "public" or channel.Name == "RBXGeneral" or channel.Name == "Global" then "public"
			else nil
		if kind then
			channel.Name = Locale.t("chat.channel." .. kind)
			local target = Chat.ChatInputBarConfiguration.TargetTextChannel
			local unset = not target or not target.Parent or target.Name == "RBXGeneral" or target.Name == "Global"
			-- 本人がタブで選んだ送り先（こちらが最後に設定したものと違う）は、最初の送り先に勝手に戻さない
			local chosen = not unset and target ~= lastSet
			-- 最初の送り先：戦場は味方、ロビーは全体（サーバーが ChatDefault で示す）
			if (channel:GetAttribute("ChatDefault") == true and not chosen) or (kind == "public" and unset) then
				setTarget(channel)
			end
		end
	end
	local function mount()
		local folder = Chat:FindFirstChild("TextChannels")
		if not folder then
			return
		end
		for _, channel in folder:GetChildren() do
			apply(channel)
		end
		folder.ChildAdded:Connect(function(channel)
			task.defer(apply, channel)
			channel:GetAttributeChangedSignal("ChatDestination"):Connect(function()
				apply(channel)
			end)
			channel:GetAttributeChangedSignal("ChatDefault"):Connect(function()
				apply(channel)
			end)
			channel:GetAttributeChangedSignal("GuildId"):Connect(function()
				apply(channel)
			end)
		end)
	end
	mount()
	Chat.ChildAdded:Connect(function(item)
		if item.Name == "TextChannels" then
			mount()
		end
	end)
	-- Locale may be loaded after the first replicated channels.
	local function relabel()
		local folder = Chat:FindFirstChild("TextChannels")
		if folder then
			for _, channel in folder:GetChildren() do
				apply(channel)
			end
		end
	end
	refresh = relabel
	Players.LocalPlayer:GetAttributeChangedSignal("Language"):Connect(relabel)
	require(script.Parent.ClientSettings).Changed:Connect(relabel)
end
return Channels
