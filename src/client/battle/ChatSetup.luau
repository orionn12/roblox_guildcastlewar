--!strict
-- 戦場のチャット（設計書 12.6「雑談ルームのチャット範囲」の仮決定）：
--  戦闘中はチーム、敵味方が集まる試合後の広場では全体チャットを初期の送り先にする。
--  チームと全体の切り替えはチャンネルのタブでも選べる。
--  チームのチャンネル名は Roblox の決まり（"RBXTeam" + チームの色の名前）。見つからないときは何もしない。

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

local ChatSetup = {}

local player = Players.LocalPlayer

local function apply()
	pcall(function()
		local team = player.Team
		local channels = TextChatService:FindFirstChild("TextChannels")
		if not team or not channels then
			return
		end
		local channel = channels:FindFirstChild(if player:GetAttribute("SocialRoom") then "RBXGeneral" else "RBXTeam" .. team.TeamColor.Name)
		if channel and channel:IsA("TextChannel") then
			TextChatService.ChatInputBarConfiguration.TargetTextChannel = channel
		end
	end)
end

function ChatSetup.start()
	pcall(function()
		TextChatService.ChannelTabsConfiguration.Enabled = true
	end)
	apply()
	player:GetPropertyChangedSignal("Team"):Connect(apply)
	player:GetAttributeChangedSignal("SocialRoom"):Connect(apply)
	-- チームのチャンネルは少し遅れて作られることがある
	task.delay(3, apply)
	task.delay(10, apply)
end

return ChatSetup
