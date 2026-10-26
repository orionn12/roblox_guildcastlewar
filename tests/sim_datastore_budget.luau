-- DataStore の呼び出し回数（Roblox はサーバーごとに 1 分あたりの上限がある：読み込み 60＋人数×10、書き込みも同じ）。
-- ロビーに人がいて何もしていない間（定期的なギルドの同期・保存・ランキング取得など）に、上限の半分以下で収まること。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "budget-test" })
rt:mountProject("lobby.project.json")
local reads, writes = 0, 0
local onlyKey: string? = nil -- これ以外のプレイヤーの保存は othersAutosave に数える
local othersAutosave = 0
local perSecond: { [number]: number } = {}
local original = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = original(service, name)
	local get, update, set = handle.GetAsync, handle.UpdateAsync, handle.SetAsync
	handle.GetAsync = function(...)
		reads += 1
		return get(...)
	end
	handle.UpdateAsync = function(store, key, ...)
		writes += 1
		-- ほかのプレイヤーの自動保存（60 秒ごとにまとめて）は別に数える
		if name == "PlayerData_v1" and onlyKey and key ~= onlyKey then
			othersAutosave += 1
		end
		local sec = math.floor(rt.now)
		perSecond[sec] = (perSecond[sec] or 0) + 1
		return update(store, key, ...)
	end
	handle.SetAsync = function(...)
		writes += 1
		return set(...)
	end
	return handle
end
rt:runServerScript("Lobby")
rt:run(1)
local N = 10
local players = {}
for i = 1, N do
	table.insert(players, rt:addPlayer("P" .. i))
end
rt:run(3)
local function req(p, action, payload)
	rt:run(0.3)
	return rt:invokeServer("LobbyRequest", p, action, payload)
end
-- 2 つのギルドに分かれ、3 人は別のギルドへ申請中
for _, p in players do
	req(p, "chooseStarter", "warrior")
end
assert(req(players[1], "createGuild", { name = "予算確認団A", color = 1 }).ok, "guild A created")
assert(req(players[2], "createGuild", { name = "予算確認団B", color = 2 }).ok, "guild B created")
local codeA = req(players[1], "getState").profile.guild.id
local codeB = req(players[2], "getState").profile.guild.id
for i = 3, N do
	local code = if i % 2 == 1 then codeA else codeB
	req(players[i], "joinGuild", code)
	req(if code == codeA then players[1] else players[2], "decideRequest", { userId = players[i].UserId, accept = true, guildId = code })
end
for i = 3, 5 do
	req(players[i], "joinGuild", if i % 2 == 1 then codeB else codeA)
end
rt:run(10)

-- 何もしない 3 分間を数える
reads, writes = 0, 0
table.clear(perSecond)
rt:run(180)
local peak = 0
for _, n in perSecond do
	peak = math.max(peak, n)
end
print(string.format("放置中の書き込みの1秒あたりの最大：%d 回", peak))
assert(peak <= 3, "autosaves must be spread out, not all at the same second")
local perMinuteReads, perMinuteWrites = reads / 3, writes / 3
local limit = 60 + 10 * N
print(string.format("1分あたり 読み込み %.1f 回・書き込み %.1f 回（上限の目安 %d 回）", perMinuteReads, perMinuteWrites, limit))
assert(perMinuteReads <= limit / 2, "idle lobby reads exceed half of the per-minute budget")
assert(perMinuteWrites <= limit / 2, "idle lobby writes exceed half of the per-minute budget")
-- 1 人が存在しないギルドコードで加入申請を連打しても、サーバー全体の読み込みの上限を使い切らないこと
local spammer = players[N]
reads, writes = 0, 0
local t0 = rt.now
for i = 1, 120 do
	rt:run(0.25)
	-- ギルドコードに使う文字だけで作った、存在しないコード
	local chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	local code = "ZZ"
	local n = i
	for _ = 1, 4 do
		local k = n % #chars + 1
		code ..= string.sub(chars, k, k)
		n = n // #chars
	end
	rt:invokeServer("LobbyRequest", spammer, "joinGuild", code)
end
local minutes = (rt.now - t0) / 60
-- 放置中にもある呼び出し（自動保存など）を差し引いて、連打の分だけを見る
local spamPerMinute = reads / minutes - perMinuteReads
local spamWritesPerMinute = writes / minutes - perMinuteWrites
print(string.format("連打した人による呼び出し：1分あたり 読み込み %.1f 回・書き込み %.1f 回", spamPerMinute, spamWritesPerMinute))
assert(spamPerMinute <= limit / 3, "one player spamming guild requests must not use up the server's read budget")
assert(spamWritesPerMinute <= limit / 3, "one player spamming guild requests must not use up the server's write budget")
-- 「DataStore を使う操作」（LobbyService.StoreActions）に入っていない操作は、連打しても DataStore をほとんど使わないこと
-- （一覧に入れ忘れた重い操作があれば、ここで分かる）
local fs = require("@lune/fs")
local storeActions = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Lobby"):FindFirstChild("LobbyService")).StoreActions
local heavy = {}
for name in string.gmatch(fs.readFile("src/server/lobby/LobbyService.luau"), "\nhandlers%.([%a_]+)%s*=") do
	if not storeActions[name] then
		reads, writes, othersAutosave = 0, 0, 0
		onlyKey = "u_" .. players[1].UserId
		for _ = 1, 20 do
			rt:run(0.3)
			rt:invokeServer("LobbyRequest", players[1], name, nil)
		end
		onlyKey = nil
		writes -= othersAutosave
		if reads > 10 or writes > 3 then
			table.insert(heavy, `{name}（読み込み {reads}・書き込み {writes}）`)
		end
	end
end
print("一覧の外で DataStore を多く使う操作：" .. (if #heavy == 0 then "なし" else table.concat(heavy, ", ")))
assert(#heavy == 0, "actions outside StoreActions must not hit the DataStore heavily: " .. table.concat(heavy, ", "))
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ DataStore の呼び出し回数のテスト OK")
