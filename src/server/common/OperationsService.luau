--!strict
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Store = require(script.Parent.OperationsStore)
local Service = {}
local started = false

-- 受信箱に送った人の名前を出す（11/8 ユーザー決定・8.6）。名前は保存せず、受信箱を開いたときだけUserIdから引く。
-- 取れなかったときはUserIdだけを出す。同じ人を何度も引かないよう、10分だけ覚えておく。
local NAME_CACHE_SECONDS = 600
local nameCache: { [number]: { name: string, displayName: string, at: number } } = {}
function Service.clearUserCache(userId: number)
	nameCache[userId] = nil
end
local function withSenders(snapshot: any): any
	if type(snapshot) ~= "table" or not snapshot.ok or type(snapshot.feedback) ~= "table" then
		return snapshot
	end
	local missing: { number } = {}
	for _, row in snapshot.feedback do
		local id = row.userId
		if type(id) == "number" and id > 0 and not table.find(missing, id) then
			local cached = nameCache[id]
			if not cached or os.clock() - cached.at > NAME_CACHE_SECONDS then
				table.insert(missing, id)
			end
		end
	end
	for start = 1, #missing, 100 do
		local ids = table.move(missing, start, math.min(start + 99, #missing), 1, {})
		local ok, infos = pcall(function()
			return game:GetService("UserService"):GetUserInfosByUserIdsAsync(ids)
		end)
		if ok and type(infos) == "table" then
			for _, info in infos do
				if type(info) == "table" and type(info.Id) == "number" and type(info.Username) == "string" then
					nameCache[info.Id] = {
						name = info.Username,
						displayName = if type(info.DisplayName) == "string" then info.DisplayName else info.Username,
						at = os.clock(),
					}
				end
			end
		end
	end
	local rows = {}
	for _, row in snapshot.feedback do
		local copy = table.clone(row)
		local cached = if type(row.userId) == "number" then nameCache[row.userId] else nil
		if cached then
			copy.senderName, copy.senderDisplayName = cached.name, cached.displayName
		end
		table.insert(rows, copy)
	end
	local result = table.clone(snapshot)
	result.feedback = rows
	return result
end
function Service.start()
	if started then
		return
	end
	started = true
	local submitLimit = Net.rateLimiter(1 / 10, 1)
	local adminLimit = Net.rateLimiter(2, 4)
	local busy: { [Player]: boolean } = {}
	Net.func("Operations").OnServerInvoke = function(player: Player, action: any, payload: any)
		if busy[player] then
			return { ok = false, message = "ops.busy" }
		end
		local admin = table.find(Config.AdminUserIds, player.UserId) ~= nil
		if action ~= "submit" and not admin then
			return { ok = false, message = "guild.noPermission" }
		end
		if not (if action == "submit" then submitLimit(player) else adminLimit(player)) then
			return { ok = false, message = "ops.busy" }
		end
		busy[player] = true
		local success, result = pcall(function(): any
			if action == "submit" and typeof(payload) == "table" then
				local ok, message = Store.submit(player.UserId, payload.kind, payload.text)
				return { ok = ok, message = message, temporary = Store.isTemporary() }
			elseif action == "snapshot" then
				if payload == "all" then
					return withSenders(Store.snapshotAll())
				end
				return withSenders(Store.snapshot(7, if typeof(payload) == "number" then payload else 0))
			elseif action == "statistics" then
				return require(script.Parent.Statistics).snapshot(if typeof(payload) == "string" then payload else nil)
			elseif action == "reviews" then
				return Store.reviews()
			elseif action == "resolveProfileIssue" and typeof(payload) == "number" then
				local ok = Store.resolveProfileIssue(payload)
				return { ok = ok, message = if ok then "ops.saved" else "ops.saveFailed", temporary = Store.isTemporary() }
			elseif action == "review" and typeof(payload) == "table" and typeof(payload.id) == "string" then
				local catalog = require(Shared.ShowcaseCatalog)
				if not catalog.byId[payload.id] then
					return { ok = false, message = "ops.invalid" }
				end
				local ok, message = Store.review(player.UserId, payload.id, payload.status, payload.comment)
				return { ok = ok, message = message, temporary = Store.isTemporary() }
			end
			return { ok = false, message = "ops.invalid" }
		end)
		busy[player] = nil
		return if success then result else { ok = false, message = "ops.saveFailed" }
	end
	Players.PlayerRemoving:Connect(function(player)
		busy[player] = nil
	end)
end
return Service
