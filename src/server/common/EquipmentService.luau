--!strict
-- The room editor changes persistent sets, never a live combat entity.
local Shared = game:GetService("ReplicatedStorage").Shared
local Net = require(Shared.Net)
local Jobs = require(Shared.Data.Jobs)
local Loadout = require(Shared.Loadout)
local Release = require(Shared.ContentRelease)
local PlayerStore = require(script.Parent.PlayerStore)
local Service = {}
local function unlocked(data: PlayerStore.Data, id: string): boolean
	local job = Jobs.byId[id]
	return job ~= nil and Release.job(id) and (not job.special or data.specialJobs[id] == true)
end
local function profile(data: PlayerStore.Data): any
	local items, jobs = {}, {}
	for id in data.items do
		if Release.item(id) then
			table.insert(items, id)
		end
	end
	table.sort(items)
	for _, job in Jobs.list do
		if Release.job(job.id) then
			table.insert(jobs, { id = job.id, unlocked = unlocked(data, job.id) })
		end
	end
	return {
		job = data.job,
		jobs = jobs,
		items = items,
		activeSet = data.activeSet,
		equipmentSets = data.equipmentSets,
		loadout = Loadout.autoFill(data.job, data.loadouts[data.job], data.items),
	}
end
function Service.start(allowed: (Player) -> boolean)
	local limit = Net.rateLimiter(3, 5)
	Net.func("EquipmentRequest").OnServerInvoke = function(player: Player, action: any, payload: any)
		if typeof(action) ~= "string" then
			return { ok = false, message = "common.invalid" }
		end
		if not limit(player) or not allowed(player) then
			return { ok = false, message = "common.invalid" }
		end
		local data = PlayerStore.get(player)
		if not data then
			return { ok = false, message = "common.loading" }
		end
		local changingEquipment = action ~= "getState"
		if not data.starterChosen and changingEquipment then
			return { ok = false, message = "starter.chooseFirst" }
		end
		if action == "setJob" then
			if typeof(payload) ~= "string" or not unlocked(data, payload) then
				return { ok = false, message = "job.locked" }
			end
			PlayerStore.update(player, function(d)
				d.job = payload
				d.loadouts[payload] = Loadout.autoFill(payload, d.loadouts[payload], d.items)
				d.equipmentSets[d.activeSet] = { job = payload, loadout = d.loadouts[payload] }
			end)
		elseif action == "selectSet" then
			if typeof(payload) ~= "number" or payload ~= math.floor(payload) or payload < 1 or payload > 3 then
				return { ok = false, message = "common.invalid" }
			end
			local selected = data.equipmentSets[payload]
			if selected and not Release.job(selected.job) then
				return { ok = false, message = "job.locked" }
			end
			PlayerStore.update(player, function(d)
				PlayerStore.setActiveSet(d, payload)
			end)
		elseif action == "equip" then
			if
				typeof(payload) ~= "table"
				or (payload.kind ~= "active" and payload.kind ~= "passive")
				or typeof(payload.slot) ~= "number"
				or payload.slot ~= math.floor(payload.slot)
				or typeof(payload.item) ~= "string"
			then
				return { ok = false, message = "common.invalid" }
			end
			local current = Loadout.autoFill(data.job, data.loadouts[data.job], data.items)
			local nextLoadout = Loadout.replace(data.job, current, data.items, payload.kind, payload.slot, payload.item)
			if not nextLoadout then
				return { ok = false, message = "equip.invalid" }
			end
			PlayerStore.update(player, function(d)
				d.loadouts[d.job] = nextLoadout
				d.equipmentSets[d.activeSet] = { job = d.job, loadout = nextLoadout }
			end)
		elseif action ~= "getState" then
			return { ok = false, message = "common.invalid" }
		end
		return { ok = true, profile = profile(data) }
	end
end
return Service
