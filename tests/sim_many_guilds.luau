-- ギルドの多い試合の本番の経路（設計書 11.1b：1 試合のギルド数に上限はない）
--   lune run tests/sim_many_guilds.luau lobby  … 16 人がそれぞれギルドを作って部屋を開き、出撃する
--   lune run tests/sim_many_guilds.luau battle … 16 ギルドで試合をして、全ギルドの結果が残ることを確かめる
-- DataStore / MemoryStore の中身は build/sim_many_guilds.json で受け渡す（sim_live と同じ形）。
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local Runtime = require("./sim/Runtime")

local phase = process.args[1] or "lobby"
local STORE_FILE = "build/sim_many_guilds.json"
local LOBBY_PLACE, BATTLE_PLACE = 111, 222
local COUNT = tonumber(process.args[2]) or 16 -- 2 つ目の引数で人数（＝ギルドの数）を変えられる。1 サーバーの上限は 40 人
local JOBS = { "warrior", "scout", "mage", "archer" }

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
	print(`✓ {label} OK`)
end

local function setPlaces(rt)
	local Config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
	Config.LobbyPlaceId = LOBBY_PLACE
	Config.BattlePlaceId = BATTLE_PLACE
	return Config
end

local function names(): { string }
	local list = {}
	for i = 1, COUNT do
		table.insert(list, "G" .. i)
	end
	return list
end

if phase == "lobby" then
	math.randomseed(16)
	local rt = Runtime.new({ live = true, jobId = "lobby-many" })
	rt:mountProject("lobby.project.json")
	setPlaces(rt)
	rt:runServerScript("Lobby")
	rt:run(1)
	local players = {}
	for _, n in names() do
		table.insert(players, rt:addPlayer(n))
	end
	rt:run(2)
	local function req(p, action, payload)
		rt:run(0.3)
		return rt:invokeServer("LobbyRequest", p, action, payload) or { ok = false }
	end
	local guildIds = {}
	for i, p in players do
		check(req(p, "chooseStarter", JOBS[(i - 1) % #JOBS + 1]).ok, `{p.Name} が最初の職業を選ぶ`)
		req(p, "tutorialDone")
		local made = req(p, "createGuild", { name = "多数団" .. i, color = (i - 1) % 10 + 1 })
		check(made.ok, `{p.Name} がギルドを作る`)
		local st = req(p, "getState")
		table.insert(guildIds, st.profile and st.profile.guild and st.profile.guild.id or "")
	end
	-- 所属ギルドが16室を超えても、一般ロビーは部屋を取り合わない。
	for i = 1, 16 do
		check(rt.workspace.Lobby["TeamRoomBanner" .. i]:GetAttribute("TeamId") == "", `一般ロビーの旗部屋{i}は空き`)
	end
	-- 同時に届いた出撃要求を1回の割り当てで処理する。旧30秒待機は使わない。
	for _, p in players do
		check(rt:invokeServer("LobbyRequest", p, "sortie").ok, `{p.Name} が主ギルドで出撃する`)
	end
	-- 秒読み → 出撃
	rt:run(60)
	local sent = 0
	for _, t in rt.teleports do
		if t.placeId == BATTLE_PLACE then
			sent += #t.players
		end
	end
	check(sent == COUNT, `全員が戦場へ送られる（{sent}/{COUNT}）`)
	local codes = {}
	local battles = 0
	for _, t in rt.teleports do
		if t.placeId == BATTLE_PLACE and t.accessCode and not codes[t.accessCode] then
			codes[t.accessCode] = true
			battles += 1
		end
	end
	check(battles == 1, `同時に届いた出撃要求は1つの戦場へ割り当てる（戦場 {battles} 個）`)
	local snap = rt.stores.snapshot()
	fs.writeDir("build")
	fs.writeFile(STORE_FILE, serde.encode("json", { snapshot = snap, guildIds = guildIds }))
	finish(rt, `ギルドの多い試合：ロビー（{COUNT} ギルドが出撃）`)
elseif phase == "battle" then
	math.randomseed(17)
	local saved = serde.decode("json", fs.readFile(STORE_FILE))
	local snap0 = saved.snapshot
	local psid = nil
	for id in (snap0.memory["MatchInfo_v1"] or {}) do
		psid = id
	end
	check(psid ~= nil, "対戦情報が書かれている")
	local rt = Runtime.new({ live = true, jobId = "battle-many", privateServerId = psid, storeSnapshot = snap0 })
	rt:mountProject("battle.project.json")
	local Config = setPlaces(rt)
	Config.Match.DurationSeconds = 120
	-- 11/30：この検査は16ギルドの出撃→結果の保存を確かめるもの。兵士の補充（1ギルド5人まで）まで入れると
	-- 人16＋兵64が同時に動き、模擬が1時間以上かかる。兵士はsim_corps/sim_corps_loadで確かめるので、ここでは補充しない（各ギルド人1人＝5人の枠を1に）。
	Config.Match.SoldierTeamSize = 1
	rt:runServerScript("Battle")
	rt:run(1)
	local players = {}
	for _, n in names() do
		table.insert(players, rt:addPlayer(n))
	end
	rt:run(40)
	-- 全員が別々のギルドで入り、チームの色も別々
	local seen = {}
	local distinct = 0
	for _, p in players do
		local gid = p:GetAttribute("GuildId")
		if gid and not seen[gid] then
			seen[gid] = true
			distinct += 1
		end
	end
	check(distinct == COUNT, `全員が自分のギルドで入る（{distinct}/{COUNT}）`)
	local colors = {}
	local teams = 0
	for _, team in rt.game:GetService("Teams"):GetChildren() do
		teams += 1
		local n = team.TeamColor.Name
		check(not colors[n], `チームの色が重ならない（{n}）`)
		colors[n] = true
	end
	check(teams >= COUNT, `ギルドごとのチーム（{teams}）`)
	-- 試合を最後まで（結果の保存まで）
	rt:run(Config.Match.DurationSeconds + 30)
	local results = 0
	for _, f in rt:remoteFired("Feed") do
		if type(f.args[1]) == "table" and f.args[1].t == "result" then
			results += 1
		end
	end
	check(results >= COUNT, `全員に結果が届く（{results}/{COUNT}）`)
	local snap = rt.stores.snapshot()
	local guilds = snap.data["Guilds_v1"] or {}
	local queued = snap.data["GuildResultQueue_v1"] or {}
	local recorded = 0
	for _, gid in saved.guildIds do
		local g = guilds["g_" .. gid]
		if g and g.stats and g.stats.matches == 1 then
			recorded += 1
		end
	end
	local queuedCount = 0
	for _ in queued do
		queuedCount += 1
	end
	check(recorded + queuedCount >= COUNT, `全ギルドの試合結果が残る（反映 {recorded}・順番待ち {queuedCount} / {COUNT}）`)
	print(
		`ギルド {distinct}・チーム {teams}・結果 {results}・ギルドの戦績 {recorded}（順番待ち {queuedCount}）・書き込み {rt.stores.writes} 回`
	)
	finish(rt, `ギルドの多い試合：戦場（{COUNT} ギルド）`)
end
