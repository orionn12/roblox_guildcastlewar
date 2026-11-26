-- 本番の経路の統合テスト（ロビー → 戦場 → ロビー）。
--   lune run tests/sim_live.luau lobby   … ロビーでフラッグを集めて出撃（予約サーバー・テレポート）
--   lune run tests/sim_live.luau battle  … 戦場で対戦情報を読み、試合をして結果を保存し、ロビーへ戻す
-- DataStore / MemoryStore の中身は build/sim_store.json でロビーから戦場へ受け渡す。
-- 本番と同じく「Studio ではない」「PlaceId が設定済み」の状態で動かす。
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Runtime = require("./sim/Runtime")

local phase = process.args[1] or "lobby"
local STORE_FILE = process.args[2] or "build/sim_store.json"
local LOBBY_PLACE, BATTLE_PLACE = 111, 222
local NAMES = { "Alice", "Bob", "Carol", "Dave" }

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
		for _, w in rt.warnings do
			print("warn:", w)
		end
		print("\n✗ " .. table.concat(failures, "\n✗ "))
		process.exit(1)
	end
	print(`\n✓ {label} OK`)
end

local function setPlaces(rt)
	local Config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
	Config.LobbyPlaceId = LOBBY_PLACE
	Config.BattlePlaceId = BATTLE_PLACE
	return Config
end

if phase == "lobby" then
	math.randomseed(2026)
	local rt = Runtime.new({ live = true, jobId = "lobby-1" })
	rt:mountProject("lobby.project.json")
	setPlaces(rt)
	rt:runServerScript("Lobby")
	rt:run(1)
	local players = {}
	for _, n in NAMES do
		table.insert(players, rt:addPlayer(n))
	end
	rt:run(2)
	local alice, bob, carol, dave = players[1], players[2], players[3], players[4]
	local function req(p, action, payload)
		rt:run(0.3)
		return rt:invokeServer("LobbyRequest", p, action, payload) or { ok = false }
	end

	for i, p in players do
		check(req(p, "chooseStarter", ({ "warrior", "scout", "mage", "archer" })[i]).ok, `{p.Name} が最初の職業を選ぶ`)
	end
	local a = req(alice, "createGuild", { name = "赤の旗団", color = 1 })
	check(a.ok, "ギルド作成（赤）")
	local redId = req(alice, "getState").profile.guild.id
	check(req(bob, "joinGuild", redId).ok, "Bob が赤に加入申請")
	check(req(alice, "decideRequest", { userId = bob.UserId, accept = true }).ok, "Alice が Bob を承認")
	check(req(carol, "createGuild", { name = "青の旗団", color = 2 }).ok, "ギルド作成（青）")
	local blueId = req(carol, "getState").profile.guild.id
	check(req(alice, "raiseFlag").ok, "Alice がフラッグ")
	check(req(bob, "raiseFlag").ok, "Bob がフラッグ")
	check(req(carol, "raiseFlag").ok, "Carol がフラッグ")
	check(req(dave, "sortie").ok, "Dave（未所属）が自動割り振りで出撃")

	-- カウントダウン（30 秒）→ 出撃
	rt:run(45)
	check(rt.reserved == 1, `予約サーバーは 1 つだけ作られる（{rt.reserved}）`)
	local sent = {}
	local code = nil
	for _, t in rt.teleports do
		check(t.placeId == BATTLE_PLACE, "戦場へ送る")
		code = t.accessCode
		for _, n in t.players do
			sent[n] = (sent[n] or 0) + 1
		end
	end
	for _, n in NAMES do
		check(sent[n] == 1, `{n} が 1 回だけ戦場へ送られる（{sent[n] or 0}）`)
	end
	check(code ~= nil, "予約サーバーの入室コードが付いている")

	-- 対戦情報（MemoryStore）
	local snap = rt.stores.snapshot()
	local matchEntry = snap.memory["MatchInfo_v1"] and snap.memory["MatchInfo_v1"]["psid-1"]
	check(matchEntry ~= nil, "対戦情報が書かれている")
	if matchEntry then
		local info = matchEntry.value
		local members = 0
		for _ in info.members do
			members += 1
		end
		check(members == 4, `対戦情報のメンバーが 4 人（{members}）`)
		check(info.mercenaries[tostring(dave.UserId)] == true, "Dave は傭兵")
		check(info.flags[redId] ~= nil and info.flags[blueId] ~= nil, "フラッグが 2 本")
	end
	-- 送る前に保存してロックを外している
	for _, p in players do
		local rec = snap.data["PlayerData_v1"] and snap.data["PlayerData_v1"]["u_" .. p.UserId]
		check(rec ~= nil, `{p.Name} のデータが保存されている`)
		check(rec ~= nil and rec.lock == nil, `{p.Name} のロックが外れている`)
	end
	-- 見るべき数字（設計書 11.10 O-2）
	local function analytics(kind, name)
		local n = 0
		for _, a in rt.analytics do
			if a.kind == kind and (name == nil or a.name == name) then
				n += 1
			end
		end
		return n
	end
	check(analytics("onboarding", "EnterLobby") == 4, `ロビー到着の記録（{analytics("onboarding", "EnterLobby")}）`)
	check(analytics("onboarding", "ChooseClass") == 4, "職業選びの記録")
	check(analytics("onboarding", "JoinFlag") == 4, "フラッグ参加の記録")
	check(analytics("custom", "FlagWaitSeconds") == 4, `待ち時間の記録（{analytics("custom", "FlagWaitSeconds")}）`)
	-- Initialize the late joiner through the same lobby starter choice as the
	-- other players, then carry that saved equipment into the battle.
	local frank = rt:addPlayer("Frank", function(p)
		p.UserId = 1006
	end)
	rt:run(2)
	check(req(frank, "chooseStarter", "warrior").ok, "途中参加者もロビーで初期装備を受け取る")
	rt:removePlayer(frank)
	rt:run(2)
	snap = rt.stores.snapshot()
	fs.writeDir("build")
	fs.writeFile(STORE_FILE, serde.encode("json", { snapshot = snap, redId = redId, blueId = blueId }))
	print(`出撃：{#rt.teleports} 回のテレポート、書き込み {rt.stores.writes} 回`)
	finish(rt, "本番経路（ロビー → 出撃）")
