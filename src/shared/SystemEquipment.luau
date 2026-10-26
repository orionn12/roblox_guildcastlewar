--!strict
-- 系統装備の純粋な検証。未承認の技や数値は含めず、採用された品目表を渡して使う。
local Jobs = require("./Data/SystemJobs")
export type Kind = "active" | "passive"
export type Item = { id: string, kind: Kind, system: string }
export type Catalog = { [string]: Item }
export type Loadout = { actives: { string }, passives: { string } }
export type EquipmentSet = { job: string, loadout: Loadout }
local Equipment = {}
local kinds: { Kind } = { "active", "passive" }
local function indexValid(index: any, maximum: number): boolean
	return type(index) == "number" and index == index and index >= 1 and index <= maximum and index == math.floor(index)
end
Equipment.validSetIndex = function(index: any): boolean
	return indexValid(index, 3)
end
function Equipment.empty(): Loadout
	return { actives = { "", "", "", "" }, passives = { "", "", "", "" } }
end
function Equipment.systemForSlot(jobId: string, slot: number): string?
	local job = Jobs.byId[jobId]
	if not job or not indexValid(slot, 4) then
		return nil
	end
	return job.systems[if slot <= 2 then 1 else 2]
end
local function validArray(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	for key, id in value do
		if not indexValid(key, 4) or type(id) ~= "string" then
			return false
		end
	end
	return true
end
function Equipment.validate(jobId: string, value: any, owned: { [string]: boolean }, catalog: Catalog): (boolean, string?)
	if not Jobs.byId[jobId] then
		return false, "job.locked"
	end
	if type(value) ~= "table" or not validArray(value.actives) or not validArray(value.passives) then
		return false, "equip.invalid"
	end
	local used: { [string]: boolean } = {}
	for _, kind in kinds do
		local ids = if kind == "active" then value.actives else value.passives
		for slot = 1, 4 do
			local id = ids[slot] or ""
			if id == "" then
				continue
			end
			local item = catalog[id]
			if not item or item.id ~= id or item.kind ~= kind or item.system ~= Equipment.systemForSlot(jobId, slot) or owned[id] ~= true or used[id] then
				return false, "equip.invalid"
			end
			used[id] = true
		end
	end
	return true, nil
end
function Equipment.normalize(jobId: string, value: any, owned: { [string]: boolean }, catalog: Catalog): Loadout
	local result = Equipment.empty()
	if not Jobs.byId[jobId] or type(value) ~= "table" then
		return result
	end
	local used: { [string]: boolean } = {}
	for _, kind in kinds do
		local source = if kind == "active" then value.actives else value.passives
		local target = if kind == "active" then result.actives else result.passives
		if type(source) ~= "table" then
			continue
		end
		for slot = 1, 4 do
			local id = source[slot]
			local item = if type(id) == "string" then catalog[id] else nil
			if item and item.id == id and item.kind == kind and item.system == Equipment.systemForSlot(jobId, slot) and owned[id] == true and not used[id] then
				target[slot], used[id] = id, true
			end
		end
	end
	return result
end
function Equipment.replace(jobId: string, current: any, owned: { [string]: boolean }, catalog: Catalog, kind: any, slot: any, id: any): Loadout?
	if
		(kind ~= "active" and kind ~= "passive")
		or not indexValid(slot, 4)
		or type(id) ~= "string"
		or not Equipment.validate(jobId, current, owned, catalog)
	then
		return nil
	end
	local result = Equipment.normalize(jobId, current, owned, catalog)
	local ids = if kind == "active" then result.actives else result.passives
	if id ~= "" then
		local item = catalog[id]
		-- 同じ系統の2枠間だけを交換する。違う系統/種類へは動かせない。
		if not item or item.kind ~= kind or item.system ~= Equipment.systemForSlot(jobId, slot) or owned[id] ~= true then
			return nil
		end
		local other = table.find(ids, id)
		if other then
			ids[other] = ids[slot]
		end
	end
	ids[slot] = id
	return if Equipment.validate(jobId, result, owned, catalog) then result else nil
end
function Equipment.migrateSet(value: any, owned: { [string]: boolean }, catalog: Catalog): EquipmentSet
	local job = if type(value) == "table" and Jobs.byId[value.job] then value.job else Jobs.defaultJob
	local source = if type(value) == "table" then value.loadout else nil
	if type(source) ~= "table" then
		return { job = job, loadout = Equipment.empty() }
	end
	if source.actives ~= nil or source.passives ~= nil then
		return { job = job, loadout = Equipment.normalize(job, source, owned, catalog) }
	end
	local result = Equipment.empty()
	local used: { [string]: boolean } = {}
	-- 旧武器の採用IDだけ移す。防具や所持品からの自動補充は行わない。
	if type(source.weapons) == "table" and type(value) == "table" and Jobs.byId[value.job] then
		for oldSlot = 1, 6 do
			local id = source.weapons[oldSlot]
			local item = if type(id) == "string" then catalog[id] else nil
			if not item or item.kind ~= "active" or owned[id] ~= true or used[id] then
				continue
			end
			for slot = 1, 4 do
				if result.actives[slot] == "" and item.system == Equipment.systemForSlot(job, slot) then
					result.actives[slot], used[id] = id, true
					break
				end
			end
		end
	end
	return { job = job, loadout = result }
end
return Equipment
