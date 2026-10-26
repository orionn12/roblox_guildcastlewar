--!strict
-- Existing 91 items and five jobs stay public. New IDs default to operator testing.
local Config = require("./Config")
local Policy = {}
local baselineItems: { [string]: boolean } = {
	["bow_charge"] = true,
	["bow_p1"] = true,
	["bow_p2"] = true,
	["bow_p3"] = true,
	["bow_p4"] = true,
	["bow_pierce"] = true,
	["bow_quick"] = true,
	["bow_repeat"] = true,
	["bow_snare"] = true,
	["dagger_combo"] = true,
	["dagger_impact"] = true,
	["dagger_p1"] = true,
	["dagger_p2"] = true,
	["dagger_p3"] = true,
	["dagger_p4"] = true,
	["dagger_poison"] = true,
	["dagger_stab"] = true,
	["dagger_throw"] = true,
	["greatsword_howl"] = true,
	["greatsword_slam"] = true,
	["gstaff_explosion"] = true,
	["gstaff_meteor"] = true,
	["gstaff_quake"] = true,
	["gstaff_thunder"] = true,
	["gstaff_water"] = true,
	["onehand_staff_p1"] = true,
	["onehand_staff_p2"] = true,
	["onehand_staff_p3"] = true,
	["onehand_staff_p4"] = true,
	["onehand_sword_p1"] = true,
	["onehand_sword_p2"] = true,
	["onehand_sword_p3"] = true,
	["onehand_sword_p4"] = true,
	["prayer_link"] = true,
	["prayer_p1"] = true,
	["prayer_p2"] = true,
	["prayer_p3"] = true,
	["prayer_p4"] = true,
	["prayer_quick"] = true,
	["scripture_barrier"] = true,
	["scripture_bless"] = true,
	["scripture_fast"] = true,
	["scripture_guard"] = true,
	["scripture_light"] = true,
	["scripture_p1"] = true,
	["scripture_p2"] = true,
	["scripture_p3"] = true,
	["scripture_p4"] = true,
	["staff_drain"] = true,
	["staff_fireball"] = true,
	["staff_heal"] = true,
	["staff_ice"] = true,
	["staff_missile"] = true,
	["staff_purify"] = true,
	["staff_sanctuary"] = true,
	["staff_wind"] = true,
	["stealth_bind"] = true,
	["stealth_hide"] = true,
	["stealth_p1"] = true,
	["stealth_p2"] = true,
	["stealth_p3"] = true,
	["stealth_p4"] = true,
	["stealth_pin"] = true,
	["stealth_silence"] = true,
	["stealth_step"] = true,
	["stealth_world"] = true,
	["sword_bash"] = true,
	["sword_cross"] = true,
	["sword_flash"] = true,
	["sword_rush"] = true,
	["sword_slash"] = true,
	["sword_spin"] = true,
	["sword_thrust"] = true,
	["sword_tornado"] = true,
	["tool_trap"] = true,
	["trap_blast"] = true,
	["trap_decoy"] = true,
	["trap_detonate"] = true,
	["trap_ice"] = true,
	["trap_p1"] = true,
	["trap_p2"] = true,
	["trap_p3"] = true,
	["trap_p4"] = true,
	["twohand_staff_p1"] = true,
	["twohand_staff_p2"] = true,
	["twohand_staff_p3"] = true,
	["twohand_staff_p4"] = true,
	["twohand_sword_p1"] = true,
	["twohand_sword_p2"] = true,
	["twohand_sword_p3"] = true,
	["twohand_sword_p4"] = true,
}
local baselineJobs = { warrior = true, scout = true, archer = true, mage = true, healer = true }
function Policy.state(kind: string, id: string): string
	local values = if kind == "items" then Config.ContentRelease.items else Config.ContentRelease.jobs
	local override = values[id]
	if override == "public" or override == "test" then
		return override
	end
	if override ~= nil then
		return "test"
	end
	local baseline = if kind == "items" then baselineItems else baselineJobs
	return if (baseline :: { [string]: boolean })[id] then "public" else "test"
end
function Policy.item(id: string): boolean
	return Policy.state("items", id) == "public"
end
function Policy.job(id: string): boolean
	return Policy.state("jobs", id) == "public"
end
function Policy.catalog(catalog: any): any
	local result = {}
	for id, item in catalog do
		if Policy.item(id) then
			result[id] = item
		end
	end
	return result
end
function Policy.ids(ids: { string }, testAllowed: boolean): { string }
	local result: { string } = {}
	for i, id in ids do
		result[i] = if testAllowed or Policy.item(id) then id else ""
	end
	return result
end
return Policy
