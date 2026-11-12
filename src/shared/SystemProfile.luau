--!strict
-- 採用表が決まった時点でPlayerStoreへ接続する移行処理。旧データそのものは変更しない。
local Equipment = require("./SystemEquipment")
local replacements = { staff_seal = "staff_wind", gstaff_flame = "gstaff_water", gstaff_chain = "gstaff_thunder", scripture_bolt = "scripture_light" }
replacements.sword_guard = "sword_bash"
replacements.shield_guard = "sword_bash"
replacements.trap_thorn = "trap_blast"
replacements.stealth_poison = "stealth_world"
replacements.stealth_reveal = "stealth_pin"
local function remap(source: any): any
	if type(source) ~= "table" then
		return source
	end
	local result = {}
	for key, value in source do
		result[key] = if type(value) == "table" then remap(value) elseif type(value) == "string" then replacements[value] or value else value
	end
	return result
end
local Profile = {}
Profile.Version = 10
Profile.EquipmentVersion = 1
function Profile.migrate(source: any, catalog: Equipment.Catalog, discardedIds: { [string]: boolean }): (any?, string?)
	if type(source) ~= "table" then
		return nil, "common.invalid"
	end
	if type(source.version) == "number" and source.version > Profile.Version then
		return nil, "future-profile"
	end
	if type(source.equipmentVersion) == "number" and source.equipmentVersion > Profile.EquipmentVersion then
		return nil, "future-equipment"
	end
	local original = source
	source = table.clone(original)
	source.loadouts = remap(original.loadouts)
	source.equipmentSets = remap(original.equipmentSets)
	source.items = if type(original.items) == "table" then table.clone(original.items) else {}
	for old, new in replacements do
		if source.items[old] == true or (type(original.retiredItems) == "table" and original.retiredItems[old] == true) then
			source.items[new] = true
		end
	end
	local nextData = table.clone(source)
	local entitlements: { [string]: boolean } = if type(source.specialJobs) == "table" then table.clone(source.specialJobs) else {}
	nextData.specialJobs = entitlements
	if source.healerAccessMigrated ~= true then
		-- Existing players previously had free healer access; preserve that entitlement.
		if source.starterChosen == true or source.job == "healer" then
			entitlements.healer = true
		end
		nextData.healerAccessMigrated = true
	end
	local owned: { [string]: boolean } = {}
	local retired: { [string]: boolean } = {}
	if type(source.retiredItems) == "table" then
		for id, present in source.retiredItems do
			if type(id) == "string" and present == true and not discardedIds[id] then
				retired[id] = true
			end
		end
	end
	if type(source.items) == "table" then
		for id, present in source.items do
			if type(id) ~= "string" or present ~= true or discardedIds[id] then
				continue
			end
			local item = catalog[id]
			if item and item.id == id then
				owned[id] = true
			else
				retired[id] = true
			end
		end
	end
	-- 復帰した採用品目を保管庫から所持品へ戻す。通貨/ポイントは付与しない。
	for id in retired do
		if catalog[id] and catalog[id].id == id then
			owned[id], retired[id] = true, nil
		end
	end
	local sets: { Equipment.EquipmentSet } = {}
	local rawSets = if type(source.equipmentSets) == "table" then source.equipmentSets else {}
	for index = 1, 3 do
		local raw = rawSets[index]
		if raw == nil and index == 1 and type(source.loadouts) == "table" then
			raw = { job = source.job, loadout = source.loadouts[source.job] }
		end
		sets[index] = Equipment.migrateSet(raw, owned, catalog)
	end
	nextData.items, nextData.retiredItems = owned, retired
	nextData.equipmentSets = sets
	nextData.activeSet = if Equipment.validSetIndex(source.activeSet) then source.activeSet else 1
	nextData.job = sets[nextData.activeSet].job
	nextData.loadouts = {}
	for _, set in sets do
		nextData.loadouts[set.job] = set.loadout
	end
	-- 同じ職の別セットが空欄でも、現在選択している装備をキャッシュに残す。
	nextData.loadouts[nextData.job] = sets[nextData.activeSet].loadout
	nextData.version, nextData.equipmentVersion = Profile.Version, Profile.EquipmentVersion
	return nextData, nil
