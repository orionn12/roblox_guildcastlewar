--!strict
local Runtime = require("./sim/Runtime")
local process = require("@lune/process")
for _, kind in { process.args[1] or "guildRoom" } do
	local rt = Runtime.new()
	rt:mountProject("lobby.project.json")
	rt:runServerScript("Lobby")
	local shared = rt.game.ReplicatedStorage.Shared
	local config, layout = rt.requireInstance(shared.Config), rt.requireInstance(shared.AdminLayout)
	local owner = rt:addPlayer("Owner", function(player)
		player.UserId = config.AdminUserIds[1]
		player.GetJoinData = function()
			return {
				SourcePlaceId = if kind == "guildRoom" then config.LobbyPlaceId elseif kind == "initial" then 0 else config.BattlePlaceId,
				TeleportData = { fromTest = kind == "testReturn" },
			}
		end
	end)
	owner:LoadCharacterAsync()
	rt:run(1)
	local inside = layout.contains(owner.Character:GetPivot().Position)
	assert(inside == (kind == "initial" or kind == "testReturn"), "admin arrival destination: " .. kind)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end
print("PASS arrival: initial/test return enter admin room; guild room and normal battle return keep their own destination")
