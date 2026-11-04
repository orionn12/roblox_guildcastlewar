--!strict
-- ボイスの届く範囲はサーバーが決める（戦場は味方、ロビーはいまいる場所の全員。大広間だけ距離つき）。切り替えはない。
local Locale = require(game:GetService("ReplicatedStorage").Shared.Locale)
local Ui = require(script.Parent.Ui)
local Voice = {}
function Voice.start() end
function Voice.buttons(parent: Instance, order: number)
	Ui.text(parent, Locale.t("voice.title"), { LayoutOrder = order, TextSize = 15 })
	Ui.text(parent, Locale.t("voice.allyOnly"), { LayoutOrder = order + 1, TextSize = 14, TextWrapped = true, Size = UDim2.new(1, 0, 0, 120) })
end
return Voice
