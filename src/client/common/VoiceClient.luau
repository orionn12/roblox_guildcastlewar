--!strict
-- ボイスの届く範囲はサーバーが決める（戦場は味方、ロビーはいまいる場所の全員。大広間だけ距離つき）。切り替えはない。
-- 大広間の距離つきの声（Robloxの標準ボイス）の減り方は、聞く人の画面で、各キャラクターの声の出どころ
-- （標準ボイスが作る AudioEmitter）に設定する（11/6 ユーザー指示で範囲を広げた。数値は Config.Communication）。
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Ui = require(script.Parent.Ui)
local Voice = {}
local started = false
function Voice.applyHallAttenuation(item: Instance)
	if not item:IsA("AudioEmitter") then
		return
	end
	pcall(function()
		(item :: AudioEmitter):SetDistanceAttenuation(Config.Communication.HallVoiceAttenuation)
	end)
end
local function watchCharacter(character: Model)
	for _, item in character:GetDescendants() do
		Voice.applyHallAttenuation(item)
	end
	character.DescendantAdded:Connect(Voice.applyHallAttenuation)
end
local function watchPlayer(player: Player)
	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end
-- lobby=true：ロビー（大広間の距離つきの声がある場所）だけで設定する
function Voice.start(lobby: boolean?)
	if started or lobby ~= true then
		return
	end
	started = true
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerAdded:Connect(watchPlayer)
end
function Voice.buttons(parent: Instance, order: number)
	Ui.text(parent, Locale.t("voice.title"), { LayoutOrder = order, TextSize = 15 })
	Ui.text(parent, Locale.t("voice.allyOnly"), { LayoutOrder = order + 1, TextSize = 14, TextWrapped = true, Size = UDim2.new(1, 0, 0, 120) })
end
return Voice
