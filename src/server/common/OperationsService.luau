--!strict
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Store = require(script.Parent.OperationsStore)
local Service = {}
local started = false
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
				return Store.snapshot()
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
