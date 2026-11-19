--!strict
local Players = game:GetService("Players")
local Rep = game:GetService("ReplicatedStorage")
local Social = game:GetService("SocialService")
local Net = require(Rep.Shared.Net)
local Locale = require(Rep.Shared.Locale)
local Ui = require(script.Parent.Ui)
local Invite = {}
local allowed, started = false, false
function Invite.isAvailable(): boolean
	return allowed
end
function Invite.open()
	if not allowed then
		return
	end
	local ok = pcall(function()
		local prepared = Net.func("FriendInvite"):InvokeServer("preparePrompt")
		if not prepared.ok then
			error("Invite preparation unavailable")
		end
		local options = Instance.new("ExperienceInviteOptions")
		options.LaunchData = prepared.launchData
		Social:PromptGameInvite(Players.LocalPlayer, options)
		options:Destroy()
		task.spawn(function()
			pcall(function()
				Net.func("FriendInvite"):InvokeServer("promptOpened")
			end)
		end)
	end)
	if not ok then
		Ui.toast("friend.unavailable", "error")
	end
end
function Invite.start()
	if started then
		return
	end
	started = true
	-- 10/31：ロビーの窓（LobbyUi 5 の暗幕）より下に置き、職業選びなどの窓の上に重ならないようにする。
	local gui = Ui.screen("FriendInviteUi", 4)
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	-- 2026-10-28 会社 #345：白い四角（✉ の字がない）で悪い位置だった。
	-- 図形で描いたフレンドのマークを付け、右上の操作ガイド（❓）のすぐ下・ミニマップ（右上150幅）の左に置く。
	local icon = Ui.button(gui, "", Invite.open, {
		Name = "InviteFriends",
		AnchorPoint = Vector2.new(1, 0),
		Position = require(script.Parent.BattleHudLayout).invitePosition(),
		Size = UDim2.fromOffset(if Ui.isGamepad() then 168 else 132, if Ui.isGamepad() then 44 else 36),
		Visible = false,
	})
	local layout = require(script.Parent.BattleHudLayout)
	local function place()
		local position = layout.invitePosition()
		local lobby = workspace:FindFirstChild("Lobby") and not Players.LocalPlayer:GetAttribute("StudioBattle")
		local y = if lobby and not layout.isConsole() then layout.lobbyInviteY(gui) else nil
		if y then
			-- 11/18ユーザー指示：ロビーの招待は上のバーの右横まで上げる。
			icon.AnchorPoint = Vector2.new(1, 0.5)
			icon.Position = UDim2.new(position.X.Scale, position.X.Offset, 0, y)
		else
			icon.AnchorPoint = Vector2.new(1, 0)
			icon.Position = position
		end
		icon.Size = UDim2.fromOffset(if Ui.isGamepad() then 168 else 132, if Ui.isGamepad() then 44 else 36)
	end
	layout.Changed:Connect(place)
	game:GetService("UserInputService").LastInputTypeChanged:Connect(place)
	-- 画面の大きさや上のバーの位置が変わったときも合わせ直す。
	task.spawn(function()
		while gui.Parent do
			place()
			task.wait(0.5)
		end
	end)
	local mark = Instance.new("Frame")
	mark.Name = "FriendMark"
	mark.BackgroundTransparency = 1
	mark.AnchorPoint = Vector2.new(0, 0.5)
	mark.Position = UDim2.new(0, 8, 0.5, 0)
	mark.Size = UDim2.fromScale(0.8, 0.8)
	mark.SizeConstraint = Enum.SizeConstraint.RelativeYY
	mark.Parent = icon
	local function shape(name: string, x: number, y: number, w: number, h: number, round: number, color: Color3)
		local f = Instance.new("Frame")
		f.Name = name
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.BorderSizePixel = 0
		f.Position = UDim2.fromScale(x, y)
		f.Size = UDim2.fromScale(w, h)
		f.BackgroundColor3 = color
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(round, 0)
		c.Parent = f
		f.Parent = mark
		return f
	end
	local light, dim = Color3.fromRGB(255, 236, 190), Color3.fromRGB(200, 178, 135)
	-- 後ろの友達・前の自分（頭と肩）と、右上の「＋」
	shape("FriendHeadBack", 0.62, 0.3, 0.26, 0.26, 0.5, dim)
	shape("FriendBodyBack", 0.62, 0.72, 0.46, 0.34, 0.45, dim)
	shape("FriendHead", 0.36, 0.38, 0.3, 0.3, 0.5, light)
	shape("FriendBody", 0.36, 0.84, 0.54, 0.36, 0.45, light)
	shape("FriendPlusH", 0.9, 0.16, 0.3, 0.09, 0.3, Color3.fromRGB(120, 230, 140))
	shape("FriendPlusV", 0.9, 0.16, 0.09, 0.3, 0.3, Color3.fromRGB(120, 230, 140))
	local label = Ui.text(icon, Locale.t("friend.invite"), {
		Name = "InviteLabel",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.new(0.62, 0, 0.7, 0),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	label.ZIndex = icon.ZIndex + 1
	-- 設定で言語を変えたら付け直す（11/19 ユーザー実機）。
	require(script.Parent.ClientSettings).Changed:Connect(function()
		label.Text = Locale.t("friend.invite")
	end)
	local busy = false
	local join = Ui.button(gui, "", function()
		if busy then
			return
		end
		busy = true
		local ok, result = pcall(function()
			return Net.func("FriendInvite"):InvokeServer("join")
		end)
		if not ok or not result.ok then
			Ui.toast(if ok then result.message or "friend.joinFailed" else "friend.joinFailed", "error")
		end
		busy = false
	end, {
		Name = "JoinInviter",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -144),
		Size = UDim2.new(0.5, 0, 0, 56),
		TextWrapped = true,
		TextScaled = true,
		Visible = false,
	})
	task.spawn(function()
		local ok, can = pcall(function()
			return Social:CanSendGameInviteAsync(Players.LocalPlayer)
		end)
		allowed, icon.Visible = ok and can == true, ok and can == true
	end)
	task.spawn(function()
		while gui.Parent do
			local ok, info = pcall(function()
				return Net.func("FriendInvite"):InvokeServer("info")
			end)
			local lobby = workspace:FindFirstChild("Lobby")
			join.Visible = ok and info.ok and info.target ~= nil and lobby ~= nil and not Players.LocalPlayer:GetAttribute("StudioBattle")
			if join.Visible then
				join.Text = Locale.t(if info.target.battle then "friend.joinBattle" else "friend.joinLobby", { name = info.target.name })
			end
			task.wait(5)
		end
	end)
end
return Invite
