--!strict
local State = require(script.Parent.State)
local TravelScreen = require(game.ReplicatedStorage.ClientCommon.TravelScreen)
local Sortie = {}
local requesting = false
function Sortie.start(_screen: ScreenGui?)
	if requesting then
		return
	end
	requesting = true
	TravelScreen.show()
	local result = State.request("sortie")
	if not result.ok then
		TravelScreen.clear()
	end
	requesting = false
end
return Sortie
