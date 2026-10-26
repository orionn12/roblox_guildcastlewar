--!strict
-- 2026-10-14会社決定の5職・10系統。技/パッシブの採用表とは分離する。
export type Job = { id: string, systems: { string } }
local list: { Job } = {
	{ id = "warrior", systems = { "onehand_sword", "twohand_sword" } },
	{ id = "scout", systems = { "dagger", "stealth" } },
	{ id = "archer", systems = { "bow", "trap" } },
	{ id = "mage", systems = { "onehand_staff", "twohand_staff" } },
	{ id = "healer", systems = { "prayer", "scripture" } },
}
local byId: { [string]: Job } = {}
local systemJobs: { [string]: { string } } = {}
for _, job in list do
	byId[job.id] = job
	for _, system in job.systems do
		systemJobs[system] = systemJobs[system] or {}
		table.insert(systemJobs[system], job.id)
	end
end
return { list = list, byId = byId, systemJobs = systemJobs, defaultJob = "warrior" }
