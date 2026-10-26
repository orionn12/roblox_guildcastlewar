--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:addPlayer("FurnitureViewer")
rt:run(1)
local lobby = rt.workspace.Lobby
for _, p in lobby.CastleExterior:GetDescendants() do
	if p:IsA("BasePart") and p.Name == "CastleWing" then
		assert(
			math.abs(p.CFrame.Position.X) > p.Size.X / 2 + 38 or math.abs(p.CFrame.Position.Z - 330) > p.Size.Z / 2 + 30,
			"outer building never covers training room"
		)
	end
end
for i = 1, 16 do
	local room = lobby["FlagRoom" .. i]
	assert(room.RoomCarpet.Color.R > room.RoomCarpet.Color.G * 3, "guild lounge has a red full-room carpet")
	assert(room:FindFirstChild("RoundTableSpace") and room:FindFirstChild("VasePedestal", true), "round table and pedestal vases furnish the room")
	local lounge = room.ConversationSpace
	local tablePart = lounge:FindFirstChild("CoffeeTable")
	assert(tablePart, "simulation uses the same fallback furniture layout")
	for _, seat in lounge:GetChildren() do
		if seat:IsA("Seat") then
			assert((seat.CFrame.Position - tablePart.CFrame.Position).Magnitude < 9, "sofa and both chairs are close to the table")
		end
	end
end
local shared = rt.game.ReplicatedStorage.Shared
local progression = rt.requireInstance(shared.Progression)
assert(rt.requireInstance(shared.Config).Guild.MarkSymbols == 240 and #progression.MarkSymbols == 240, "all doubled emblem choices exist")
local symbols = {}
for id = 1, 240 do
	local label = R.Instance.new("TextLabel")
	rt.requireInstance(shared.GuildMarkVisual).apply(label, id)
	local key = ""
	for _, rune in label.Heraldry:GetChildren() do
		key ..= tostring(rune.Size.X.Scale)
	end
	assert(not symbols[key], "font-independent border stays distinct for every mark")
	symbols[key] = true
end
local world = rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyWorld)
world.setRankBanners({ { name = "Gold <Guild>", color = { 200, 60, 60 }, symbol = 1, points = 100 } })
-- Banner name labels are inspected by their RichText property to avoid relying on an art-part name.
local gold = false
for _, label in lobby.RankBanners:GetDescendants() do
	if label:IsA("TextLabel") and label.RichText and label.Text:find("#FFD249", 1, true) then
		gold = label.Text:find("&lt;Guild&gt;", 1, true) ~= nil
	end
end
assert(gold, "ranking number is gold, without a dot, and guild names are safely escaped")
local props = R.Instance.new("Folder")
props.Parent = rt.workspace
rt.requireInstance(rt.game.ServerScriptService.Common.WorldStyle).fountain(props, R.Vector3.new(0, 0, 0))
local fountain = props.CastleFountain
local spray = fountain:FindFirstChild("FountainSpray", true)
assert(spray.Enabled and spray.Rate >= 40, "fountain continuously sprays water")
assert(
	fountain.FountainCollider.CanCollide and fountain.FountainCollider.CanQuery and fountain.FountainCollider.Size.Y >= 7,
	"fountain blocks movement and chest-height projectiles"
)
local params = {}
params.FilterType, params.FilterDescendantsInstances = R.Enum.RaycastFilterType.Include, { props }
assert(rt.workspace:Raycast(R.Vector3.new(-10, 3, 0), R.Vector3.new(20, 0, 0), params), "fountain cuts the attack line")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS compact furnishings, open training room, red carpets, 240 marks, gold ranks and solid flowing fountain")
