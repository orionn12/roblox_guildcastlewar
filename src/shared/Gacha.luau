--!strict
local Config = require("./Config")
local Catalog = require("./SystemCatalog")
local Release = require("./ContentRelease")
local Economy = require("./SystemEconomy")
local Weapons = require("./Data/Weapons")
local Passives = require("./Data/Passives")
local Equipment = require("./SystemEquipment")
export type PoolEntry = { id: string, name: string, kind: Equipment.Kind, rarity: number, weight: number, system: string, jobs: { string } }
export type Wallet = { free: number, paid: number }
export type RollResult = { id: string, duplicate: boolean, points: number }
export type CatalogEntry = { id: string, name: string, kind: Equipment.Kind | "job", cost: number, system: string?, jobs: { string }? }
local Gacha = {}
function Gacha.pool(): { PoolEntry }
	local result: { PoolEntry } = {}
	for _, entry in Economy.catalog(Release.catalog(Catalog)) do
		local item = if entry.kind == "active" then Weapons.byId[entry.id] else Passives.byId[entry.id]
		table.insert(result, { id = entry.id, name = item.name, kind = entry.kind, rarity = 1, weight = 1, system = entry.system, jobs = entry.jobs })
	end
	return result
end
function Gacha.probabilities(pool: { PoolEntry }): { { id: string, name: string, percent: number } }
	local result = {}
	local total = 0
	for _, entry in pool do
		total += entry.weight
	end
	if total <= 0 then
		return result
	end
	for _, entry in pool do
		local percent = entry.weight / total * 100
		table.insert(result, { id = entry.id, name = entry.name, percent = percent })
	end
	return result
end
function Gacha.roll(pool: { PoolEntry }, owned: { [string]: boolean }, random: () -> number): RollResult
	assert(#pool > 0, "採用品目がない")
	local value = random()
	assert(value >= 0 and value < 1 and value == value, "不正な抽選値")
	local total = 0
	for _, entry in pool do
		total += entry.weight
	end
	local current = value * total
	local picked = pool[#pool]
	for _, entry in pool do
		current -= entry.weight
		if current < 0 then
			picked = entry
			break
		end
	end
	local duplicate = owned[picked.id] == true
	return { id = picked.id, duplicate = duplicate, points = if duplicate then Config.Gacha.DuplicatePoints else 0 }
end
function Gacha.spend(wallet: Wallet, amount: number): (boolean, number, number)
	if amount ~= amount or amount < 0 or amount > wallet.free + wallet.paid then
		return false, 0, 0
	end
	local free = math.min(wallet.free, amount)
	local paid = amount - free
	wallet.free -= free
	wallet.paid -= paid
	return true, free, paid
end
function Gacha.catalog(): { CatalogEntry }
	local result: { CatalogEntry } = {}
	for _, entry in Gacha.pool() do
		table.insert(
			result,
			{ id = entry.id, name = entry.name, kind = entry.kind, cost = Config.Gacha.ExchangeGachaItemCost, system = entry.system, jobs = entry.jobs }
		)
	end
	table.insert(result, { id = "job_healer", name = "ヒーラー", kind = "job", cost = Config.Gacha.ExchangeHealerCost })
	return result -- 未設計の拡張職は販売しない。
end
function Gacha.catalogEntry(id: string): CatalogEntry?
	for _, entry in Gacha.catalog() do
		if entry.id == id then
			return entry
		end
	end
	return nil
end
return Gacha
