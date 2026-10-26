--!strict
-- ロビーの会話の範囲（設計書 #174。2026-10-17 ユーザー報告：部屋の外に会話が漏れないように）。
--  ・それぞれの人がいまいる部屋を、属性 LobbyZone に書く（"room1"〜"room16"、部屋の外は "hall"）
--  ・通常チャット（RBXGeneral）は、同じ部屋の人にだけ届ける
--  ・近くのボイスは VoicePolicy が同じ部屋の人だけに絞る（VoiceService が LobbyZone を読む）
--  ギルド・同盟チャットは所属の人だけに届くので、部屋の外にいても届く（そのまま）。
--  傭兵（無所属）は、いる部屋の中の通常チャットと近くのボイスで話す。
local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Layout = require(Shared.LobbyLayout)
local Policy = require(Shared.ChatPolicy)

local LobbyZones = {}

function LobbyZones.zoneOf(player: Player): string?
	local character = player.Character
	local body = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not body then
		return nil
	end
	return Layout.zoneOf(body.Position)
end

function LobbyZones.update()
	for _, player in Players:GetPlayers() do
		local zone = LobbyZones.zoneOf(player)
		if zone and player:GetAttribute("LobbyZone") ~= zone then
			player:SetAttribute("LobbyZone", zone)
		end
	end
end

-- 送る人と受け取る人が同じ部屋か（どちらかの場所が分からないときは届ける）
function LobbyZones.sameZone(senderId: number, recipientId: number): boolean
	if senderId == recipientId then
		return true
	end
	local a = Players:GetPlayerByUserId(senderId)
	local b = Players:GetPlayerByUserId(recipientId)
	local za = a and a:GetAttribute("LobbyZone")
	local zb = b and b:GetAttribute("LobbyZone")
	if za == nil or zb == nil then
		return true
	end
	return Policy.canDeliver("near", { zone = za }, { zone = zb })
end

local started = false
function LobbyZones.start()
	if started then
		return
	end
	started = true
	task.spawn(function()
		while true do
			LobbyZones.update()
			task.wait(0.5)
		end
	end)
	task.spawn(function()
		-- 既定のチャンネルは少し遅れて作られる（30秒まで待つ）
		local general: Instance? = nil
		for _ = 1, 60 do
			local channels = TextChatService:FindFirstChild("TextChannels")
			general = channels and channels:FindFirstChild("RBXGeneral")
			if general then
				break
			end
			task.wait(0.5)
		end
		if general and general:IsA("TextChannel") then
			general.ShouldDeliverCallback = function(message: TextChatMessage, recipient: TextSource)
				local sender = message.TextSource
				if not sender then
					return true
				end
				return LobbyZones.sameZone(sender.UserId, recipient.UserId)
			end
		end
	end)
end

return LobbyZones
