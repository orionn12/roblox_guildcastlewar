--!strict
-- 組み立て用。プレースに含めない。全ソースの位置、種類、実行設定、内容を検査する。
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local process = require("@lune/process")
local label = process.args[1]
assert(label == "Battle" or label == "Lobby", "Lobby / Battle")
local place = roblox.deserializePlace(fs.readFile("build/" .. label .. ".rbxl"))
local sources = {}
local keys = {}
for _, item in place:GetDescendants() do
	if item:IsA("LuaSourceContainer") then
		local name = item:GetFullName()
		assert(not sources[name], "duplicate " .. name)
		assert(not name:find("ReplicatedStorage.ArtAssets.", 1, true), "unexpected script in art")
		local mode = if item:IsA("BaseScript") then tostring(item.Disabled) else "-"
		sources[name] = item.ClassName .. "|" .. mode .. "|" .. serde.hash("sha256", item.Source)
		table.insert(keys, name)
	end
end
assert(sources["ReplicatedStorage.Shared.Config"] and sources["ServerScriptService." .. label], "check place type")
local lines = {}
for _, key in keys do
	table.insert(lines, key .. "|" .. sources[key])
end
table.sort(lines)
if process.args[2] == "--details" then
	print(table.concat(lines, "\n"))
else
	print(serde.hash("sha256", table.concat(lines, "\n")), #keys)
end
