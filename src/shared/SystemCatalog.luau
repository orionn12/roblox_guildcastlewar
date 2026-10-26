--!strict
local Equipment = require("./SystemEquipment")
local Weapons = require("./Data/Weapons")
local Passives = require("./Data/Passives")
local items: Equipment.Catalog = {}
for _, w in Weapons.list do
	assert(w.system, "技には系統が必要")
	items[w.id] = { id = w.id, kind = "active", system = w.system :: string }
end
for _, p in Passives.list do
	items[p.id] = { id = p.id, kind = "passive", system = p.system }
end
return items
