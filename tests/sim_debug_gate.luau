-- 練習用のデバッグコマンド（/time・/bots・/job）は Studio の中だけ。
-- PlaceId を設定し忘れたまま公開した（練習試合扱いになる）サーバーでも、本番のプレイヤーには作らない
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "debug-gate", privateServerId = "" })
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.BattlePlaceId = 0 -- 設定し忘れ
rt:runServerScript("Battle")
rt:run(2)
local tcs = rt.game:GetService("TextChatService")
for _, name in { "Debug_time", "Debug_bots", "Debug_job" } do
	assert(tcs:FindFirstChild(name) == nil, name .. " must not exist outside Studio")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(rt.game:GetService("ReplicatedStorage").Remotes:FindFirstChild("StudioDebug") == nil, "本番に練習Remoteを作らない")
print("✓ デバッグコマンドは Studio だけのテスト OK")
