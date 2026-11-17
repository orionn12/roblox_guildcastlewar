--!strict
-- ピン（地図上の合図）。味方にだけ送る（設計書 4.9）。
-- 種類：attack（攻めろ）/ defend（守れ）/ danger（危険）。1人 1 つ、3 秒に 1 回まで。
-- 定型文は標準TextChannelへ送る。このサービスでは座標ピンだけ扱う。

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local PinService = {}

local KINDS = { attack = true, defend = true, danger = true }

function PinService.start()
	local pinEvent = Net.event("Pin")
	local last: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(p)
		last[p] = nil
	end)
	Net.event("PlacePin").OnServerEvent:Connect(function(player: Player, kind: any, pos: any)
		if typeof(kind) ~= "string" or not KINDS[kind] or typeof(pos) ~= "Vector3" or pos ~= pos then
			return
		end
		if pos.Magnitude > 2000 then
			return
		end
		local t = os.clock()
		if t - (last[player] or 0) < Config.Communication.PinCooldownSeconds then
			return
		end
		last[player] = t
		local guildId = player:GetAttribute("GuildId")
		-- ギルドが決まっていない人（参加の処理中など）のピンは誰にも送らない（GuildId の無い人同士に届いてしまう）
		if guildId == nil then
			return
		end
		local payload = {
			id = player.UserId,
			kind = kind,
			pos = pos,
			from = player.DisplayName,
			lifetime = Config.Communication.PinLifetimeSeconds,
		}
		for _, other in Players:GetPlayers() do
			if other:GetAttribute("GuildId") == guildId then
				pinEvent:FireClient(other, payload)
			end
		end
	end)
end

return PinService
