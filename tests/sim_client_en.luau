-- 英語の画面のテスト：lune run tests/sim_client_en.luau
-- サーバーとクライアント（1人分）を模擬環境で同時に動かし、画面の組み立て・イベントの受信・
-- 入力（キー・ボタン）でエラーが出ないかを確かめる。見た目の良し悪しは Studio で確認する。
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")

local Enum = roblox.Enum
local failures = {}
local function check(cond, msg)
	if not cond then
		table.insert(failures, msg)
	end
end

local function findText(root, pattern)
	for _, d in root:GetDescendants() do
		if (d.ClassName == "TextLabel" or d.ClassName == "TextButton") and string.find(d.Text, pattern, 1, true) then
			return d
		end
	end
	return nil
end

local function report(rt, name)
	for i, e in rt.errors do
		if i <= 5 then
			print(`[{name}] ERROR:`, e)
		end
	end
	check(#rt.errors == 0, `{name}: 実行時エラー {#rt.errors} 件`)
end

-- 英語の画面（Roblox の言語設定が日本語以外なら英語） --------------------------------
do
	math.randomseed(5)
	local rt = Runtime.new()
	rt:mountProject("lobby.project.json")
	rt:runServerScript("Lobby")
	rt:run(1)
	local ctx
	rt:addPlayer("Eve", function(p)
		ctx = rt:createClient(p, { locale = "en-us" })
	end)
	rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
	rt:run(5)
	local ui = ctx.playerGui:FindFirstChild("LobbyUi")
	check(ui ~= nil and findText(ui, "Choose your first class") ~= nil, "英語: 職業選びが英語になっていない")
	check(ui ~= nil and findText(ui, "Magician") ~= nil, "英語: 職業名が英語になっていない")
	local japanese = {}
	if ui then
		for _, d in ui:GetDescendants() do
			if (d.ClassName == "TextLabel" or d.ClassName == "TextButton") and string.find(d.Text, "[\227-\233]") then
				table.insert(japanese, d.Text)
			end
		end
	end
	check(#japanese == 0, "英語: 日本語が残っている: " .. table.concat(japanese, " / "))
	report(rt, "英語")
end

if #failures > 0 then
	print("\n✗ " .. table.concat(failures, "\n✗ "))
	process.exit(1)
end
print("\n✓ 英語の画面のテスト OK")
