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
	local gui = Ui.screen("FriendInviteUi", 8)
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	local icon = Ui.button(gui, "✉ " .. Locale.t("friend.invite"), Invite.open, {
		Name = "InviteFriends",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -92),
		Size = UDim2.fromOffset(156, 42),
		TextScaled = true,
		Visible = false,
	})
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
