-- 通信の乱暴な入力のテスト：クライアントから届くすべての入口に、壊れた値・型違い・極端な値を送る。
--   lune run tests/sim_fuzz.luau lobby   … LobbyRequest の全アクション、SaveSettings、練習場の UseSkill
--   lune run tests/sim_fuzz.luau battle  … UseSkill / PlacePin / QuickChat / SaveSettings / ChangeJob / LeaveRoom
-- 実行時エラーが出ないこと、返事の形がそろっていること、データが壊れないことを確かめる。
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")

local phase = process.args[1] or "lobby"
-- 2 つ目の引数で乱数の種をずらせる（例：lune run tests/sim_fuzz.luau lobby 7）。検査では 0
local SEED_OFFSET = tonumber(process.args[2]) or 0
local V3 = roblox.Vector3
local NaN = 0 / 0

-- 送りつける値
local function garbage(rt)
	local deep = {}
	local cur = deep
	for _ = 1, 60 do
		cur.x = {}
		cur = cur.x
	end
	local huge = {}
	for i = 1, 2000 do
		huge[i] = i
	end
	return {
		nil,
		true,
		false,
		0,
		-1,
		1.5,
		2 ^ 53,
		-2 ^ 53,
		1e308,
		NaN,
		math.huge,
		-math.huge,
		"",
		"a",
		string.rep("x", 20000),
		"\0\255\254",
		"🚩🚩🚩",
		{},
		{ 1, 2, 3 },
		deep,
		huge,
		{ kind = "active", slot = NaN, item = {} },
		{ kind = "passive", slot = 1e9, item = string.rep("y", 500) },
		{ name = string.rep("名", 200), color = NaN },
		{ userId = NaN, accept = "yes", action = "kick", perm = {}, value = NaN },
		{ zoom = NaN, buttonScale = math.huge, volume = -1e9, language = {} },
		{ symbol = NaN, bg = 1, color = 1 },
		{ symbol = 1.5, bg = 2 ^ 31, color = -1 },
		{ dir = V3.new(NaN, 0, 0), target = V3.new(math.huge, 0, 0) },
		{ dir = "north", target = 5 },
		V3.new(NaN, NaN, NaN),
		V3.new(1e30, 0, 0),
		rt.workspace,
	}
end

local failures = {}
local function check(cond, msg)
	if not cond then
		table.insert(failures, msg)
	end
end

