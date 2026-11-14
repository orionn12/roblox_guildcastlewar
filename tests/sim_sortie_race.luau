--!strict
-- 11/14 Claude（A/B実機v164/v170）：Bが出撃して戦場を作っている数秒の間にAが出撃すると、
-- Aは名簿にまだない戦場を見つけられず、自分の待合から別の戦場が作られた（2人が1人ずつの戦場に分かれた）。
-- 待合から新しい戦場を作る前に、受付中の戦場ができていればそこへ入れる。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "sortie-race" })
rt:mountProject("lobby.project.json")
local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
rt:runServerScript("Lobby")
local solo, member = rt:addPlayer("Solo"), rt:addPlayer("Member")
rt:run(1)
local common = rt.game.ServerScriptService.Common
local store, guilds, bridge = rt.requireInstance(common.PlayerStore), rt.requireInstance(common.GuildStore), rt.requireInstance(common.MatchBridge)
local function req(p, action, payload)
	local result = rt:invokeServer("LobbyRequest", p, action, payload)
	rt:run(2.1)
	return result
end
assert(req(solo, "chooseStarter", "warrior").ok, "solo starter")
assert(req(member, "chooseStarter", "warrior").ok, "member starter")
local ok, guild = guilds.create(member.UserId, member.Name, "競合の検査", 1)
assert(ok, "create guild")
store.update(member, function(d)
	d.guildId, d.guildIds = guild.id, { guild.id }
end)
-- Soloの戦場を予約している間（実機では数秒）に、Memberが出撃する
local teleport = rt.services.TeleportService
local reserve = teleport.ReserveServer
local injected = false
local memberResult: any = nil
teleport.ReserveServer = function(self, ...)
	if not injected then
		injected = true
		memberResult = rt:invokeServer("LobbyRequest", member, "sortie")
	end
	return reserve(self, ...)
end
assert(req(solo, "sortie").ok, "solo deploys")
rt:run(12)
assert(injected and memberResult and memberResult.ok, "member deploys while the first battle is being created")
local battles = bridge.listBattles()
local codes: { [string]: boolean } = {}
for _, t in rt.teleports do
	codes[t.accessCode] = true
end
local distinct = 0
for _ in codes do
	distinct += 1
end
assert(#battles == 1, ("近い時刻の出撃で戦場を2つに分けない（戦場 %d）"):format(#battles))
assert(distinct == 1, "2人とも同じ戦場へ移る")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS sortie race: a deploy during battle creation joins that battle instead of opening another")
