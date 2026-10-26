-- 世界の部品を JSON に書き出す（見た目の配置の確認用。check には入れない）
-- lune run scripts/dump_world.luau lobby|battle → build/review/<名前>_parts.json（scripts/render_parts_topdown.py で真上から描ける）
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local process = require("@lune/process")
local Runtime = require("../tests/sim/Runtime")
local which = process.args[1] or "lobby"
local rt = Runtime.new()
if which == "lobby" then
	rt:mountProject("lobby.project.json")
	rt:runServerScript("Lobby")
	rt:run(2, 0.1)
	local world = rt.requireInstance(rt.game:GetService("ServerScriptService").Lobby.LobbyWorld)
	local entries = {}
	for i = 1, 12 do
		table.insert(entries, { name = "Guild" .. i, color = { 120, 80, 180 }, symbol = 1 })
	end
	world.setRankBanners(entries)
else
	rt:mountProject("battle.project.json")
	rt:runServerScript("Battle")
	rt:run(3, 0.1)
end
local out = {}
for _, d in rt.workspace:GetDescendants() do
	if d:IsA("BasePart") and d.Transparency < 0.95 then
		local cf = d.CFrame
		local c = { cf:GetComponents() }
		table.insert(out, {
			n = d.Name,
			cf = c,
			s = { d.Size.X, d.Size.Y, d.Size.Z },
			c = { d.Color.R, d.Color.G, d.Color.B },
			sh = tostring(d.ClassName == "Part" and (d :: any).Shape.Name or d.ClassName),
			cc = d.CanCollide,
		})
	end
end
fs.writeFile("build/review/" .. which .. "_parts.json", serde.encode("json", out))
print("parts", #out, #rt.errors)