elseif phase == "battle" then
	math.randomseed(7)
	local saved = serde.decode("json", fs.readFile(STORE_FILE))
	local rt = Runtime.new({ live = true, jobId = "battle-1", privateServerId = "psid-1", storeSnapshot = saved.snapshot })
	rt:mountProject("battle.project.json")
	local Config = setPlaces(rt)
	Config.Match.DurationSeconds = 320 -- 参加報酬（5 分以上）がもらえる長さ
	rt:runServerScript("Battle")
	rt:run(1)
	local players = {}
	for _, n in NAMES do
		table.insert(players, rt:addPlayer(n))
	end
	-- 招かれていない人（参加券もない）はロビーへ戻される
	local eve = rt:addPlayer("Eve")
	rt:run(5)
	local eveSent = false
	for _, t in rt.teleports do
		if table.find(t.players, "Eve") and t.placeId == LOBBY_PLACE then
			eveSent = true
		end
	end
	check(eveSent, "招かれていない人はロビーへ戻される")
	_ = eve

	-- 途中参加：参加券を持つ Frank（赤）
	rt.stores.sortedMap("Tickets_v1").SetAsync(nil, "1006", {
		privateServerId = "psid-1",
		guildId = saved.redId,
		guildName = "赤の旗団",
		color = { 200, 60, 60 },
		mercenary = false,
		open = true,
	}, 120)
	local frank = rt:addPlayer("Frank")
	rt:run(2)
	check(frank:GetAttribute("GuildId") == saved.redId, "参加券で途中参加できる（赤）")
	local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
	check(store.get(frank).starterChosen, "途中参加者の初期装備が戦場へ引き継がれる")
	check(players[4]:GetAttribute("GuildId") == saved.blueId, "Dave は青（傭兵）")

	-- Deterministic opening duel: random walking cannot guarantee a hit through
	-- the castle walls. Use real player skills in one unobstructed map cell before
	-- letting the match simulation continue. Never inject damage or contribution.
	rt:run(6)
	local combatOpening = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
	local matchOpening = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
	local mapOpening, builtOpening = matchOpening.getMap()
	local geoOpening = rt.requireInstance(rt.game.ReplicatedStorage.Shared.MapGeometry)
	local ox, oz = geoOpening.cellCenter(builtOpening.dims, mapOpening.entrances[1], 1)
	local enemy = players[3]
	combatOpening.graceMovement(frank.Character, 3)
	combatOpening.graceMovement(enemy.Character, 3)
	frank.Character:PivotTo(roblox.CFrame.new(ox, 3, oz))
	enemy.Character:PivotTo(roblox.CFrame.new(ox + 4, 3, oz))
	rt:fireServer("UseSkill", enemy, 1, { dir = roblox.Vector3.new(-1, 0, 0) })
	rt:run(0.2)
	rt:fireServer("UseSkill", frank, 1, { dir = roblox.Vector3.new(1, 0, 0) })
	rt:run(0.3)
	for _, e in combatOpening.allEntities() do
		if e.player == frank then
			check(e.contribution.damage > 0, "途中参加者の初撃が実際に敵へ命中する")
			print("Opening duel damage", e.contribution.damage)
		end
	end

	-- 戦う（近くの敵へ技）
	local Vector3 = roblox.Vector3
	local function fight(p)
		local c = p.Character
		local root = c and c:FindFirstChild("HumanoidRootPart")
		if not root then
			return
		end
		local pos = root.CFrame.Position
		if pos.Z > 0 then
			root.CFrame = roblox.CFrame.new(pos.X, pos.Y, math.max(-5, pos.Z - 4))
			pos = root.CFrame.Position
		end
		local best = nil
		local nearest = math.huge
		for _, m in rt.workspace:GetChildren() do
			if m:IsA("Model") and m ~= c and m:GetAttribute("Combatant") and m:GetAttribute("GuildId") ~= p:GetAttribute("GuildId") then
				local r = m:FindFirstChild("HumanoidRootPart")
				local humanoid = m:FindFirstChildOfClass("Humanoid")
				local distance = r and (r.CFrame.Position - pos).Magnitude or math.huge
				if r and humanoid and humanoid.Health > 0 and distance < nearest then
					best, nearest = r.CFrame.Position, distance
				end
			end
		end
		if best then
			-- 近づく（見張りに掛からない速さ）
			local d = Vector3.new(best.X - pos.X, 0, best.Z - pos.Z)
			if d.Magnitude > 6 then
				root.CFrame = roblox.CFrame.new(pos + d.Unit * math.min(2.5, d.Magnitude - 5))
			end
			local skillIdx = math.random(1, 4)
			if d.Magnitude <= 8 and (p == frank or math.random() < 0.5) then
				skillIdx = 1
			end
			rt:fireServer("UseSkill", p, skillIdx, { dir = if d.Magnitude > 0.1 then d.Unit else Vector3.new(0, 0, -1), target = best })
		end
	end
	local published = false
	local ended = false
	local left = false
	local frankLeft = false
	local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
	local frankContribution = nil
	local damageBeforeLeave = 0
	for step = 1, 3000 do
		rt:run(0.3, 0.1)
		for _, p in players do
			fight(p)
		end
		if not frankLeft then
			fight(frank)
			for _, entity in combat.allEntities() do
				if entity.player == frank then
					frankContribution = entity.contribution
				end
			end
			-- 途中で抜ける（戦績は抜けるときに保存される）
			if step == 500 then
				damageBeforeLeave = if frankContribution then frankContribution.damage else 0
				check(damageBeforeLeave > 0, "保存確認の前に途中参加者が実際の技でダメージを与えた")
				rt:removePlayer(frank)
				frankLeft = true
			end
		end
		local battles = rt.stores.snapshot().memory["Battles_v1"]
		if battles and battles["psid-1"] then
			published = true
		end
		-- 試合後はギルドの雑談ルーム。全員「ロビーへ戻る」を押す
		if not left then
			for _, f in rt:remoteFired("Feed") do
				if f.args[1].t == "rooms" then
					left = true
				end
			end
			if left then
				rt:run(3)
				for _, p in players do
					rt:fireServer("LeaveRoom", p)
				end
			end
		end
		for _, t in rt.teleports do
			if t.placeId == LOBBY_PLACE and table.find(t.players, "Alice") then
				ended = true
			end
		end
		if ended then
			break
		end
	end
	check(published, "進行中の大戦の状況がロビー向けに書かれている")
	check(left, "試合のあとギルドの雑談ルームが開く")
	check(ended, "雑談ルームからロビーへ戻れる")

	-- 結果の保存
	local snap = rt.stores.snapshot()
	for _, p in players do
		local rec = snap.data["PlayerData_v1"]["u_" .. p.UserId]
		check(rec and rec.stats.matches == 1, `{p.Name} の戦績が保存されている`)
		check(rec and rec.lastResult ~= nil, `{p.Name} の前回の結果が保存されている`)
		check(rec and rec.gold.free > Config.Gacha.StarterGold, `{p.Name} に行動に応じたお金（{rec and rec.gold.free}）`)
		check(rec and rec.achievements == nil and rec.xp == nil and rec.title == nil, "match result must not restore removed progression fields")
		check(
			rec
				and rec.gold.free
					<= Config.Gacha.StarterGold + math.floor(
						Config.Money.MatchCap * Config.Money.GuildRate * (1 + Config.Money.DailyBattleRate + Config.Money.DailyWinRate)
					)
		)
	end
	local frankRec = snap.data["PlayerData_v1"]["u_" .. frank.UserId]
	check(frankRec and frankRec.stats.damage > 0, `途中で抜けた人の与ダメージが保存されている（{frankRec and frankRec.stats.damage}）`)
	check(frankRec and frankRec.stats.damage == math.floor(damageBeforeLeave), "途中離脱前の実ダメージと保存した整数値が一致")
	check(frankRec and frankRec.stats.matches == 1 and frankRec.stats.wins == 0, "途中離脱は1試合の敗北として保存")
	check(frankRec and frankRec.lastResult.reason == "leftEarly" and not frankRec.lastResult.won, "途中離脱の結果が保存")
	check(frankRec and frankRec.gold.free > Config.Gacha.StarterGold, "途中離脱でも行動に応じたお金が保存")
	local aliceRec = snap.data["PlayerData_v1"]["u_" .. players[1].UserId]
	check(aliceRec and type(aliceRec.lastResult.matchId) == "string", "前回の結果に試合IDが付いている")
	local enter, finished, money = 0, 0, 0
	for _, a in rt.analytics do
		if a.kind == "onboarding" and a.name == "EnterBattle" then
			enter += 1
		elseif a.kind == "onboarding" and a.name == "FinishBattle" then
			finished += 1
		elseif a.kind == "economy" and a.flow == "Source" and a.sku == "match" then
			money += 1
		end
	end
	check(enter == 5, `戦場到着の記録（{enter}）`)
	check(finished == 4, `試合完了の記録（{finished}）`)
	check(money == 5, `試合のお金は 1 人 1 回だけ記録（{money}）`)
	local guilds = snap.data["Guilds_v1"]
	check(guilds and guilds["g_" .. saved.redId].stats.matches == 1, "赤ギルドの戦績")
	check(guilds and guilds["g_" .. saved.redId].recentMatches[1] == aliceRec.lastResult.matchId, "ギルドにも同じ試合IDが記録されている")
	check(guilds and guilds["g_" .. saved.blueId].stats.matches == 1, "青ギルドの戦績")
	check(snap.data["WeaponStats_v1"] ~= nil, "武器ごとのダメージの集計が保存されている")
	local rankingData = snap.data["GuildRanking_v1"]
	check(rankingData ~= nil and rankingData[saved.redId] ~= nil and rankingData[saved.blueId] ~= nil, "ギルドランキングに載っている")
	fs.writeFile(STORE_FILE, serde.encode("json", { snapshot = snap, redId = saved.redId, blueId = saved.blueId }))
	local kills = 0
	for _, f in rt:remoteFired("Feed") do
		if f.args[1].t == "kill" then
			kills += 1
		end
	end
	print(`早回し {math.floor(rt.now)} 秒 / 撃破 {kills} / テレポート {#rt.teleports} 回 / 書き込み {rt.stores.writes} 回`)
	finish(rt, "本番経路（戦場 → 結果 → ロビー）")
