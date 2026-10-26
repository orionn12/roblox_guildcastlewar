--!strict
local Equipment = require("./SystemEquipment")
local Jobs = require("./Data/SystemJobs")
local Collection = {}
export type Counts = { owned: number, total: number, actives: number, passives: number }
function Collection.forJob(job: string, owned: { [string]: boolean }, catalog: Equipment.Catalog): Counts
	local result: Counts = { owned = 0, total = 0, actives = 0, passives = 0 }
	local definition = Jobs.byId[job]
	if not definition then
		return result
	end
	for id, item in catalog do
		if item.id == id and table.find(definition.systems, item.system) and (item.kind == "active" or item.kind == "passive") then
			result.total += 1
			if owned[id] == true then
				result.owned += 1
				if item.kind == "active" then
					result.actives += 1
				else
					result.passives += 1
				end
			end
		end
	end
	return result
end
function Collection.choices(job: string, kind: Equipment.Kind, slot: number, owned: { [string]: boolean }, catalog: Equipment.Catalog): { Equipment.Item }
	local system = Equipment.systemForSlot(job, slot)
	local result: { Equipment.Item } = {}
	if not system then
		return result
	end
	for id, item in catalog do
		if item.id == id and item.kind == kind and item.system == system then
			table.insert(result, item)
		end
	end
	table.sort(result, function(a, b)
		if (owned[a.id] == true) ~= (owned[b.id] == true) then
			return owned[a.id] == true
		end
		return a.id < b.id
	end)
	return result
end
return Collection
