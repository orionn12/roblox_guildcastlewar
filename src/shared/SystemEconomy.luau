--!strict
-- 採用済みの系統品目だけから、全職共通の均等ガチャと指定交換を作る。
local Config = require("./Config")
local Equipment = require("./SystemEquipment")
local Jobs = require("./Data/SystemJobs")
local Economy = {}
export type Entry = { id: string, kind: Equipment.Kind, system: string, jobs: { string }, cost: number }
function Economy.catalog(catalog: Equipment.Catalog): { Entry }
	local result: { Entry } = {}
	for id, item in catalog do
		if item.id == id and (item.kind == "active" or item.kind == "passive") and Jobs.systemJobs[item.system] then
			table.insert(
				result,
				{ id = id, kind = item.kind, system = item.system, jobs = table.clone(Jobs.systemJobs[item.system]), cost = Config.Gacha.ExchangeGachaItemCost }
			)
		end
	end
	table.sort(result, function(a, b)
		return a.id < b.id
	end)
	return result
end
function Economy.probabilities(catalog: Equipment.Catalog): { { id: string, percent: number, kind: Equipment.Kind, system: string, jobs: { string } } }
	local entries = Economy.catalog(catalog)
	local result = {}
	if #entries == 0 then
		return result
	end
	local each = 100 / #entries
	for _, entry in entries do
		table.insert(result, { id = entry.id, percent = each, kind = entry.kind, system = entry.system, jobs = entry.jobs })
	end
	return result
end
function Economy.roll(catalog: Equipment.Catalog, owned: { [string]: boolean }, random: () -> number): { id: string, duplicate: boolean, points: number }?
	local entries = Economy.catalog(catalog)
	if #entries == 0 then
		return nil
	end
	local value = random()
	if value ~= value or value < 0 or value >= 1 then
		return nil
	end
	local entry = entries[math.floor(value * #entries) + 1]
	local duplicate = owned[entry.id] == true
	return { id = entry.id, duplicate = duplicate, points = if duplicate then Config.Gacha.DuplicatePoints else 0 }
end
return Economy
