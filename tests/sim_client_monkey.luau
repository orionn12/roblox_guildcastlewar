-- 画面のでたらめ操作：lune run tests/sim_client_monkey.luau [lobby|battle] [乱数の種] [pc|phone] [ja|en] [回数]
-- 見えているボタンを無作為に押し、入力欄に変な文字を入れ、施設を開け閉めし続けても、
-- クライアント・サーバーのどちらにもエラーが出ないことを確かめる（画面が増えても取りこぼしを拾うため）。
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")

local phase = process.args[1] or "lobby"
local seed = tonumber(process.args[2]) or 1
local touch = process.args[3] == "phone" -- スマホ（タッチの操作・画面の並び）
local locale = if process.args[4] == "en" then "en-us" else "ja-jp" -- 英語の画面（Roblox の言語設定が英語の人）
local STEPS = tonumber(process.args[5]) or (if phase == "lobby" then 400 else 300) -- 5 つ目の引数で回数を変えられる
math.randomseed(1000 + seed)

-- 入力欄に入れる変な文字
local WEIRD = {
	"",
	" ",
	"a",
	"ギルド",
	string.rep("長", 200),
	"🏰🔥⚔️",
	"<b>太字</b>",
	"{name}",
	"%s%d%%",
	"\n\n",
	"0",
	"-1",
	"1e309",
	"nan",
}

-- 見えている（自分と親がすべて Visible で、画面が有効）か
local function visible(gui: any): boolean
	local node = gui
	while node do
		if node.ClassName == "ScreenGui" then
			return node.Enabled ~= false
		end
		local ok, v = pcall(function()
			return node.Visible
		end)
		if ok and v == false then
			return false
		end
		node = node.Parent
	end
	return false
end

