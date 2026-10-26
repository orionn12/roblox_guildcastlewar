--!strict
local Panel = require(game:GetService("ReplicatedStorage").ClientCommon.LoadoutPanel)
local State = require(script.Parent.State)
return {
	open = function(screen: ScreenGui)
		Panel.open(screen, State)
	end,
}
