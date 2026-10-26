--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local common = rt.game.ServerScriptService.Common
rt.requireInstance(shared.Net).setup()
local store = rt.requireInstance(common.PlayerStore)
local loadout = rt.requireInstance(shared.Loadout)
local settings = rt.requireInstance(shared.Settings)
local practice = rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyPractice)
local combat = rt.requireInstance(common.CombatService)
local player = rt:addPlayer("PracticeOrder")
local data = assert(store.load(player))
local equipped = assert(loadout.starterKit("warrior"))
data.job, data.activeSet = "warrior", 1
data.loadouts.warrior = equipped
data.equipmentSets[1] = { job = "warrior", loadout = equipped }
for _, ids in { equipped.actives, equipped.passives } do
	for _, id in ids do
		data.items[id] = true
	end
end
data.settings = settings.sanitize({ buttonOrder = { 4, 2, 3, 1 } })
local root = roblox.Instance.new("Folder")
root.Name, root.Parent = "Lobby", rt.workspace
practice.start(root)
player:LoadCharacterAsync()
player.Character:PivotTo(roblox.CFrame.new(rt.requireInstance(shared.LobbyLayout).PracticeCenter + roblox.Vector3.new(0, 3, 0)))
rt:run(0.6)
local entity = assert(combat.entityOf(player))
assert(entity.actives[1] == equipped.actives[4] and entity.actives[4] == equipped.actives[1], "entry uses the saved battle button order")
store.update(player, function(d)
	d.settings.buttonOrder = { 2, 1, 4, 3 }
end)
rt:run(0.1)
assert(entity.actives[1] == equipped.actives[2] and entity.actives[3] == equipped.actives[4], "changing assignment takes effect without leaving practice")
local before = entity.actives
store.update(player, function(d)
	d.settings.volume = 0.75
	d.points += 1
end)
rt:run(0.1)
assert(entity.actives == before, "unrelated settings and profile updates do not replace the practice loadout")
practice.stop()
assert(combat.entityOf(player) == nil, "leaving practice unregisters the player")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS practice button order: saved assignment, live reassignment, unrelated updates and cleanup")
