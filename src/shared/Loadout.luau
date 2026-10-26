--!strict
local Config = require("./Config")
local Jobs = require("./Data/Jobs")
local Passives = require("./Data/Passives")
local Equipment = require("./SystemEquipment")
local Catalog = require("./SystemCatalog")
local Release = require("./ContentRelease")
export type JobLoadout = Equipment.Loadout
export type EquipmentSet = Equipment.EquipmentSet
export type Stats = {
	maxHp: number,
	damageReduction: number,
	speedMultiplier: number,
	castReduction: number,
	castResist: number,
	statusResist: number,
	regen: number,
	lifesteal: number,
	healAura: number,
}
local Loadout = {}
Loadout.Caps = { damageReduction = 0.4, castReduction = 0.35, castResist = 0.6, statusResist = 0.6, lifesteal = 0.2, speedMin = 0.8, speedMax = 1.3 }
function Loadout.validate(job: string, value: JobLoadout, owned: { [string]: boolean }): (boolean, string?)
	if not Release.job(job) then
		return false, "job.locked"
	end
	return Equipment.validate(job, value, owned, Release.catalog(Catalog))
end
function Loadout.replace(job: string, value: JobLoadout, owned: { [string]: boolean }, kind: string, slot: number, item: string): JobLoadout?
	return if Release.job(job) then Equipment.replace(job, value, owned, Release.catalog(Catalog), kind, slot, item) else nil
end
function Loadout.autoFill(job: string, value: JobLoadout?, owned: { [string]: boolean }): JobLoadout
	-- 空欄を勝手に補充しない。
	return if Release.job(job) then Equipment.normalize(job, value, owned, Release.catalog(Catalog)) else Equipment.empty()
end
function Loadout.computeStats(_ids: { string }): Stats
	return {
		maxHp = Config.Character.BaseHp
			* (1 + Loadout.bonus(_ids, nil, "self_enhancement") + Loadout.bonus(_ids, nil, "swordsman_guard") + Loadout.bonus(_ids, nil, "breathing")),
		damageReduction = 0,
		speedMultiplier = 1 + Loadout.bonus(_ids, nil, "running_shot"),
		castReduction = 0,
		castResist = 0,
		statusResist = 0,
		regen = 0,
		lifesteal = 0,
		healAura = 0,
	}
end
function Loadout.bonus(ids: { string }, system: string?, effect: string): number
	local value = 0
	local seen: { [string]: boolean } = {}
	for _, id in ids do
		local p = Passives.byId[id]
		if p and not seen[id] and p.effect == effect and (system == nil or p.system == system) then
			seen[id] = true
			value += p.value
		end
	end
	return value
end
function Loadout.starterKit(job: string): JobLoadout?
	local kit = Jobs.starterKits[job]
	return if kit then { actives = table.clone(kit.actives), passives = table.clone(kit.passives) } else nil
end
function Loadout.randomStarterKit(job: string): JobLoadout?
	local definition = Jobs.byId[job]
	if not definition or not Release.job(job) then
		return nil
	end
	local result: JobLoadout = { actives = {}, passives = {} }
	for _, system in definition.systems do
		for _, kind in { "active", "passive" } do
			local candidates = {}
			for id, item in Catalog do
				if Release.item(id) and item.system == system and item.kind == kind then
					table.insert(candidates, id)
				end
			end
			table.sort(candidates)
			for _ = 1, 2 do
				if #candidates == 0 then
					return nil
				end
				local id = table.remove(candidates, math.random(1, #candidates))
				table.insert(if kind == "active" then result.actives else result.passives, id)
			end
		end
	end
	return result
end
function Loadout.defaultSets(initialJob: string?, initialKit: JobLoadout?): { EquipmentSet }
	local job = if initialJob and Jobs.byId[initialJob] then initialJob else Jobs.starterJob
	local kit = initialKit or Equipment.empty()
	return {
		{ job = job, loadout = { actives = table.clone(kit.actives), passives = table.clone(kit.passives) } },
		{ job = job, loadout = Equipment.empty() },
		{ job = job, loadout = Equipment.empty() },
	}
end
return Loadout