local function finish(rt, label)
	for i, e in rt.errors do
		if i <= 5 then
			print("ERROR:", e)
		end
	end
	check(#rt.errors == 0, `実行時エラー {#rt.errors} 件`)
	if #failures > 0 then
		print("\n✗ " .. table.concat(failures, "\n✗ "))
		process.exit(1)
	end
	print(`\n✓ {label} OK`)
end

if phase == "lobby" then
	math.randomseed(31 + SEED_OFFSET)
	local rt = Runtime.new()
	rt:mountProject("lobby.project.json")
	rt:runServerScript("Lobby")
	rt:run(1)
	local p = rt:addPlayer("Mallory")
	local friend = rt:addPlayer("Friend")
	rt:run(2)
	local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
	local Locale = rt.requireInstance(shared:FindFirstChild("Locale"))
	local Weapons = rt.requireInstance(shared:FindFirstChild("Data"):FindFirstChild("Weapons"))
	local Passives = rt.requireInstance(shared:FindFirstChild("Data"):FindFirstChild("Passives"))
	local PlayerStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
	-- ロビーの全アクション（LobbyService の handlers.xxx をコードから読む。増えても漏れない）＋無いアクション
	local actions = {}
	for name in string.gmatch(fs.readFile("src/server/lobby/LobbyService.luau"), "\nhandlers%.([%a_]+)%s*=") do
		table.insert(actions, name)
	end
	assert(#actions >= 30, "LobbyService のアクションを読み取れない")
	for _, bogus in { "", "__index", "getState\0", "../../" } do
		table.insert(actions, bogus)
	end
	local values = garbage(rt)
	local calls = 0
	local tooFast = 0
	local fuzzGuildId: string? = nil
	-- ふつうの状態（職業を選び、ギルドに入った状態）でも試す
	for round = 1, 2 do
		if round == 2 then
			rt:run(0.3)
			rt:invokeServer("LobbyRequest", p, "chooseStarter", "warrior")
			rt:run(0.3)
			rt:invokeServer("LobbyRequest", p, "createGuild", { name = "ファズ団", color = 1 })
			rt:run(0.3)
			rt:invokeServer("LobbyRequest", friend, "chooseStarter", "mage")
			-- 友だち役をメンバー・サブマスターにしておき、追放・譲渡・役職の操作が実際に動く状態で揺さぶる
			local st = rt:invokeServer("LobbyRequest", p, "getState")
			fuzzGuildId = st and st.profile and st.profile.guild and st.profile.guild.id
			rt:run(2.1)
			rt:invokeServer("LobbyRequest", friend, "joinGuild", fuzzGuildId)
			rt:run(2.1)
			rt:invokeServer("LobbyRequest", p, "decideRequest", { userId = friend.UserId, accept = true, guildId = fuzzGuildId })
			rt:run(2.1)
			rt:invokeServer("LobbyRequest", p, "manageMember", { action = "sub", userId = friend.UserId, guildId = fuzzGuildId })
		end
		-- DataStore・MemoryStore を使う操作はサーバー側で 2 秒に 1 回に制限している。門前払いされず中まで届くよう間隔をあける
		local storeActions = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Lobby"):FindFirstChild("LobbyService")).StoreActions
		for _, action in actions do
			for i = 1, #values + 1 do
				rt:run(if storeActions[action] then 2.1 else 0.26)
				local ok, r = pcall(rt.invokeServer, rt, "LobbyRequest", p, action, values[i])
				calls += 1
				if ok and type(r) == "table" and r.message and r.message.key == "common.tooFast" then
					tooFast += 1
				end
				if not ok then
					check(false, `{action}[{i}] 呼び出しで失敗: {r}`)
				elseif r ~= nil then
					check(type(r) == "table" and type(r.ok) == "boolean", `{action}[{i}] 返事の形が違う`)
					if type(r) == "table" and r.message ~= nil then
						local key = r.message.key
						check(type(key) == "string" and Locale.has(key), `{action}[{i}] 知らないメッセージ {tostring(key)}`)
					end
				end
			end
		end
		-- アクション名そのものが壊れている
		for _, bad in values do
			rt:run(0.26)
			pcall(rt.invokeServer, rt, "LobbyRequest", p, bad, bad)
		end
		-- 設定と練習場
		for _, v in values do
			rt:fireServer("SaveSettings", p, v)
			rt:fireServer("UseSkill", p, v, v)
			rt:run(0.1)
		end
	end
	rt:run(3)
	-- データが壊れていない
	local d = PlayerStore.get(p)
	check(d ~= nil, "プロフィールが残っている")
	if d then
		check(d.gold.free >= 0 and d.gold.paid >= 0 and d.gold.free == math.floor(d.gold.free), "お金が正しい")
		for id in d.items do
			check(Weapons.byId[id] ~= nil or Passives.byId[id] ~= nil, "知らない品物: " .. tostring(id))
		end
		check(type(d.settings.zoom) == "number" and d.settings.zoom == d.settings.zoom, "設定が壊れていない")
		check(type(d.points) == "number" and d.points >= 0 and d.points == math.floor(d.points), "ポイントが正しい")
		local seenGuild = {}
		for _, gid in d.guildIds or {} do
			check(type(gid) == "string" and not seenGuild[gid], "所属ギルドが重複していない")
			seenGuild[gid] = true
		end
		check(#(d.guildIds or {}) + #(d.pendingGuilds or {}) <= 3, "所属＋申請中が上限以内")
		check(d.guildId == "" or seenGuild[d.guildId] == true, "主ギルドが所属の中にある")
		check(
			#d.equipmentSets == 3 and d.activeSet >= 1 and d.activeSet <= 3 and d.activeSet == math.floor(d.activeSet),
			"装備セットが3つで、選択中が正しい"
		)
		local Jobs = rt.requireInstance(shared:FindFirstChild("Data"):FindFirstChild("Jobs"))
		for _, set in d.equipmentSets do
			check(Jobs.byId[set.job] ~= nil, "装備セットの職業が正しい")
		end
		check(Jobs.byId[d.job] ~= nil, "職業が正しい")
		-- ギルド側の記録の整合（人数・マスター・役職）
		local GuildStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("GuildStore"))
		local guildsChecked = 0
		local ids = table.clone(d.guildIds or {})
		if fuzzGuildId and not table.find(ids, fuzzGuildId) then
			table.insert(ids, fuzzGuildId)
		end
		for _, gid in ids do
			local g = GuildStore.get(gid)
			if g and not g.dissolved then
				guildsChecked += 1
				local n = 0
				for _ in g.members do
					n += 1
				end
				check(g.memberCount == n, `ギルドの人数が実際のメンバー数と一致（{g.memberCount} / {n}）`)
				check(g.members[tostring(g.ownerId)] ~= nil, "マスターがメンバーにいる")
				for uid in g.roles or {} do
					check(g.members[uid] ~= nil, "役職はメンバーにだけ付いている")
				end
			end
		end
		print(`ギルドの記録を確かめた数：{guildsChecked}`)
	end
	-- 処理の途中のエラー（LobbyService が拾って「失敗」と返し、警告に [Lobby] と残すもの）も不具合として数える
	local internal = {}
	for _, w in rt.warnings do
		if string.find(tostring(w), "[Lobby]", 1, true) then
			table.insert(internal, tostring(w))
		end
	end
	for i = 1, math.min(5, #internal) do
		print("INTERNAL:", string.sub(internal[i], 1, 200))
	end
	check(#internal == 0, `処理の途中のエラー {#internal} 件`)
	print(`呼び出し {calls} 回（うち回数制限で断られた {tooFast} 回）`)
	check(tooFast <= calls / 20, `回数制限で断られた呼び出しが多すぎる（{tooFast}）。テストが中まで届いていない`)
	finish(rt, "ロビーの乱暴な入力のテスト")
elseif phase == "battle" then
	math.randomseed(32 + SEED_OFFSET)
	local rt = Runtime.new()
	rt:mountProject("battle.project.json")
	rt:runServerScript("Battle")
	rt:run(1)
	local p = rt:addPlayer("Mallory")
	local other = rt:addPlayer("Other")
	rt:run(14)
	local values = garbage(rt)
	local remotes = { "UseSkill", "PlacePin", "QuickChat", "SaveSettings", "ChangeJob", "SelectSet", "LeaveRoom" }
	local sends = 0
	for _, name in remotes do
		for _, a in values do
			for _, b in { nil, 1, NaN, { dir = V3.new(0, 0, -1) }, V3.new(NaN, 0, 0), "x" } do
				rt:fireServer(name, p, a, b)
				sends += 1
			end
			rt:run(0.05)
		end
	end
	-- 倒れて復活を待つ間にも
	local h = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
	if h then
		h.Health = 0
	end
	rt:run(0.5)
	for _, a in values do
		rt:fireServer("ChangeJob", p, a)
		rt:fireServer("UseSkill", p, a, a)
	end
	rt:run(12)
	local c = p.Character
	local hum = c and c:FindFirstChildOfClass("Humanoid")
	check(hum ~= nil and hum.Health > 0, "壊れた入力のあとも復活できる")
	check(p:GetAttribute("Job") ~= nil and p:GetAttribute("Job") ~= "", "職業が壊れていない")
	-- 戦場でも、壊れた入力のあとでプレイヤーのデータが正しいこと
	local scripts2 = rt.game:GetService("ServerScriptService")
	local store = rt.requireInstance(scripts2:FindFirstChild("Common"):FindFirstChild("PlayerStore"))
	local Jobs = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Data"):FindFirstChild("Jobs"))
	local d = store.get(p)
	check(d ~= nil, "プロフィールが残っている")
	if d then
		check(#d.equipmentSets == 3 and d.activeSet >= 1 and d.activeSet <= 3 and d.activeSet == math.floor(d.activeSet), "装備セットが正しい")
		check(Jobs.byId[d.job] ~= nil, "職業が正しい")
		check(d.gold.free >= 0 and d.gold.free == math.floor(d.gold.free), "お金が正しい")
		local s = d.settings
		check(type(s.zoom) == "number" and s.zoom == s.zoom and s.zoom >= 0.7 and s.zoom <= 1.5, "設定が範囲内")
	end
	local active = p:GetAttribute("ActiveSet")
	check(active == nil or (active >= 1 and active <= 3), "選択中のセットの表示が正しい")
	_ = other
	print(`送信 {sends} 回`)
	finish(rt, "戦場の乱暴な入力のテスト")
end
