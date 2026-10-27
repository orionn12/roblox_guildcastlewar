--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local fs = require("@lune/fs")
local rt = Runtime.new({ live = true, jobId = "room-revision" })
rt:mountProject("lobby.project.json")
local rep = rt.game.ReplicatedStorage
for _, name in { "ApprovedSets", "CastleMaterials", "CastleNature", "CastleFurniture", "CastleFurnitureDetailed" } do
	for _, model in R.deserializeModel(fs.readFile("assets/models/" .. name .. ".rbxm")) do
		model.Parent = rep.ArtAssets
	end
end
rt:runServerScript("Lobby")
local a, b, enemy = rt:addPlayer("GuildMember"), rt:addPlayer("Mercenary"), rt:addPlayer("Opponent")
rt:run(2)
local scripts = rt.game.ServerScriptService
local store = rt.requireInstance(scripts.Common.PlayerStore)
local comm = rt.requireInstance(scripts.Common.Communication)
store.update(a, function(d)
	d.lastBattleTeam = { id = "battle-123:red" }
end)
store.update(b, function(d)
	d.lastBattleTeam = { id = "battle-123:red" }
end)
store.update(enemy, function(d)
	d.lastBattleTeam = { id = "battle-123:blue" }
end)
assert(comm.canDeliver("public", a, enemy), "public reaches opponents and other lobby rooms")
assert(comm.canDeliver("team", a, b), "last battle mercenary remains an ally without guild membership")
assert(not comm.canDeliver("team", a, enemy), "opponent never receives allied text")
assert(comm.allyId(a) == "battle-123:red", "server profile restores previous team")
local channels = rt.game:GetService("TextChatService").TextChannels
local message = { TextSource = { UserId = a.UserId }, MessageId = "team-message", Text = "集合" }
assert(channels.Allies.ShouldDeliverCallback(message, { UserId = b.UserId }), "real channel allows former teammate")
assert(not channels.Allies.ShouldDeliverCallback(message, { UserId = enemy.UserId }), "real channel rejects enemy")
rt:run(0.2)
local relayed = false
for _, row in rt.published do
	if row.data.k == "t" and row.data.id == "battle-123:red" then
		relayed = true
	end
end
assert(relayed, "filtered allied text can reach the same team on another lobby server")
local before = #rt:remoteFired("CrossChat")
rt:deliverMessage("GuildChat_v1", { k = "t", id = "battle-123:red", n = "仲間", u = 999, t = "到着", j = "other" })
rt:run(0.2)
local after = rt:remoteFired("CrossChat")
assert(#after - before == 2, "cross-server allied text excludes the opponent")
local lobby = rt.workspace.Lobby
local layout = rt.requireInstance(rep.Shared.LobbyLayout)
assert(lobby.RedCarpet.CFrame.Position.Z + lobby.RedCarpet.Size.Z / 2 >= layout.PracticeCenter.Z - 30, "carpet always reaches the training entrance")
local ranks = {}
for i = 1, 12 do
	table.insert(ranks, { name = "Guild" .. i, color = { 100, 140, 180 }, points = i, symbol = 1 })
end
local world = rt.requireInstance(scripts.Lobby.LobbyWorld)
world.setRankBanners(ranks)
world.setRankBanners(ranks, true)
for _, folder in { lobby.RankBanners, lobby.WeeklyRankBanners } do
	for _, flag in folder:GetChildren() do
		local pos = flag:GetPivot().Position
		assert(pos.Z >= layout.HonorMinZ and pos.Z <= layout.HonorMaxZ and math.abs(pos.X) > 15, "honor flags stay in their own zone off the carpet")
	end
end
assert(layout.roomCenter(1).Z - 23 > layout.HonorMaxZ, "no guild room intrudes into the honor zone")
for i = 1, 16 do
	local banner = lobby["TeamRoomBanner" .. i]
	assert(banner:GetAttribute("TeamId") == "", "unassigned rooms stay empty")
	for _, p in banner:GetDescendants() do
		if p:IsA("TextLabel") and p.Name ~= "GuildName" then
			assert(p.Text ~= "🛡️", "empty room has no default guild crest")
		end
	end
	local room = lobby["FlagRoom" .. i]
	local tableCollider = room.ConversationSpace:FindFirstChild("FurnitureCollider", true)
	assert(tableCollider and tableCollider.CanCollide and tableCollider.Size.Magnitude > 10, "large imported tables have real collision")
end
a:LoadCharacterAsync()
local ctx = rt:createClient(a)
local camera = rt:require(ctx, rep.BattleClientModules.CameraController)
camera.start()
for _, roomIndex in { 1, 9 } do
	local center = lobby["FlagRoom" .. roomIndex]:GetAttribute("CutawayCenter")
	for _, x in { -31, -25, 0, 25, 31 } do
		local pos = center + R.Vector3.new(x, 3, 0)
		a.Character.HumanoidRootPart.CFrame = R.CFrame.new(pos)
		camera.setFocusImmediate(pos)
		rt:run(0.1)
		assert(lobby["FlagRoom" .. roomIndex].RoomCeiling.LocalTransparencyModifier == 1, "roof remains hidden at both room edges")
		for _, p in lobby["FlagRoom" .. roomIndex]:GetChildren() do
			if p.Name == "RoomDivider" then
				assert(math.abs(p.LocalTransparencyModifier - 0.7) < 0.001, "walls remain stable across the room")
			end
		end
	end
end
local travel = rt:require(ctx, rep.ClientCommon.TravelScreen)
travel.start()
travel.show()
travel.show()
local count = 0
for _, child in a.PlayerGui:GetChildren() do
	if child.Name == "TravelHint" then
		count += 1
	end
end
assert(count == 1, "only one random travel illustration exists")
local castle = R.Instance.new("Folder")
castle.Name, castle.Parent = "Castle", rt.workspace
rt.requireInstance(rep.Shared.Net).event("TravelScreen"):FireClient(a, true, 121335238701774)
rt.requireInstance(rep.Shared.Net).event("BattleState"):FireClient(a, { phase = "running" })
rt:run(0.1)
assert(travel.visible(), "late battle state cannot erase an outgoing return illustration")
travel.clear()
local policy = rt.requireInstance(rep.Shared.VoicePolicy)
assert(
	policy.valid("team") and not policy.valid("near") and not policy.valid("guild") and not policy.valid("alliance"),
	"voice cannot switch to public or guild routes"
)
local originalCount = 120
local progression = rt.requireInstance(rep.Shared.Progression)
assert(#progression.MarkSymbols == originalCount * 2, "guild emblems doubled with old numeric IDs intact")
local reserved = world.buildRoom({ kind = "private", key = "test", pin = "1234" })
assert(reserved:GetAttribute("RoomKind"), "private room identity exists")
assert(comm.canDeliver("team", a, enemy), "public and allies are the same audience inside a private room")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS room edges, stable cutaway, empty flags, honor court, colliding tables, travel deduplication and three-channel audience")
