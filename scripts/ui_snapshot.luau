-- 画面の組み立てを模擬環境で行い、build/ui/<場面>_<端末>.json に書き出す（scripts/render_ui.py で画像にする）。
-- 使い方：lune run scripts/ui_snapshot.luau <場面> <pc|phone>
--  場面：battle / battle_allies / battle_dead / battle_result / lobby_tutorial / lobby_board / lobby_loadout / lobby_gacha / lobby_guild / lobby_guild_board / lobby_exchange / lobby_profile
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Runtime = require("../tests/sim/Runtime")
local GuiDump = require("../tests/sim/GuiDump")

local scene = process.args[1] or "battle"
local device = process.args[2] or "pc"
local lang = process.args[3] or "ja" -- "en" で英語の画面（Roblox の言語設定が英語の人）
local en = lang == "en"
local function T(ja: string, enText: string): string
	return if en then enText else ja
end
local touch = device == "phone"
math.randomseed(31)

local rt = Runtime.new()
local ctx

local function findText(root, pattern)
	for _, d in root:GetDescendants() do
		if (d.ClassName == "TextLabel" or d.ClassName == "TextButton") and string.find(d.Text, pattern, 1, true) then
			return d
		end
	end
	return nil
end

if string.sub(scene, 1, 6) == "battle" then
	rt:mountProject("battle.project.json")
	rt:runServerScript("Battle")
	rt:run(1)
	local alice = rt:addPlayer("Alice", function(p)
		ctx = rt:createClient(p, { touch = touch, locale = if en then "en-us" else "ja-jp" })
	end)
	rt:runClientScript(ctx, "StarterPlayerScripts.BattleClient")
	if scene == "battle" or scene == "battle_allies" or scene == "battle_dead" then
		rt:run(12) -- 出撃前（案内が出ている）
		rt:run(15)
		-- 技を少し使ってクールタイム表示を出す
		for _, k in { roblox.Enum.KeyCode.One, roblox.Enum.KeyCode.Three } do
			rt:pressKey(k)
			rt:run(0.6)
		end
		if scene == "battle_allies" or scene == "battle_dead" then
			for i, job in { "healer", "gunner", "trapper", "twinblade", "warrior" } do
				local ally = rt:addPlayer("Ally" .. i)
				ally:SetAttribute("GuildId", alice:GetAttribute("GuildId"))
				ally:SetAttribute("Job", job)
				local h = ally.Character and ally.Character:FindFirstChildOfClass("Humanoid")
				if h then
					h.Health = h.MaxHealth * i / 5
				end
			end
			rt:run(0.6)
		end
		if scene == "battle_dead" then
			-- 倒れて復活を待っている画面（観戦バー・復活までの秒数・装備セットのボタン）
			local h = alice.Character and alice.Character:FindFirstChildOfClass("Humanoid")
			if h then
				h.Health = 0
			end
			rt:run(1)
		end
	else
		rt:run(15)
		local cmd = rt.game:GetService("TextChatService"):FindFirstChild("Debug_time")
		local s = cmd.Triggered
		s:Fire({ UserId = alice.UserId }, "/time 2")
		for _ = 1, 40 do
			rt:run(0.5)
			if findText(ctx.playerGui, T("お金 +", "Gold +")) then
				break
			end
		end
		assert(findText(ctx.playerGui, T("お金 +", "Gold +")), "result screen did not open")
		if scene == "battle_result_closed" then
			-- 結果の窓を閉じた後（「試合結果」を開き直すボタンだけが出ている）
			local close = findText(ctx.playerGui, "✕")
			if close then
				rt:click(close)
				rt:run(0.5)
			end
		end
	end
else
	rt:mountProject("lobby.project.json")
	rt:runServerScript("Lobby")
	rt:run(1)
	local others = { rt:addPlayer("Bob"), rt:addPlayer("Carol") }
	local me = rt:addPlayer("Alice", function(p)
		ctx = rt:createClient(p, { touch = touch, locale = if en then "en-us" else "ja-jp" })
	end)
	rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
	rt:run(4)
	local ui = ctx.playerGui:FindFirstChild("LobbyUi")
	if scene ~= "lobby_starter" then
		local warrior = findText(ui, T("戦士", "Warrior"))
		assert(warrior, "starter choices did not open")
		rt:click(warrior.Parent)
		rt:run(1)
	end
	if scene ~= "lobby_tutorial" and scene ~= "lobby_starter" then
		local start = findText(ui, T("はじめる", "Let's go"))
		if start then
			rt:click(start)
			rt:run(1)
		end
		-- 掲示板をにぎやかにする
		local function req(p, action, payload)
			rt:run(0.3)
			local result = rt:invokeServer("LobbyRequest", p, action, payload)
			assert(result and result.ok, "snapshot setup failed: " .. action)
			return result
		end
		for _, other in others do
			req(other, "chooseStarter", "warrior")
		end
		req(others[1], "createGuild", { name = "蒼天騎士団", color = 2 })
		req(others[1], "raiseFlag")
		req(others[2], "raiseFlag")
		req(me, "createGuild", { name = "紅蓮の旗", color = 1 })
		req(me, "raiseFlag")
		if scene ~= "lobby_gacha" then
			req(me, "rollGacha", 10)
		end
		if scene == "lobby_profile" then
			local PlayerStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
			PlayerStore.update(me, function(d)
				d.stats.matches, d.stats.wins, d.stats.kills, d.stats.assists = 12, 3, 57, 24
			end)
			req(me, "getState")
		end
		rt:run(4)
		local opens = if scene == "lobby_guild_board" then "guild" else string.sub(scene, 7)
		local prompt = roblox.Instance.new("ProximityPrompt")
		prompt:SetAttribute("Opens", opens)
		ctx.prompt:Fire(prompt)
		rt:run(2)
		if scene == "lobby_guild_board" then
			-- ギルドの募集掲示板（ほかのギルドの札・申請ボタン・申請中の取消）
			local tab = findText(ui, T("ギルド募集掲示板", "Recruitment Board"))
			if tab then
				rt:click(tab)
				rt:run(2)
			end
		end
		if opens == "gacha" then
			local b = findText(ui, T("10回引く", "Pull x10"))
			if b then
				rt:click(b)
				rt:run(2)
			end
		end
	end
end

fs.writeDir("build/ui")
local out = if en then `build/ui/{scene}_{device}_en.json` else `build/ui/{scene}_{device}.json`
fs.writeFile(out, serde.encode("json", GuiDump.dump(ctx.playerGui)))
if #rt.errors > 0 then
	print("ERROR:", rt.errors[1])
	process.exit(1)
end
print(out)
