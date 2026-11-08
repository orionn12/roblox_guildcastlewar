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
-- 11/3：チャット欄は使わないと自動で消えるが、送り先ボタンだけが画面の真ん中に残っていた（実機2人で確認）。
-- 入力欄を使っている間と、そのあと少しの間（ボタンを押すと入力欄の選択が外れるため）だけ出す。
Channels.FocusGraceSeconds = 4
-- 自分が入っているチャンネルか（11/4：ギルドに入っていない人にもギルドのボタンが出ていた。実機Bで確認）
function Channels.joined(channel: Instance): boolean
	if not channel:IsA("TextChannel") then
		return false
	end
	local me = Players.LocalPlayer
	for _, source in channel:GetChildren() do
		if source:IsA("TextSource") and me and source.UserId == me.UserId then
			return true
		end
	end
	return false
end
function Channels.rowVisible(chatActive: boolean, windowEnabled: boolean, windowWidth: number, sinceFocused: number): boolean
	return chatActive and windowEnabled and windowWidth > 0 and sinceFocused < Channels.FocusGraceSeconds
end
function Channels.start()
	if started then
		return
	end
	started = true
	Channels.fit()
	Input.LastInputTypeChanged:Connect(Channels.fit)
	pcall(function()
		-- 標準タブには並び順の公開APIがないため、同じTextChannelを選ぶ専用のボタンも出す（戦場・ロビーとも2つ）。
		-- 11/8：Robloxの新しいチャット画面（0.746）は、体験のチャンネルを「友達」の横のタブとして出す。
		-- 標準タブを止めると体験のチャットそのものが出ず、A/Bの実機で何も送れなかった。タブは止めない。
		Chat.ChannelTabsConfiguration.Enabled = true
		Chat.BubbleChatConfiguration.Enabled = true
		-- 11/8：見下ろしのカメラはキャラクターから約48離れ、標準の縮む距離（40）を超えて吹き出しが常に「…」だった。
		Chat.BubbleChatConfiguration.MinimizeDistance = Config.Communication.BubbleMinimizeDistance
		Chat.BubbleChatConfiguration.MaxDistance = Config.Communication.BubbleMaxDistance
		Chat.OnBubbleAdded = function(message: TextChatMessage)
			local properties = Instance.new("BubbleChatMessageProperties")
			properties.BackgroundColor3 = Presentation.color(Presentation.kind(message.TextChannel))
			properties.TextColor3 = Color3.fromRGB(24, 32, 40)
			properties.BackgroundTransparency = 0.04
			return properties
		end
	end)
	-- 11/3：ロビーの窓（LobbyUi＝5）の暗幕より下に置き、職業選びなどの窓の上に重ならないようにする（実機2人で確認）。
	local selector = Ui.screen("ChatDestinationUi", 4)
	selector.IgnoreGuiInset = true
	local row = Ui.frame(selector, { Name = "Destinations", Visible = false, BackgroundTransparency = 1, Size = UDim2.fromOffset(270, 32) })
	local buttons = {}
	local focusedAt = -math.huge
	local chosen = false -- 本人がボタンで送り先を選んだら、最初の送り先に戻さない
	for index, mode in Presentation.Order do
		local button = Ui.button(row, Locale.t("chat.channel." .. mode), function()
			focusedAt = os.clock()
			chosen = true
			local folder = Chat:FindFirstChild("TextChannels")
			if folder then
				for _, channel in folder:GetChildren() do
					if Channels.joined(channel) and Presentation.kind(channel) == mode then
						Chat.ChatInputBarConfiguration.TargetTextChannel = channel
						return
					end
				end
			end
		end, {
			Name = "ChatTab_" .. mode,
			Position = UDim2.fromScale((index - 1) / 3, 0),
			Size = UDim2.new(1 / 3, -3, 1, 0),
			TextSize = if Ui.isTouch() then 16 else 20,
		})
		buttons[mode] = button
	end
	task.spawn(function()
		while selector.Parent do
			pcall(function()
				local window, input = Chat.ChatWindowConfiguration, Chat.ChatInputBarConfiguration
				local size, position = window.AbsoluteSize, input.AbsolutePosition
				local activeOk, active = pcall(function()
					return game:GetService("StarterGui"):GetCore("ChatActive")
				end)
				local focusOk, focused = pcall(function()
					return input.IsFocused
				end)
				if focusOk and focused then
					focusedAt = os.clock()
				end
				row.Visible = Channels.rowVisible(activeOk and active == true, window.Enabled, size.X, os.clock() - focusedAt)
				-- Core chat positions include a different inset origin from our ScreenGui.
				local origin = selector.AbsolutePosition
				row.Position = UDim2.fromOffset(position.X - origin.X, position.Y + input.AbsoluteSize.Y + 4 - origin.Y)
				row.Size = UDim2.fromOffset(math.max(210, size.X), if Ui.isTouch() then 30 else 36)
			end)
			-- ボタンの並びは窓の位置と分けて更新する（位置が取れないときも出し分けは保つ）
			pcall(function()
				local input = Chat.ChatInputBarConfiguration
				local folder = Chat:FindFirstChild("TextChannels")
				-- 11/4：戦場は全体・味方、ロビーは全体・ギルド。ある送り先のボタンだけを並べる
				local shown: { string } = {}
				for _, mode in Presentation.Order do
					local available = false
					if folder then
						for _, channel in folder:GetChildren() do
							available = available or (Channels.joined(channel) and Presentation.kind(channel) == mode)
						end
					end
					if available then
						table.insert(shown, mode)
					end
				end
				for mode, button in buttons do
					local index = table.find(shown, mode)
					button.Visible = index ~= nil
					if index then
						button.Position = UDim2.fromScale((index - 1) / #shown, 0)
						button.Size = UDim2.new(1 / #shown, -3, 1, 0)
					end
					button.Active, button.Selectable = index ~= nil, index ~= nil
					button.TextTransparency = 0
					button.BackgroundColor3 = Presentation.color(mode)
					button.TextColor3 = Color3.fromRGB(24, 32, 40)
					button.BackgroundTransparency = if Presentation.kind(input.TargetTextChannel) == mode then 0 else 0.4
					button.Text = Locale.t("chat.channel." .. mode)
				end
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
						Chat.ChatInputBarConfiguration.TargetTextChannel = candidate :: TextChannel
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
			-- 最初の送り先：戦場は味方、ロビーは全体（サーバーが ChatDefault で示す）
			if (channel:GetAttribute("ChatDefault") == true and not chosen) or (kind == "public" and unset) then
				Chat.ChatInputBarConfiguration.TargetTextChannel = channel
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
	Players.LocalPlayer:GetAttributeChangedSignal("Language"):Connect(relabel)
	require(script.Parent.ClientSettings).Changed:Connect(relabel)
end
return Channels
