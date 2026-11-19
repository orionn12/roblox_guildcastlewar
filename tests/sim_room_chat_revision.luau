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
-- 11/4 改定（4.7）：ロビーの文字チャットは全体・ギルドの2つ。全体はいまいる場所の全員、最初の送り先は全体
for _, p in { a, b, enemy } do
	p:SetAttribute("LobbyZone", "hall")
end
assert(comm.canDeliver("public", a, enemy), "大広間の全体チャットは前の試合の敵にも届く")
enemy:SetAttribute("LobbyZone", "room3")
assert(
	not comm.canDeliver("public", a, enemy) and not comm.canDeliver("public", enemy, a),
	"部屋の中と大広間の間では全体チャットは届かない"
)
b:SetAttribute("LobbyZone", nil)
assert(not comm.canDeliver("public", a, b), "場所が分からない人には届けない")
b:SetAttribute("LobbyZone", "hall")
assert(comm.allyId(a) == "battle-123:red", "server profile restores previous team")
local channels = rt.game:GetService("TextChatService").TextChannels
assert(channels.Public:GetAttribute("ChatDefault") == true, "ロビーの最初の送り先は全体")
assert(not channels:FindFirstChild("Allies"), "ロビーに味方チャットはない")
local message = { TextSource = { UserId = a.UserId }, MessageId = "public-message", Text = "集合" }
assert(channels.Public.ShouldDeliverCallback(message, { UserId = b.UserId }), "実チャンネル：同じ大広間の人へ届く")
assert(not channels.Public.ShouldDeliverCallback(message, { UserId = enemy.UserId }), "実チャンネル：部屋の中の人へは届かない")
local before = #rt:remoteFired("CrossChat")
rt:deliverMessage("GuildChat_v1", { k = "t", id = "battle-123:red", n = "仲間", u = 999, t = "到着", j = "other" })
rt:run(0.2)
local after = rt:remoteFired("CrossChat")
assert(#after == before, "別サーバーの味方チャットはロビーに届かない")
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
		if p:IsA("TextLabel") and p.Name == "GuildName" then
			-- 11/19 #411：空き部屋の旗の文字は見る人の言語で出す（日本語の「空き」を直接入れない）。
			assert(p:GetAttribute("LocKey") == "lobby.roomVacant", "vacant room banner text is localized per viewer")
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
assert(comm.canDeliver("public", a, enemy), "ギルド/個別ルームの全体チャットは部屋の全員に届く")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS room edges, stable cutaway, empty flags, honor court, colliding tables, travel deduplication and three-channel audience")
