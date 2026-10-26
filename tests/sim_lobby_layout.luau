--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:run(1, 0.1)
local lobby = rt.workspace.Lobby
local spawn = lobby:FindFirstChildOfClass("SpawnLocation")
local gate = lobby.FlagEntrances.FlagEntrance1.Base
assert(spawn.CFrame.Position.Z > 0 and gate.CFrame.Position.Z < -100, "南に出現し、北端から出撃")
assert(lobby:FindFirstChild("RedCarpet") and lobby:GetAttribute("CastleInterior"), "赤い絨毯の城内ロビー")
assert(#lobby.RankBanners:GetChildren() == 0, "ランキングが空なら無地の旗も立てない")
local layout = rt.requireInstance(rt.game:GetService("ReplicatedStorage").Shared.LobbyLayout)
local roblox = require("@lune/roblox")
for i = 1, 16 do
	local room = lobby:FindFirstChild("FlagRoom" .. i)
	assert(room and room:GetAttribute("RoomSize").Z >= 40, "広めの個室")
	assert(room:GetAttribute("Center") == layout.roomCenter(i), "復活と建築の座標が一致")
	assert(room:FindFirstChild("SidePassage") == nil, "縦の長い通路は撤去（#173）")
	assert(room:FindFirstChild("RoomCarpetPath"), "大広間から部屋までの赤い絨毯（#173）")
	assert(room.ConversationSpace:FindFirstChild("SofaCushion") and room.ConversationSpace:FindFirstChild("LoungeSeat"), "座れるソファ")
	assert(room:FindFirstChild("FlowerVase"), "個室に花瓶")
	local center = layout.roomCenter(i)
	local entrance = layout.roomEntrance(i)
	local side = if center.X < 0 then -1 else 1
	assert(entrance.Z == center.Z, "入口は部屋の正面")
	-- 大広間からまっすぐ部屋へ（曲がらない）
	local path = {
		roblox.Vector3.new(0, 3, entrance.Z),
		roblox.Vector3.new(side * 105, 3, entrance.Z),
	}
	for j = 1, #path - 1 do
		assert(not rt.workspace:Raycast(path[j], path[j + 1] - path[j]), "大広間→通路→個室の経路を塞がない")
		for _, offset in { -1.2, 1.2 } do
			assert(
				not rt.workspace:Raycast(path[j] + roblox.Vector3.new(0, 0, offset), path[j + 1] - path[j]),
				"体の幅を含めて家具や柱が入口を塞がない"
			)
		end
	end
	if i % 8 ~= 0 then
		assert(layout.roomCenter(i + 1).Z - center.Z - room:GetAttribute("RoomSize").Z >= 12, "上下に部屋の余白")
	end
	local flag = lobby:FindFirstChild("TeamRoomBanner" .. i)
	assert(flag and math.abs(flag:GetPivot().Position.X) < 64, "旗は大広間から見える入口側")
end
-- #171・#172：外壁は高く、外側にも城の棟と地面があり、端から空が見えない
local tallest = 0
for _, w in lobby:GetChildren() do
	if w.Name == "OuterWall" then
		tallest = math.max(tallest, w.Size.Y)
	end
end
assert(tallest == 24, "外壁が高い")
local ext = lobby:FindFirstChild("CastleExterior")
assert(
	ext
		and ext:FindFirstChild("CastleWing")
		and not ext:FindFirstChild("WingRoof")
		and not ext:FindFirstChild("LobbyTower")
		and ext:FindFirstChild("CourtyardGround"),
	"外壁の外にも城の棟・屋根・塔・地面"
)
local wings = 0
for _, w in ext:GetChildren() do
	if w.Name == "CastleWing" then
		wings += 1
	end
end
assert(wings == 4, "東西南北を城の棟で囲む")
assert(lobby.PracticeRoom:GetAttribute("Center") == layout.PracticeCenter, "かかしを専用室に配置")
assert(lobby.PracticeRoom:FindFirstChild("DoorArch"), "練習室への入口")
local world = rt.requireInstance(rt.game:GetService("ServerScriptService").Lobby.LobbyWorld)
local entries = {}
for i = 1, 13 do
	table.insert(entries, { name = "Guild" .. i, color = { 120, 80, 180 }, symbol = 1 })
end
world.setFlagRooms({ { id = "guild-test", name = "Entrance Guild", color = { 120, 80, 180 } } })
assert(lobby.TeamRoomBanner1:GetAttribute("TeamId") == "guild-test", "入口にギルドを割当")
local nameShown = false
for _, item in lobby.TeamRoomBanner1:GetDescendants() do
	if item:IsA("TextLabel") and item.Name == "GuildName" and item.Text == "Entrance Guild" then
		nameShown = true
	end
end
assert(nameShown, "入口の旗にギルド名")
world.setRankBanners(entries)
assert(#lobby.RankBanners:GetChildren() == 12, "ランキングは通路脇の上位12旗")
local positions = {}
for _, flag in lobby.RankBanners:GetChildren() do
	local p = flag:GetPivot().Position
	assert(math.abs(p.X) >= 15 and p.Z >= -221 and p.Z <= -174, "通路脇に配置: " .. tostring(p))
	table.insert(positions, p)
end
for i = 1, #positions do
	for j = i + 1, #positions do
		assert((positions[i] - positions[j]).Magnitude > 14, "旗が重ならず十分な間隔がある")
	end
end
world.setRankBanners({ entries[1], entries[2] })
assert(#lobby.RankBanners:GetChildren() == 2, "順位対象が減ると余った旗を撤去")
world.setRankBanners(entries, true)
assert(#lobby.WeeklyRankBanners:GetChildren() == 6, "週間は訓練室手前の上位6本")
local sides = { left = 0, right = 0 }
for _, flag in lobby.WeeklyRankBanners:GetChildren() do
	local p = flag:GetPivot().Position
	assert(math.abs(p.X) >= 15 and math.abs(p.Z + 182) < 2, "訓練室への中央通路を塞がない: " .. tostring(p))
	local prompt = flag:FindFirstChild("RankInspect", true)
	assert(prompt and prompt:GetAttribute("RankingWeekly"), "旗から週間功績の説明を開ける")
	if p.X < 0 then
		sides.left += 1
	else
		sides.right += 1
	end
end
assert(sides.left == 3 and sides.right == 3, "週間旗は中央通路の両側へ")
world.setRankBanners({}, true)
assert(#lobby.WeeklyRankBanners:GetChildren() == 0, "週間対象なしは撤去")
assert(#lobby.RankBanners:GetChildren() == 2, "週間更新は総合旗を変更しない")
assert(not lobby:FindFirstChild("WeeklyRankingSigns"), "不要な週間ランキング看板を撤去")
assert(not lobby.Practice:FindFirstChild("Sign"), "不要な練習場の文字看板を撤去")
for _, model in lobby.Practice:GetChildren() do
	if model:IsA("Model") then
		local cf, size = model:GetBoundingBox()
		assert(cf.Position.Y - size.Y / 2 >= 0.25, "かかしの足元が床に埋まらない")
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ ロビー北門・12旗・順位減少・かかし接地のテスト OK")