end
-- 初期配布表も採用後に渡す。別職への配布、再選択、未検証品目の配布を拒否する。
function Profile.chooseStarter(source: any, job: string, kit: Equipment.Loadout, catalog: Equipment.Catalog): any?
	if type(source) ~= "table" or source.starterChosen == true then
		return nil
	end
	if
		(type(source.version) == "number" and source.version > Profile.Version)
		or (type(source.equipmentVersion) == "number" and source.equipmentVersion > Profile.EquipmentVersion)
	then
		return nil
	end
	if next(catalog) == nil then
		return nil -- 採用表のない状態で初期配布を確定しない。
	end
	local owned = if type(source.items) == "table" then table.clone(source.items) else {}
	for _, list in { kit.actives, kit.passives } do
		for _, id in list do
			if id ~= "" then
				owned[id] = true
			end
		end
	end
	if not Equipment.validate(job, kit, owned, catalog) then
		return nil
	end
	local nextData = table.clone(source)
	nextData.items, nextData.job, nextData.activeSet, nextData.starterChosen = owned, job, 1, true
	nextData.equipmentSets = {}
	for index = 1, 3 do
		nextData.equipmentSets[index] = {
			job = job,
			loadout = if index == 1 then Equipment.normalize(job, kit, owned, catalog) else Equipment.empty(),
		}
	end
	nextData.loadouts = { [job] = nextData.equipmentSets[1].loadout }
	nextData.version, nextData.equipmentVersion = Profile.Version, Profile.EquipmentVersion
	return nextData
end
local function prepared(source: any): boolean
	return type(source) == "table"
		and source.equipmentVersion == Profile.EquipmentVersion
		and source.version == Profile.Version
		and type(source.equipmentSets) == "table"
		and Equipment.validSetIndex(source.activeSet)
end

function Profile.selectSet(source: any, index: any, catalog: Equipment.Catalog): any?
	if not prepared(source) or not Equipment.validSetIndex(index) or not source.equipmentSets[index] then
		return nil
	end
	local owned = source.items or {}
	local chosen = source.equipmentSets[index]
	if not Equipment.validate(chosen.job, chosen.loadout, owned, catalog) then
		return nil
	end
	local result = table.clone(source)
	result.activeSet, result.job = index, chosen.job
	result.loadouts = table.clone(source.loadouts or {})
	result.loadouts[chosen.job] = chosen.loadout
	return result
end
function Profile.changeJob(source: any, job: string, catalog: Equipment.Catalog): any?
	if not prepared(source) or not Equipment.systemForSlot(job, 1) then
		return nil
	end
	local result = table.clone(source)
	local previous = if type(source.loadouts) == "table" then source.loadouts[job] else nil
	local loadout = Equipment.normalize(job, previous, source.items or {}, catalog)
	result.job = job
	result.equipmentSets = table.clone(source.equipmentSets)
	result.equipmentSets[result.activeSet] = { job = job, loadout = loadout }
	result.loadouts = table.clone(source.loadouts or {})
	result.loadouts[job] = loadout
	return result
end
function Profile.equip(source: any, kind: any, slot: any, item: any, catalog: Equipment.Catalog): any?
	if not prepared(source) then
		return nil
	end
	local current = source.equipmentSets[source.activeSet]
	if type(current) ~= "table" then
		return nil
	end
	local loadout = Equipment.replace(current.job, current.loadout, source.items or {}, catalog, kind, slot, item)
	if not loadout then
		return nil
	end
	local result = table.clone(source)
	result.job = current.job
	result.equipmentSets = table.clone(source.equipmentSets)
	result.equipmentSets[result.activeSet] = { job = current.job, loadout = loadout }
	result.loadouts = table.clone(source.loadouts or {})
	result.loadouts[current.job] = loadout
	return result
end

return Profile
