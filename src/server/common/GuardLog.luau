--!strict
-- Q-40：現在のサーバーの制限記録。自動処罰はしない。生の入力やチャットを記録しない。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
type Event = { at: number, reason: string, measured: number?, allowed: number? }
export type Record = { userId: number, total: number, counts: { [string]: number }, events: { Event }, at: number }
local GuardLog = {}
local records: { [number]: Record } = {}
local size = 0
local started = false
local reasons = { movement = true, skillRate = true, skillPayload = true, lobbyRate = true }
local function finite(value: number?): number?
	return if value and value == value and math.abs(value) < math.huge then math.floor(math.clamp(value, 0, 1000000) * 100) / 100 else nil
end
function GuardLog.record(player: Player, reason: string, measured: number?, allowed: number?)
	if not reasons[reason] then
		return
	end
	local record = records[player.UserId]
	if not record then
		if size >= Config.GuardLog.MaxUsers then
			local oldestId: number? = nil
			local oldestAt = math.huge
			for id, old in records do
				if old.at < oldestAt then
					oldestId, oldestAt = id, old.at
				end
			end
			if oldestId then
				records[oldestId] = nil
				size -= 1
			end
		end
		record = { userId = player.UserId, total = 0, counts = {}, events = {}, at = os.time() }
		records[player.UserId] = record
		size += 1
	end
	record.total = math.min(1000000, record.total + 1)
	record.counts[reason] = math.min(1000000, (record.counts[reason] or 0) + 1)
	record.at = os.time()
	local last = record.events[#record.events]
	if last and last.reason == reason and record.at - last.at < 2 then
		return
	end
	table.insert(record.events, { at = record.at, reason = reason, measured = finite(measured), allowed = finite(allowed) })
	if #record.events > Config.GuardLog.MaxEvents then
		table.remove(record.events, 1)
	end
end
function GuardLog.read(userId: number): Record?
	local record = records[userId]
	if not record then
		return nil
	end
	local copy = table.clone(record)
	copy.counts, copy.events = table.clone(record.counts), {}
	for _, event in record.events do
		table.insert(copy.events, table.clone(event))
	end
	return copy
end
function GuardLog.erase(userId: number)
	if records[userId] then
		records[userId] = nil
		size -= 1
	end
end
function GuardLog.command(userId: number, arg: string)
	if not RunService:IsStudio() and not table.find(Config.AdminUserIds, userId) then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	if not player then
		return
	end
	local id = tonumber(arg)
	if id and id > 0 and id == math.floor(id) and id < math.huge then
		local record = GuardLog.read(id)
		local counts: { [string]: number } = if record then record.counts else {}
		Net.event("Notify"):FireClient(player, {
			key = "guard.detail",
			args = {
				id = id,
				total = if record then record.total else 0,
				movement = counts.movement or 0,
				skillRate = counts.skillRate or 0,
				skillPayload = counts.skillPayload or 0,
				lobbyRate = counts.lobbyRate or 0,
			},
		}, "info")
	else
		local list = {}
		for _, record in records do
			table.insert(list, record)
		end
		table.sort(list, function(a, b)
			return if a.total ~= b.total then a.total > b.total else a.userId < b.userId
		end)
		local summary = {}
		for i = 1, math.min(10, #list) do
			table.insert(summary, tostring(list[i].userId) .. ":" .. tostring(list[i].total))
		end
		Net.event("Notify"):FireClient(player, { key = "guard.summary", args = { list = table.concat(summary, " / "), n = size } }, "info")
	end
end
function GuardLog.start()
	if started then
		return
	end
	started = true
	local command = Instance.new("TextChatCommand")
	command.Name = "Admin_guard"
	command.PrimaryAlias = "/guard"
	command.Parent = game:GetService("TextChatService")
	local limiter = Net.rateLimiter(1, 2)
	command.Triggered:Connect(function(source: TextSource, message: string)
		local player = Players:GetPlayerByUserId(source.UserId)
		if not player or not limiter(player) then
			return
		end
		GuardLog.command(source.UserId, string.match(message, "^%S+%s+(.-)%s*$") or "")
	end)
end
return GuardLog
