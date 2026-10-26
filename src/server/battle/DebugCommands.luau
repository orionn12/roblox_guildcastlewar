--!strict
-- 練習試合（Studio）だけで使えるチャットコマンド。本番の大戦では作らない。
--  /time 秒      … 残り時間を変える（例：/time 30）
--  /bots 人数    … 各ギルドの最低人数（プレイヤー＋bot）を変える（例：/bots 6）
--  /job 職業ID   … 職業を変えて出直す。装備はすべて持っている扱い（例：/job mage）

local TextChatService = game:GetService("TextChatService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Jobs = require(Shared.Data.Jobs)
local Config = require(Shared.Config)

local MatchService = require(script.Parent.MatchService)
local BotService = require(script.Parent.BotService)

local DebugCommands = {}

local function reply(userId: number, key: string, args: { [string]: any }?)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		Net.event("Notify"):FireClient(player, { key = key, args = args }, "info")
	end
end

local function command(alias: string, handler: (userId: number, arg: string) -> ())
	local cmd = Instance.new("TextChatCommand")
	cmd.Name = "Debug_" .. string.sub(alias, 2)
	cmd.PrimaryAlias = alias
	cmd.Parent = TextChatService
	cmd.Triggered:Connect(function(source: TextSource, message: string)
		if not game:GetService("RunService"):IsStudio() and not table.find(Config.AdminUserIds, source.UserId) then
			return
		end
		local arg = string.match(message, "^%S+%s+(.-)%s*$") or ""
		handler(source.UserId, arg)
	end)
end

function DebugCommands.start()
	-- Studio の中だけ。PlaceId を設定し忘れたまま公開しても（練習試合扱いになっても）、本番のプレイヤーには使わせない
	if not MatchService.isTest() or not game:GetService("RunService"):IsStudio() and tonumber(workspace:GetAttribute("PrivateDebugOwner")) == nil then
		return
	end
	local limit = Net.rateLimiter(2, 4)
	Net.func("StudioDebug").OnServerInvoke = function(player: Player, action: any, value: any)
		if
			(not game:GetService("RunService"):IsStudio() and not table.find(Config.AdminUserIds, player.UserId))
			or not MatchService.isTest()
			or not limit(player)
		then
			return false
		end
		local finite = typeof(value) == "number" and value == value and math.abs(value) < math.huge
		if action == "time" and finite then
			return MatchService.setRemaining(math.clamp(value, 1, Config.Match.DurationSeconds))
		elseif action == "bots" and finite then
			BotService.setPerSide(value)
			return true
		elseif action == "symbol" and finite then
			return MatchService.setSymbolHpForTest(math.clamp(value, 1, Config.Symbol.MaxHp))
		elseif action == "invincible" and typeof(value) == "boolean" then
			player:SetAttribute("StudioInvincible", value)
			return true
		elseif action == "job" and typeof(value) == "string" and Jobs.byId[value] then
			return MatchService.setTestJob(player, value)
		elseif action == "skills" then
			return MatchService.setTestSkills(player, value)
		elseif action == "lobby" then
			return MatchService.returnFromTest(player)
		elseif action == "finish" then
			return MatchService.setRemaining(1)
		end
		return false
	end
	command("/time", function(userId, arg)
		local seconds = tonumber(arg)
		if seconds and MatchService.setRemaining(seconds) then
			reply(userId, "debug.timeDone", { sec = math.floor(seconds) })
		else
			reply(userId, "debug.timeUsage")
		end
	end)
	command("/bots", function(userId, arg)
		local n = tonumber(arg)
		if n then
			BotService.setPerSide(n)
			reply(userId, "debug.botsDone", { n = math.floor(n) })
		else
			reply(userId, "debug.botsUsage")
		end
	end)
	command("/job", function(userId, arg)
		local player = Players:GetPlayerByUserId(userId)
		if player and Jobs.byId[arg] and MatchService.setTestJob(player, arg) then
			reply(userId, "debug.jobDone", { job = arg })
		else
			local ids = {}
			for _, j in Jobs.list do
				table.insert(ids, j.id)
			end
			reply(userId, "debug.jobUsage", { list = table.concat(ids, " / ") })
		end
	end)
end

return DebugCommands
