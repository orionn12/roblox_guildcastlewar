--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "guild-record" })
rt:mountProject("lobby.project.json")
rt.requireInstance(rt.game:GetService("ReplicatedStorage").Shared.Net).setup()
local scripts = rt.game:GetService("ServerScriptService")
local lobby = scripts.Lobby
local service = rt.services.DataStoreService
local ordered = service.GetOrderedDataStore
local rankReads = 0
service.GetOrderedDataStore = function(self, name)
	local handle = ordered(self, name)
	local sorted = handle.GetSortedAsync
	handle.GetSortedAsync = function(store, ...)
		if name == "GuildRanking_v1" then
			rankReads += 1
		end
		return sorted(store, ...)
	end
	return handle
end
local guilds = rt.requireInstance(scripts.Common.GuildStore)
local p = rt:addPlayer("RoomRecord")
local ok, guild = guilds.create(p.UserId, p.Name, "戦績のギルド", 2)
assert(ok and guild, "戦績掲示用のギルドを作る")
assert(guilds.addResult(guild.id, { xp = 10, won = true, captures = 2, points = 120 }, "room-first"))
local rooms = rt.requireInstance(lobby.RoomService)
local world = rt.requireInstance(lobby.LobbyWorld)
local room = { kind = "guild", guildId = guild.id, key = "g_" .. guild.id, accessCode = "test", privateServerId = "test", createdAt = 1 }
rooms.setCurrentForTest(room)
local root = world.buildRoom(room)
local record = rooms.stateFor(p).guildRecord
assert(record.wins == 1 and record.captures == 2 and record.rank == 1, "保存済みの勝利/占領/順位")
world.setRoomRecord(record)
assert(
	root.GuildRecordBoard:FindFirstChild("RecordScreen") and root.GuildRecordBoard.RecordScreen.RecordDisplay,
	"single integrated monitor replaces separate signs"
)
assert(not root.GuildRecordBoard:FindFirstChild("Sign", true), "no old three-board signs remain")
local rep = rt.game:GetService("ReplicatedStorage")
local wt = rt.requireInstance(rep.Shared.WorldText)
local label = root.GuildRecordBoard:FindFirstChild("Record1", true):FindFirstChildWhichIsA("TextLabel", true)
assert(label:GetAttribute("LocKey") == "room.recordWins" and wt.decode(label:GetAttribute("LocArgs")).n == "1", "建物の掲示も正しい勝利数")
local ctx = rt:createClient(p)
local client = rt.game:GetService("StarterPlayer").StarterPlayerScripts.LobbyClient
local state = rt:require(ctx, client.State)
state.profile = { room = rooms.stateFor(p), userId = p.UserId }
assert(rankReads == 1, "人数分の順位取得をせず部屋でキャッシュ")
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local screen = ui.screen("RoomRecordTest")
rt:require(ctx, client.RoomPanel).open(screen)
assert(screen:FindFirstChild("RoomCaptures", true).Text:find("2回", 1, true), "画面の正しい部品に占領数")
assert(guilds.addResult(guild.id, { xp = 10, won = true, captures = 1, points = 100 }, "room-next"))
rt:run(61)
record = rooms.guildRecord()
assert(rankReads == 2, "1分後にだけ順位を再取得")
world.setRoomRecord(record)
state.profile.room = rooms.stateFor(p)
state.Changed:Fire("profile")
rt:run(0.2)
assert(record.wins == 2 and record.captures == 3, "1分キャッシュ更新後に新しい戦績")
assert(screen:FindFirstChild("RoomWins", true).Text:find("2回", 1, true), "開いたまま戦績更新")
rooms.setCurrentForTest({ kind = "private", key = "private" })
assert(rooms.guildRecord() == nil and rooms.stateFor(p).guildRecord == nil, "私室にはギルド戦績を出さない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ ギルドルームの戦績・世界掲示/画面の値・期間更新・私室非表示 OK")
