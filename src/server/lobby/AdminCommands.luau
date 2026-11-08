--!strict
-- 運営用のチャットコマンド（ロビー）。使えるのは Config.AdminUserIds に入れた人だけ（Studio では試せる）。
--  /resetmark ギルドコード … そのギルドのマークの画像を外し、図柄に戻す（不適切な画像への対応。設計書 4.7・#108）
--  /erase UserId confirm … データ消去の依頼（Right to Erasure）に応じて、その人のデータとギルドの記録の名前を消す（設計書 7・#97）

local TextChatService = game:GetService("TextChatService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local GuildStore = require(script.Parent.Parent.Common.GuildStore)
local PlayerStore = require(script.Parent.Parent.Common.PlayerStore)

local AdminCommands = {}

local function isAdmin(userId: number): boolean
	return RunService:IsStudio() or table.find(Config.AdminUserIds, userId) ~= nil
end

local function reply(userId: number, key: string, args: { [string]: any }?, kind: string?)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		Net.event("Notify"):FireClient(player, { key = key, args = args }, kind or "info")
	end
end

-- コマンドの処理（テストから直接呼べるように分けてある）
function AdminCommands.resetMark(userId: number, arg: string)
	if not isAdmin(userId) then
		return -- 運営でない人には何も返さない（コマンドがあること自体を知らせない）
	end
	local code = string.upper((string.gsub(arg, "%s", "")))
	if code == "" then
		reply(userId, "admin.resetMarkUsage")
		return
	end
	local ok, why = GuildStore.clearMarkImage(code)
	if ok then
		reply(userId, "admin.resetMarkDone", { code = code }, "good")
	else
		reply(userId, why or "common.invalid", nil, "error")
	end
end

-- データ消去。打ち間違いで消さないよう、最後に confirm が必要
function AdminCommands.erase(userId: number, arg: string, resumeToken: string?)
	if not isAdmin(userId) then
		return
	end
	local idText, word = string.match(arg, "^(%d+)%s+(%a+)$")
	local target = tonumber(idText)
	if not target or word ~= "confirm" then
		reply(userId, "admin.eraseUsage")
		return
	end
	-- サーバーにいれば先に退出させ、保存が終わるのを待つ（消した後に保存し直されないように）
	local online = Players:GetPlayerByUserId(target)
	if online then
		online:Kick()
		-- PlayerRemovingの非同期コールバックだけに依存せず、保存とロック解放の成否を確認する。
		if not PlayerStore.release(online) then
			reply(userId, "admin.eraseFailed", { id = target }, "error")
			return
		end
		for _ = 1, 40 do
			if not online.Parent and not PlayerStore.get(online) then
				break
			end
			task.wait(0.25)
		end
		task.wait(1)
	end
	-- ギルド側の削除に失敗した場合、プロフィールの参照先を残して再試行可能にする。
	local failed = 0
	local ok, guilds = PlayerStore.erase(target, function(ids)
		for _, gid in ids do
			local gok = GuildStore.eraseUser(gid, target)
			if not gok then
				failed += 1
			end
		end
		if not GuildStore.eraseUserEverywhere(target) then
			failed += 1
		end
		if not require(script.Parent.Parent.Common.OperationsStore).eraseUser(target) then
			failed += 1
		else
			require(script.Parent.Parent.Common.OperationsService).clearUserCache(target)
		end
		if not require(script.Parent.Parent.Common.MatchBridge).eraseUser(target, ids) then
			failed += 1
		end
		return failed == 0
	end, resumeToken)
	if not ok then
		reply(userId, if failed > 0 then "admin.erasePartial" else "admin.eraseFailed", { id = target, n = failed }, "error")
		return
	end
	require(script.Parent.Parent.Common.GuardLog).erase(target)
	reply(userId, "admin.eraseDone", { id = target, n = #guilds }, "good")
end

function AdminCommands.start()
	local cmd = Instance.new("TextChatCommand")
	cmd.Name = "Admin_resetmark"
	cmd.PrimaryAlias = "/resetmark"
	cmd.Parent = TextChatService
	cmd.Triggered:Connect(function(source: TextSource, message: string)
		local arg = string.match(message, "^%S+%s+(.-)%s*$") or ""
		AdminCommands.resetMark(source.UserId, arg)
	end)
	local erase = Instance.new("TextChatCommand")
	erase.Name = "Admin_erase"
	erase.PrimaryAlias = "/erase"
	erase.Parent = TextChatService
	erase.Triggered:Connect(function(source: TextSource, message: string)
		local arg = string.match(message, "^%S+%s+(.-)%s*$") or ""
		AdminCommands.erase(source.UserId, arg)
	end)
end

return AdminCommands
