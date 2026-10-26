-- ビルドしたプレイスファイルの構成を確かめる：lune run scripts/inspect_place.luau build/Battle.rbxl
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local process = require("@lune/process")

local path = process.args[1] or "build/Battle.rbxl"
local game = roblox.deserializePlace(fs.readFile(path))

local function walk(inst, depth)
	if depth > 4 then
		return
	end
	local isScript = inst.ClassName == "Script" or inst.ClassName == "LocalScript" or inst.ClassName == "ModuleScript"
	if isScript or inst.ClassName == "Folder" or depth <= 1 then
		print(
			string.rep("  ", depth)
				.. inst.Name
				.. " ["
				.. inst.ClassName
				.. "]"
				.. (if inst.ClassName == "Script" then " RunContext=" .. tostring(inst.RunContext) else "")
		)
	end
	for _, c in inst:GetChildren() do
		walk(c, depth + 1)
	end
end

for _, svc in { "ReplicatedStorage", "ServerScriptService", "StarterPlayer" } do
	walk(game:GetService(svc), 0)
end
