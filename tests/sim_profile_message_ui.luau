--!strict
local Runtime = require("./sim/Runtime")
local process = require("@lune/process")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local player = rt:addPlayer("MenuMessage")
player:SetAttribute("ProfileMessage", "前のメッセージ")
local ctx = rt:createClient(player, { touch = process.args[1] == "phone" })
if process.args[1] == "pad" then
	ctx.uis.GamepadEnabled, ctx.uis.KeyboardEnabled = true, false
end
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local screen = ui.screen("MessageMenuTest")
local writes = 0
net.func("PlayerMessage").OnServerInvoke = function(caller, action, text)
	assert(caller == player and action == "set", "編集するのは本人の本文")
	writes += 1
	return { ok = true, text = if text == "masked" then "####" else text, key = "profile.messageSaved" }
end
rt:require(ctx, rep.ClientCommon.SettingsPanel).open(screen)
local entry = screen:FindFirstChild("SettingsProfileMessage", true)
assert(entry, "ギルド未所属でもメニュー内の設定から書ける")
-- 11/13 Claude（A実機v162）：意見・要望のボタン（SettingsFeedback）と同じ「メッセージ」が2つ並んでいた
local feedback = screen:FindFirstChild("SettingsFeedback", true)
assert(feedback and entry.Text ~= feedback.Text, "自分のメッセージ欄と意見・要望のボタンを見分けられる名前にする")
rt:click(entry)
local box = screen:FindFirstChild("ProfileMessageInput", true)
assert(box and box.Text == "前のメッセージ", "保存済み本文を編集できる")
box.Text = "masked"
rt:click(screen:FindFirstChild("ProfileMessageSave", true))
rt:run(0.2)
assert(box.Text == "####" and writes == 1, "フィルター済みの結果を表示")
box.Text = ""
rt:click(screen:FindFirstChild("ProfileMessageSave", true))
rt:run(0.2)
assert(box.Text == "" and writes == 2, "空欄で消去できる")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS メッセージはメニュー内・未所属可・編集/伏せ字/消去", process.args[1])
