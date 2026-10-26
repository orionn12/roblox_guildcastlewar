-- 名簿/ルーム情報が失われた予約ロビーを通常ロビーとして開放しない。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, privateServerId = "missing-reservation", jobId = "missing-roster" })
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:run(15)
local player = rt:addPlayer("UnknownReservation")
rt:run(2)
local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
local redirected = false
for _, teleport in rt.teleports do
	if table.find(teleport.players, player.Name) and teleport.placeId == config.LobbyPlaceId then
		redirected = true
	end
end
assert(redirected, "名簿を取得できない予約ロビーは一般ロビーへ送る")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS missing reserved lobby roster: redirect to ordinary lobby")
