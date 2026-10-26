--!strict
-- Ally voice is routed entirely by the server. No local spatial listener or channel selector.
local Locale = require(game:GetService("ReplicatedStorage").Shared.Locale)
local Ui = require(script.Parent.Ui)
local Voice = {}
function Voice.start() end
function Voice.buttons(parent: Instance, order: number)
	Ui.text(parent, Locale.t("voice.title"), { LayoutOrder = order, TextSize = 15 })
	Ui.text(parent, Locale.t("voice.allyOnly"), { LayoutOrder = order + 1, TextSize = 14, TextWrapped = true, Size = UDim2.new(1, 0, 0, 64) })
end
return Voice
