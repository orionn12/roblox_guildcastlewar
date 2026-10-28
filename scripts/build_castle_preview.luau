-- MapBuilder を Lune 上で実行して、城を組み立てたプレイスファイルを書き出す。
-- 目的：①組み立て処理がエラーなく動くかの確認 ②Studio で開いて城の形を眺める
-- 使い方：lune run scripts/build_castle_preview.luau [seed]
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local serde = require("@lune/serde")
local Runtime = require("../tests/sim/Runtime")

local seed = tonumber(process.args[1]) or 42
-- 模擬環境（tests/sim/Runtime）に戦場のプロジェクトを読み込み、MapBuilder だけを動かす
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local Instance = roblox.Instance
local tags = rt.tags
local MapBuilder = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Battle"):FindFirstChild("MapBuilder"))
local MapGen = require("../src/shared/MapGen")

local map = MapGen.generate(seed)
local built = MapBuilder.build(map)
local count = 0
for _, d in built.folder:GetDescendants() do
	if d:IsA("BasePart") then
		count += 1
	end
end
print(MapGen.toAscii(map))
print(`seed={seed} 部品数={count} 壁タグ={tags.CastleWall or 0} 出撃地点={#built.startSpawns} 城主の復活地点={#built.ownerSpawns}`)

-- 眺める用：城だけを新しいプレイスへ移し、スタート地点に SpawnLocation を置いて書き出す
local game = roblox.Instance.new("DataModel")
local workspace = game:GetService("Workspace")
built.folder.Parent = workspace
-- Keep the review's light, haze and color treatment consistent with the real place.
local lighting = game:GetService("Lighting")
local lightSpec = serde.decode("json", fs.readFile("battle.project.json")).tree.Lighting
local function applyLightProperties(instance, properties)
	for name, value in properties do
		if name == "ClockTime" then
			-- ClockTime is an engine alias; rbxl serializes TimeOfDay.
			instance.TimeOfDay = string.format("%02d:%02d:00", math.floor(value), math.floor((value % 1) * 60))
		elseif name == "Technology" then
			instance.Technology = roblox.Enum.Technology[value]
		elseif name == "LightingStyle" then
			instance.LightingStyle = roblox.Enum.LightingStyle[value]
		elseif type(value) == "table" then
			instance[name] = roblox.Color3.new(value[1], value[2], value[3])
		else
			instance[name] = value
		end
	end
end
applyLightProperties(lighting, lightSpec["$properties"])
for name, spec in lightSpec do
	if string.sub(name, 1, 1) ~= "$" then
		local effect = Instance.new(spec["$className"])
		effect.Name = name
		applyLightProperties(effect, spec["$properties"])
		effect.Parent = lighting
	end
end
local spawn = Instance.new("SpawnLocation")
spawn.Anchored = true
spawn.Size = roblox.Vector3.new(6, 1, 6)
spawn.CFrame = built.startSpawns[1]
spawn.Parent = workspace
-- Lune は Font（列挙）→ FontFace の変換に対応していないので、書き出し前に直す
for _, d in game:GetDescendants() do
	if d:IsA("TextLabel") then
		d.FontFace = roblox.Font.fromEnum(roblox.Enum.Font.GothamBold)
	end
end
fs.writeDir("build")
fs.writeFile(`build/CastlePreview_{seed}.rbxl`, roblox.serializePlace(game))
print(`build/CastlePreview_{seed}.rbxl を書き出しました`)

-- 真上から描く用に部品の一覧を JSON で書き出す（scripts/render_topdown.py が読む）
local parts = {}
for _, d in game:GetDescendants() do
	if d:IsA("BasePart") then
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
	end
end
fs.writeFile(`build/castle_{seed}.json`, serde.encode("json", parts))
