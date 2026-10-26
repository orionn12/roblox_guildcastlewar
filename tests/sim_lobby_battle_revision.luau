--!strict
-- User feedback: room equipment validation, earned payout on leave, owner respawn.
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "feedback-persistence" })
rt.services.RunService.IsStudio = function()
	return true
end
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local config = rt.requireInstance(shared.Config)
config.Match.DurationSeconds = 120
config.Match.ResultSeconds = 0.2
local net = rt.requireInstance(shared.Net)
net.setup()
local common = rt.game.ServerScriptService.Common
local store = rt.requireInstance(common.PlayerStore)
local combat = rt.requireInstance(common.CombatService)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
match.start()
rt.requireInstance(common.EquipmentService).start(function()
	return match.getPhase() == "rooms"
end)
local owner, peer = rt:addPlayer("Owner"), rt:addPlayer("Peer")
rt:run(14)
assert(match.getPhase() == "running", "Match starts")
local request = net.func("EquipmentRequest")
assert(not request.OnServerInvoke(owner, "setJob", "mage").ok, "Live equipment edits are rejected")
local initial = store.get(owner).gold.free
assert(match.setSymbolHpForTest(1))
assert(match.hitSymbolForTest(owner, 1))
assert(match.getOwner() == owner:GetAttribute("GuildId"), "Capture changes owner to player team")
local _, built = match.getMap()
assert(built.folder:FindFirstChild("OwnerRespawnFlag", true), "actual side respawn position has a flag")
assert(not built.folder:FindFirstChild("PlazaFloor", true), "obsolete northern respawn room is removed")
owner:LoadCharacterAsync()
rt:run(0.4)
do
	-- 2026-10-20 会社：城主の復活は象徴から3マスほど横（北の小部屋ではない）
	local pos = owner.Character:GetPivot().Position
	local dx = math.abs(pos.X - built.symbolPosition.X)
	local dz = math.abs(pos.Z - built.symbolPosition.Z)
	assert(dx >= 2 * 40 - 8 and dx <= 4 * 40 + 8 and dz <= 20, `Owner respawns about 3 cells beside the symbol ({dx}, {dz})`)
end
local entity = combat.entityOf(owner)
entity.contribution.damage += 400
for _ = 1, 20 do
	entity.contribution.moved += 25
	rt:run(1)
end
local earned = store.get(owner).gold.free - initial
assert(earned >= 100, "Contribution while holding castle accrues money before the result")
assert(store.release(owner), "Early leave persists earned cash")
local restored = store.load(owner)
assert(restored.gold.free - initial >= earned, "Early leave never removes earned money")
assert(restored.stats.matches == 1 and restored.stats.wins == 0, "Early leave counts one loss")
assert(restored.lastResult.reason == "leftEarly" and not restored.lastResult.won, "Early exit result is a loss")
local received = restored.gold.free
assert(store.release(owner))
restored = store.load(owner)
assert(restored.gold.free == received and restored.stats.matches == 1, "Repeat release is idempotent")
-- Keep the leaving player out of the result participants.
rt:removePlayer(owner)
rt:run(0.2)
assert(match.setRemaining(1))
rt:run(2)
assert(match.getPhase() == "rooms", "Post-match common room starts")
local state = request.OnServerInvoke(peer, "getState")
assert(state.ok and #state.profile.equipmentSets == 3, "Room editor retains three sets")
rt:run(1)
assert(request.OnServerInvoke(peer, "setJob", "mage").ok, "Room job change succeeds")
store.update(peer, function(d)
	d.items.staff_wind = true
end)
rt:run(1)
assert(request.OnServerInvoke(peer, "equip", { kind = "active", slot = 1, item = "staff_wind" }).ok, "New owned skill can be equipped in room")
local data = store.get(peer)
assert(data.equipmentSets[data.activeSet].loadout.actives[1] == "staff_wind", "Skill is written to active persistent set")
rt:run(1)
assert(request.OnServerInvoke(peer, "equip", { kind = "active", slot = 2, item = "staff_wind" }).ok, "Compatible slot swap succeeds")
local swapped = request.OnServerInvoke(peer, "getState").profile.loadout
assert(swapped.actives[2] == "staff_wind" and swapped.actives[1] == "", "New slot and explicit empty slot survive profile rebuilding")
rt:run(1)
assert(not request.OnServerInvoke(peer, "equip", { kind = "active", slot = 1, item = "sword_slash" }).ok, "Job incompatible skill rejected")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS room sets, early-leave money/loss/idempotency, owner-room respawn")