local function pick(list)
	return list[math.random(1, #list)]
end

local function liveDescendants(root, className)
	local list = {}
	for _, d in root:GetDescendants() do
		if d.ClassName == className and visible(d) then
			table.insert(list, d)
		end
	end
	return list
end

local function report(rt, name, counts)
	for i, e in rt.errors do
		if i <= 5 then
			print(`[{name}] ERROR:`, e)
		end
	end
	print(`{name}：押した {counts.click} 回、入力 {counts.text} 回、施設 {counts.open} 回、キー {counts.key} 回`)
	-- サーバーが処理の途中で拾ったエラー（警告に [Lobby] と残る）と、ミニマップが拾ったエラー（[Minimap]）も不具合として数える
	local internal = 0
	for _, w in rt.warnings do
		local text = tostring(w)
		if
			string.find(text, "[Lobby]", 1, true)
			or string.find(text, "[Minimap]", 1, true)
			or string.find(text, "[SymbolPointer]", 1, true)
			or string.find(text, "[Fx]", 1, true)
		then
			internal += 1
			if internal <= 5 then
				print(`[{name}] INTERNAL:`, string.sub(tostring(w), 1, 200))
			end
		end
	end
	if #rt.errors > 0 or internal > 0 then
		print(`✗ {name}: 実行時エラー {#rt.errors} 件・処理の途中のエラー {internal} 件（種 {seed}）`)
		process.exit(1)
	end
end

local counts = { click = 0, text = 0, open = 0, key = 0 }

local function poke(rt, ctx, extra: (() -> ())?)
	local gui = ctx.playerGui
	-- Lune has no layout engine. Match the computed viewport used by the
	-- focused rates-list test so random scroll-button clicks can run too.
	for _, rates in gui:GetDescendants() do
		if rates.Name == "GachaRatesList" then
			rates.AbsoluteCanvasSize = roblox.Vector2.new(720, 6000)
			rates.AbsoluteSize = roblox.Vector2.new(720, 400)
		end
	end
	local r = math.random()
	if r < 0.12 then
		local boxes = liveDescendants(gui, "TextBox")
		if #boxes > 0 then
			local box = pick(boxes)
			rt:setFocus(box, true)
			box.Text = pick(WEIRD)
			rt:setFocus(box, false)
			counts.text += 1
		end
	elseif r < 0.2 and extra then
		extra()
	else
		local buttons = liveDescendants(gui, "TextButton")
		for _, b in liveDescendants(gui, "ImageButton") do
			table.insert(buttons, b)
		end
		if #buttons > 0 then
			rt:click(pick(buttons))
			counts.click += 1
		end
	end
	rt:run(if math.random() < 0.2 then 1.2 else 0.25)
end

if phase == "lobby" then
	local rt = Runtime.new()
	rt:mountProject("lobby.project.json")
	rt:runServerScript("Lobby")
	rt:run(1)
	local others = { rt:addPlayer("Bob"), rt:addPlayer("Carol") }
	local ctx
	local me = rt:addPlayer("Alice", function(p)
		ctx = rt:createClient(p, { touch = touch, locale = locale })
	end)
	rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
	rt:run(4)
	-- ほかの人がギルド・部屋を作っておく（掲示板・募集掲示板に中身があるように）
	local function req(p, action, payload)
		rt:run(2.1)
		return rt:invokeServer("LobbyRequest", p, action, payload)
	end
	for _, other in others do
		req(other, "chooseStarter", "warrior")
	end
	req(others[1], "createGuild", { name = "蒼天騎士団", color = 2 })
	req(others[1], "setRecruiting", true)
	req(others[1], "raiseFlag")
	req(others[2], "raiseFlag")
	-- ガチャを引けるようにお金を持たせる
	local store = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
	rt:run(1)
	store.update(me, function(d)
		d.gold.free += 5000
	end)
	local prompt = roblox.Instance.new("ProximityPrompt")
	local FACILITIES = { "board", "loadout", "gacha", "exchange", "guild", "profile" }
	for _ = 1, STEPS do
		poke(rt, ctx, function()
			prompt:SetAttribute("Opens", pick(FACILITIES))
			ctx.prompt:Fire(prompt)
			counts.open += 1
		end)
	end
	local data = store.get(me)
	assert(data and data.starterChosen, "the monkey got past the first class choice")
	print(`ロビー：持ち物 {#(data.items or {})} 個・所属ギルド {#(data.guildIds or {})} 個・お金 {data.gold.free}`)
	report(rt, "ロビー", counts)
	print("✓ ロビーの画面のでたらめ操作のテスト OK")
else
	local rt = Runtime.new()
	rt:mountProject("battle.project.json")
	rt:runServerScript("Battle")
	rt:run(1)
	local ctx
	local alice = rt:addPlayer("Alice", function(p)
		ctx = rt:createClient(p, { touch = touch, locale = locale })
	end)
	local bob = rt:addPlayer("Bob")
	rt:runClientScript(ctx, "StarterPlayerScripts.BattleClient")
	rt:run(20)
	local KEYS = {
		roblox.Enum.KeyCode.One,
		roblox.Enum.KeyCode.Two,
		roblox.Enum.KeyCode.Three,
		roblox.Enum.KeyCode.Four,
		roblox.Enum.KeyCode.Five,
		roblox.Enum.KeyCode.Six,
		roblox.Enum.KeyCode.G,
		roblox.Enum.KeyCode.H,
		roblox.Enum.KeyCode.Tab,
		roblox.Enum.KeyCode.M,
		roblox.Enum.KeyCode.F1,
		roblox.Enum.KeyCode.Escape,
	}
	for step = 1, STEPS do
		-- 毎回キーも 1 つ押す（技・ピン・ミニマップ・操作ガイドなど）
		rt:pressKey(pick(KEYS))
		counts.key += 1
		poke(rt, ctx, function()
			if math.random() < 0.7 then
				rt:pressKey(pick(KEYS))
				counts.key += 1
			else
				-- 倒れる・起き上がる（観戦・装備セットの画面を出す）
				local h = alice.Character and alice.Character:FindFirstChildOfClass("Humanoid")
				if h and h.Health > 0 then
					h.Health = 0
				end
			end
		end)
		-- 途中で試合を終わらせて、結果画面・雑談ルームでも操作する
		if step == math.floor(STEPS * 0.6) then
			local cmd = rt.game:GetService("TextChatService"):FindFirstChild("Debug_time")
			if cmd then
				cmd.Triggered:Fire({ UserId = alice.UserId }, "/time 2")
			end
		end
	end
	_ = bob
	report(rt, "戦場", counts)
	print("✓ 戦場の画面のでたらめ操作のテスト OK")
end