elseif phase == "return" then
	-- 試合参加者専用の同じ城内ロビー：結果・陣営復元・通常の再出撃まで。
	local saved = serde.decode("json", fs.readFile(STORE_FILE))
	local reservation = nil
	for key, record in (saved.snapshot.memory.PostMatchLobbies_v1 or {}) do
		if string.sub(key, 1, 6) ~= "match_" and record.value.members["1001"] then
			reservation = record.value
			break
		end
	end
	check(reservation ~= nil, "試合後の予約ロビーと固定名簿が保存されている")
	local rt =
		Runtime.new({ live = true, jobId = "lobby-2", privateServerId = reservation and reservation.privateServerId or "", storeSnapshot = saved.snapshot })
	rt:mountProject("lobby.project.json")
	setPlaces(rt)
	rt:runServerScript("Lobby")
	rt:run(1)
	local alice = rt:addPlayer("Alice")
	rt:run(5)
	check(alice:GetAttribute("PostMatchLobby") == true and alice.Team ~= nil, "新しいロビーで元陣営を復元する")
	local s = rt:invokeServer("LobbyRequest", alice, "getState")
	check(s and s.ok, "getState")
	check(s and s.profile.lastResult ~= nil, "前回の大戦の結果が届く")
	-- 11/9 ユーザー指示：結果は1回だけ。出したら既読にして、入り直したときにもう一度出さない
	check(s and s.profile.lastResult and not s.profile.lastResult.seen, "戻った直後の結果はまだ出していない")
	local matchId = s and s.profile.lastResult and s.profile.lastResult.matchId
	check(not rt:invokeServer("LobbyRequest", alice, "lastResultSeen", "other-match").ok, "別の試合IDでは既読にしない")
	check(rt:invokeServer("LobbyRequest", alice, "lastResultSeen", matchId).ok, "結果を出したら既読にする")
	local again = rt:invokeServer("LobbyRequest", alice, "getState")
	check(again and again.profile.lastResult and again.profile.lastResult.seen == true, "入り直しても既読のまま（もう一度出さない）")
	check(s and s.profile.stats.matches == 1, "戦績が引き継がれている")
	check(s and s.profile.guild ~= nil and s.profile.guild.stats.matches == 1, "ギルドの戦績が見える")
	local ranking = s and s.board.ranking or {}
	check(#ranking == 2, `ランキングに 2 ギルド（{#ranking}）`)
	local weekly = s and s.board.weeklyRanking or {}
	check(#weekly == 2, `週間ランキングに 2 ギルド（{#weekly}）`)
	-- ランキングにいない枠へ無地の旗を立てない（会社 #120）。
	local bannerFolder = rt.workspace:FindFirstChild("Lobby") and rt.workspace.Lobby:FindFirstChild("RankBanners")
	local owners = {}
	for _, m in (bannerFolder and bannerFolder:GetChildren() or {}) do
		table.insert(owners, m:GetAttribute("Owner") or "")
	end
	check(#owners == 2, `実在する順位の大旗だけが2本立つ（{#owners}）`)
	local hung = 0
	for _, o in owners do
		if o ~= "" then
			hung += 1
		end
	end
	check(hung == 2, `ランキングの 2 ギルドが大旗に掲げられる（{hung}）`)
	local sortie = rt:invokeServer("LobbyRequest", alice, "sortie")
	check(sortie and sortie.ok, "試合後ロビーから普通の出撃を要求できる")
	rt:run(18)
	local leftForBattle = false
	for _, teleport in rt.teleports do
		if teleport.placeId == BATTLE_PLACE and table.find(teleport.players, alice.Name) then
			leftForBattle = true
		end
	end
	check(leftForBattle, "専用ロビーから次の戦場へ出撃する")
	finish(rt, "本番経路（試合後ロビー → 結果/陣営 → 再出撃）")
end
