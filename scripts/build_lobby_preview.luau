-- LobbyWorld を Lune 上で実行して、広場の組み立てがエラーなく動くかを確かめる。
-- 部品の一覧を build/lobby.json に書き出す（scripts/render_topdown.py lobby で画像にできる）
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Runtime = require("../tests/sim/Runtime")

-- 模擬環境（tests/sim/Runtime）にロビーのプロジェクトを読み込み、LobbyWorld だけを動かす
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local game = rt.game
local LobbyWorld = rt.requireInstance(game:GetService("ServerScriptService"):FindFirstChild("Lobby"):FindFirstChild("LobbyWorld"))
LobbyWorld.build()
LobbyWorld.setEntrance(1, { guildId = "ABC123", name = "テスト旗", color = { 200, 60, 60 }, players = 3 } :: any)
LobbyWorld.setEntrance(1, nil)

local parts = {}
local prompts = 0
for _, d in game:GetDescendants() do
	if d:IsA("ProximityPrompt") then
		prompts += 1
	end
	if d:IsA("BasePart") and d.Name ~= "Plaza" then
		local cf = d.CFrame
		local look = cf.LookVector
		table.insert(parts, {
			name = d.Name,
			x = cf.Position.X,
			y = cf.Position.Y,
			z = cf.Position.Z,
			sx = d.Size.X,
			sy = d.Size.Y,
			sz = d.Size.Z,
			yaw = math.atan2(-look.X, -look.Z),
			r = math.floor(d.Color.R * 255),
			g = math.floor(d.Color.G * 255),
			b = math.floor(d.Color.B * 255),
		})
		if d.Name == "Base" and d.CFrame.Position.Y < 0.4 then
			error("施設の土台が地面に埋まっています: " .. d:GetFullName())
		end
	end
end
fs.writeDir("build")
fs.writeFile("build/lobby.json", serde.encode("json", parts))
print(`部品 {#parts} / ProximityPrompt {prompts} / 入口 {#LobbyWorld.entrances()}`)
