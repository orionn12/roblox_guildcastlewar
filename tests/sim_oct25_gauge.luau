--!strict
-- PC・スマホ・ゲームパッド：連続円形ゲージと復活時の技ID同期。
local Runtime = require("./sim/Runtime")
local process = require("@lune/process")
local device = process.args[1] or "pc"
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local player = rt:addPlayer("Gauge")
player:LoadCharacterAsync()
local ctx = rt:createClient(player, { touch = device == "phone" })
ctx.uis.GamepadEnabled = device == "pad"
ctx.uis.KeyboardEnabled, ctx.uis.MouseEnabled = device == "pc", device == "pc"
rt:require(ctx, rep.ClientCommon.Controls).start()
local now = rt.workspace:GetServerTimeNow()
net.event("SkillResult"):FireClient(player, { t = "loadout", actives = { "dagger_throw" }, readyById = { dagger_throw = now - 4 }, durations = {} })
rt:run(0.1)
local gui = player.PlayerGui.SkillBar
local button = gui:FindFirstChild("Skill1", true)
local gauge = button:FindFirstChild("CircularGauge")
assert(gauge and gauge:FindFirstChild("Arc80") and not gauge:FindFirstChild("Arc81"), "円周ゲージを生成")
local lit = 0
for _, segment in gauge:GetChildren() do
	if segment.Name:match("^Arc%d+$") and segment.BackgroundTransparency == 0 then
		lit += 1
	end
end
assert(lit >= 40 and lit <= 42, "MCT50%を円周の割合で表示")
local segment = gauge:FindFirstChild("Arc1")
assert(segment.BackgroundColor3.R > segment.BackgroundColor3.B, "MCTは赤")
net.event("SkillResult"):FireClient(player, { t = "cooldown", weapon = "dagger_throw", slot = 1, readyAt = now + 4, duration = 4, castUntil = 0 })
rt:run(2)
assert(button:FindFirstChild("Cooldown", true) == nil or button:FindFirstChild("Cooldown", true).Text == "", "no numeric countdown")
assert(segment:FindFirstChild("Bloom") ~= nil, "glow layers use separate frames")
lit = 0
for _, arc in gauge:GetChildren() do
	if arc.Name:match("^Arc%d+$") and arc.BackgroundTransparency == 0 then
		lit += 1
	end
end
assert(lit >= 40 and lit <= 44 and segment.BackgroundColor3.B > segment.BackgroundColor3.R, "CTは青の連続ゲージ")
rt:run(2.05)
assert(segment.BackgroundColor3.B > segment.BackgroundColor3.R, "CT完了時は青い満杯の光")
rt:run(0.5)
assert(segment.BackgroundColor3.R > segment.BackgroundColor3.B, "完了通知後は赤いMCTゲージへ移行")
net.event("SkillResult")
	:FireClient(player, { t = "loadout", actives = { "sword_bash", "dagger_throw" }, readyById = { dagger_throw = now + 4, sword_bash = now - 100 } })
rt:run(0.1)
local second = gui:FindFirstChild("Skill2", true)
assert(second and second:FindFirstChild("CircularGauge"), "復活・スロット移動でゲージ再構築")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS continuous circular CT/MCT gauge and skill-ID restoration: " .. device)
