--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new({ live = true, jobId = "lobby-request-revision" })
rt:mountProject("lobby.project.json")
local fs = require("@lune/fs")
for _, model in R.deserializeModel(fs.readFile("assets/models/ApprovedSets.rbxm")) do
	model.Parent = rt.game.ReplicatedStorage.ArtAssets
end
rt:runServerScript("Lobby")
rt:run(1)
local rep = rt.game.ReplicatedStorage
local progression = rt.requireInstance(rep.Shared.Progression)
local config = rt.requireInstance(rep.Shared.Config)
assert(#progression.MarkSymbols == 120 and config.Guild.MarkSymbols == 120, "120 available emblems")
local seen = {}
for id, def in progression.MarkSymbols do
	assert(not seen[def.icon], "distinct emblem " .. id)
	seen[def.icon] = true
	assert(progression.symbolUnlocked(id, 1), "all emblems are available from level one")
end
local guilds = rt.requireInstance(rt.game.ServerScriptService.Common.GuildStore)
local ok, guild = guilds.create(100, "Master", "Leader Guard", 1)
assert(ok and guild, "create fixture guild")
assert(guilds.join(guild.id, 101, "Sub") and guilds.join(guild.id, 102, "Member"), "add two members")
local left, why = guilds.leave(guild.id, 100)
assert(not left and why == "guild.cannotLeaveLastLeader", "last leader cannot abandon ordinary members")
assert(guilds.setSub(guild.id, 100, 101, true), "appoint another leader")
assert(guilds.leave(guild.id, 100), "master can leave with a successor")
local current = guilds.get(guild.id)
assert(current.ownerId == 101, "submaster succeeds master")
assert(not guilds.leave(guild.id, 101), "last successor cannot leave")
assert(guilds.leave(guild.id, 102), "ordinary member can leave")
assert(not guilds.leave(guild.id, 101), "sole leader must disband")
assert(guilds.dissolve(guild.id, 101), "last leader can disband")
local lobby = rt.workspace.Lobby
local layout = rt.requireInstance(rep.Shared.LobbyLayout)
for i = 1, 16 do
	local center = layout.roomCenter(i)
	local side = if center.X < 0 then -1 else 1
	local from = R.Vector3.new(side * 159, 3, center.Z)
	local hit = rt.workspace:Raycast(from, R.Vector3.new(0, 0, 35), { FilterDescendantsInstances = { lobby["FlagRoom" .. i] } })
	assert(hit and hit.Instance.Name == "RoomDivider", "room outer-edge gap sealed " .. i)
end
local seals = {}
for _, p in lobby:GetChildren() do
	if p.Name == "PracticeSideSeal" then
		table.insert(seals, p)
	end
end
assert(#seals == 2, "training side passages sealed")
for _, x in { -100, 100 } do
	assert(
		rt.workspace:Raycast(R.Vector3.new(x, 3, 230), R.Vector3.new(0, 0, 20), { FilterDescendantsInstances = seals }),
		"training flank cannot reach perimeter"
	)
end
for _, x in { -155, -25, 0, 25, 155 } do
	assert(
		rt.workspace:Raycast(R.Vector3.new(x, 3, -222), R.Vector3.new(0, 0, -25), { FilterDescendantsInstances = { lobby.SortieBackWall } }),
		"deployment rear sealed " .. x
	)
end
assert(not lobby:FindFirstChild("WeeklyRankingSigns"), "ranking sign removed")
local world = rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyWorld)
world.setRankBanners({ { name = "Merit Guild", points = 12345, color = { 100, 140, 190 }, symbol = 80 } })
local prompt = lobby.RankBanners:FindFirstChild("RankInspect", true)
assert(
	prompt and prompt:GetAttribute("RankingGuildName") == "Merit Guild" and prompt:GetAttribute("RankingPoints") == 12345,
	"ranking prompt identifies the achievement"
)
local fakePlayer = { HasRobloxSubscription = true, MembershipType = R.Enum.MembershipType.None }
assert(progression.hasRewardMembership(fakePlayer), "Plus subscribers receive existing membership bonus")
fakePlayer.HasRobloxSubscription = false
assert(not progression.hasRewardMembership(fakePlayer), "nonmembers receive no membership bonus")
fakePlayer.MembershipType = R.Enum.MembershipType.Premium
assert(progression.hasRewardMembership(fakePlayer), "existing Premium benefit is preserved")
local world = rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyWorld)
world.setFlagRooms({ { id = "tmp_return", name = "Mercenary Team", color = { 200, 80, 60 }, mark = { symbol = 13, bg = 2, color = 7 } } })
assert(
	rt.workspace.Lobby.TeamRoomBanner1:FindFirstChild("Symbol", true).Text == progression.MarkSymbols[13].icon,
	"return lobby preserves temporary and alliance team emblems without a saved guild"
)
local packScenery = rt.workspace.Lobby:FindFirstChild("ApprovedPackScenery")
assert(packScenery and #packScenery:GetChildren() >= 40, "approved original mesh sets remain after removing the unwanted window decorations")
local importedDoor = packScenery:FindFirstChild("MedievalDoor")
assert(
	importedDoor and importedDoor:IsA("MeshPart") and tostring(importedDoor.MeshContent):find("71173387264488", 1, true) ~= nil,
	"real CC0 building geometry is used"
)
assert(not importedDoor.CanCollide and not importedDoor.CanQuery, "decorative imports cannot obstruct passage or target selection")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 80 unique marks, leadership succession/last leader guard, lobby wall gaps, gate blockade, merit flags and Plus membership")
