--!strict
-- 12/2ユーザー（#461）：出撃のとき、1つ目の説明の絵のあとに一瞬だけ2つ目の説明が出る。
--   lune run tests/sim_travel_hint_once.luau
-- 1回の出撃で出す説明は1枚だけ。ロビーで見ていた絵が、移動中・戦場に着いたあとも同じ見た目で続く。
local Runtime = require("./sim/Runtime")
local battleId = 102033014751775

local function hintOf(gui: any): (number, string)
	local painting = gui:FindFirstChild("RealisticHintPainting", true)
	local placeholder = gui:FindFirstChild("HintPainting", true)
	local shown = if painting and painting.Visible and painting.Image ~= "" then "絵" elseif placeholder and placeholder.Visible then "仮の3D" else "なし"
	return gui:GetAttribute("HintIndex"), shown
end

-- ロビー：出撃を押して説明の絵を出し、移動の画面へ写しを渡す
local lobby = Runtime.new({ live = true })
lobby:mountProject("battle.project.json")
lobby.requireInstance(lobby.game.ReplicatedStorage.Shared.Net).setup()
assert(lobby.requireInstance(lobby.game.ReplicatedStorage.Shared.Config).BattlePlaceId == battleId, "戦場の番号")
local hints = lobby.requireInstance(lobby.game.ReplicatedStorage.Shared.TravelHints)
local player = lobby:addPlayer("Traveler")
local ctx = lobby:createClient(player)
local travel = lobby:require(ctx, lobby.game.ReplicatedStorage.ClientCommon.TravelScreen)
travel.start()
-- 絵のある説明が出るまで選び直す（絵のない説明は写しの問題が起きない）
local gui
for _ = 1, 40 do
	gui = travel.show()
	if hints[gui:GetAttribute("HintIndex")].image ~= "" then
		break
	end
end
local index = gui:GetAttribute("HintIndex")
assert(hints[index].image ~= "", "絵のある説明")
-- ロビーの画面では絵が読み込まれて表に出る（Robloxでは IsLoaded で切り替わる）
local painting = gui:FindFirstChild("RealisticHintPainting", true)
painting.Visible = true
gui:FindFirstChild("HintPainting", true).Visible = false
lobby:run(0.5)
local handed = lobby.teleportGuis or {}
assert(#handed > 0, "移動の画面へ写しを渡す")
local last = handed[#handed]

-- 戦場：引き継いだ写しで着く
-- 同じ模擬の中で、戦場の番号の別のクライアントとして着く
local battle = lobby
battle.options.placeId = battleId
local p2 = battle:addPlayer("Arrived")
local c2 = battle:createClient(p2)
battle.arrivingTeleportGui = last
local screen = battle:require(c2, battle.game.ReplicatedStorage.ClientCommon.TravelScreen)
screen.start()
if not screen.visible() and screen.shouldShowOnJoin() then
	screen.show()
end
local shownGuis = {}
for _, g in p2.PlayerGui:GetChildren() do
	if g.Name == "TravelHint" then
		table.insert(shownGuis, g)
	end
end
assert(#shownGuis == 1, `戦場に着いたとき説明は1枚だけ（{#shownGuis}枚）`)
local arrivedIndex, look = hintOf(shownGuis[1])
print(`ロビーの説明 {index} → 戦場の説明 {arrivedIndex}（{look}）`)
assert(arrivedIndex == index, "ロビーと同じ説明が続く")
assert(look == "絵", "着いた先でも同じ絵が見える（仮の3Dの絵に切り替わらない）")

-- 戦場：写しが届かなかったときも、新しい説明は選ばない
local b2 = lobby
local p3 = b2:addPlayer("NoArrival")
local c3 = b2:createClient(p3)
local s3 = b2:require(c3, b2.game.ReplicatedStorage.ClientCommon.TravelScreen)
s3.start()
assert(not s3.shouldShowOnJoin(), "戦場では新しい説明を選ばない")

-- 移動のやり直し（失敗→もう一度）でも同じ絵が続く
local net = lobby.requireInstance(lobby.game.ReplicatedStorage.Shared.Net)
net.event("TravelScreen"):FireClient(player, false)
lobby:run(0.1)
net.event("TravelScreen"):FireClient(player, true, battleId)
lobby:run(0.1)
local again = player.PlayerGui:FindFirstChild("TravelHint")
assert(again and again:GetAttribute("HintIndex") == index, "やり直しでも同じ説明")
assert(#lobby.errors == 0 and #battle.errors == 0, table.concat(lobby.errors, "\n") .. table.concat(battle.errors, "\n"))
print("PASS 1回の出撃で説明は1枚だけ")
