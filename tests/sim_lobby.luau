-- ロビーサーバーの統合テスト：lune run tests/sim_lobby.luau
-- 模擬環境でロビーのサーバーコードを動かし、クライアントからの操作（LobbyRequest）を一通り試す。
local process = require("@lune/process")
local Runtime = require("./sim/Runtime")

math.randomseed(777)
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
-- 未設定商品と旧paid残高の回帰ケース。登録商品の直接抽選はsim_castle_lobby_returnで検証。
local baselineConfig = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
for _, product in baselineConfig.Products do
	product.productId = 0
end
rt:runServerScript("Lobby")
rt:run(1)

local players = {}
for i = 1, 5 do
	players[i] = rt:addPlayer("P" .. i)
end
rt:run(2)

local failures = {}
local function check(cond, msg)
	if not cond then
		table.insert(failures, msg)
	end
end
-- DataStore・MemoryStore を読み書きする操作は、サーバー側で 2 秒に 1 回（まとめて 5 回まで）に制限している
local STORE_ACTIONS = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Lobby"):FindFirstChild("LobbyService")).StoreActions
local function req(p, action, payload)
	rt:run(if STORE_ACTIONS[action] then 2.1 else 0.3) -- 1 人あたりの回数制限に掛からない間隔
	-- #370: explicit queue membership below is a server fixture, not a public selector.
	if action == "joinFlag" then
		local maker = rt.requireInstance(rt.game.ServerScriptService.Lobby.Matchmaker)
		local gid = if type(payload) == "table" then payload.guildId else payload
		local allowed, reason = maker.joinFlag(p, gid)
		return { ok = allowed, message = if reason then { key = reason } else nil }
	end
	local r = rt:invokeServer("LobbyRequest", p, action, payload)
	return r or { ok = false, message = { key = "none" } }
end
local function keyOf(r)
	return r.message and r.message.key
end

local p1, p2, p3, p4, p5 = players[1], players[2], players[3], players[4], players[5]
rt.friends[p4.UserId .. ":" .. p2.UserId] = true
local Config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
local MatchRules = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("MatchRules"))
local GuildStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("GuildStore"))
local MatchBridge = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("MatchBridge"))

local function countMembers(t: { [any]: any }?): number
	if not t then
		return 0
	end
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- 最初の職業選び（設計書 4.10）
local s = req(p1, "getState")
check(s.ok and s.profile ~= nil, "getState")
check(s.profile.starterChosen == false, "最初は職業を選んでいない")
check(#s.profile.items == 0, "最初は装備を持っていない")
check(s.profile.gold.free == Config.Gacha.StarterGold, "最初のお金")
check(keyOf(req(p1, "rollGacha", 1)) == "starter.chooseFirst", "職業を選ぶまでガチャは引けない")
check(not req(p1, "chooseStarter", "twinblade").ok, "特殊職は選べない")
check(req(p1, "chooseStarter", "mage").ok, "マジシャンを選べる")
check(not req(p1, "chooseStarter", "warrior").ok, "2 回は選べない")
s = req(p1, "getState")
check(s.profile.job == "mage", "職業がマジシャン")
check(#s.profile.items == 8, "初期装備 8 個")
local filled = 0
for _, id in s.profile.loadout.actives do
	if id ~= "" then
		filled += 1
	end
end
check(filled == 4, "マジシャンの武器スロットが 4 つ埋まる")
check(s.profile.activeSet == 1, "初期アクティブセットは 1")
check(s.profile.equipmentSets and #s.profile.equipmentSets == 3, "装備セットが 3 つ（E-9）")
check(req(p1, "selectSet", 2).ok, "セット 2 へ切り替え")
check(req(p1, "getState").profile.activeSet == 2, "アクティブセットが 2 になる")
check(req(p1, "selectSet", 1).ok, "セット 1 へ戻す")
check(not req(p1, "setEquipmentSetLabel", { setIndex = 1, label = "old" }).ok, "廃止したメモAPIは拒否")
for _, p in { p2, p3, p4, p5 } do
	check(req(p, "chooseStarter", "warrior").ok, p.Name .. " が戦士を選ぶ")
end

-- ガチャ（お金）
local info = req(p1, "gachaInfo")
check(info.ok and #info.pool > 0, "gachaInfo")
local sum = 0
for _, e in info.pool do
	sum += e.percent
end
check(math.abs(sum - 100) < 1e-6, "確率の合計が 100%")
local roll = req(p1, "rollGacha", 11)
check(roll.ok and #roll.results == 11, "1000で11連が引ける")
check(req(p1, "getState").profile.gold.free == Config.Gacha.StarterGold - 10 * Config.Gacha.PullCost, "お金が 10 回分減る")
-- 最初のお金（15回分）の残りを使い切る
for _ = 1, math.floor(Config.Gacha.StarterGold / Config.Gacha.PullCost) - 10 do
	check(req(p1, "rollGacha", 1).ok, "残りのお金で1回引ける")
end
check(keyOf(req(p1, "rollGacha", 1)) == "gacha.notEnough", "お金が無いと引けない")
Config.Products.GachaOnce.productId = 0
check(keyOf(req(p1, "buyGold", "GachaOnce")) == "shop.notReady", "商品 ID が未設定なら売らない")

-- 制限対象・照会失敗の人は、以前購入した通貨を持っていても無料分だけ使える。
local policy = rt.services.PolicyService.GetPolicyInfoForPlayerAsync
rt.services.PolicyService.GetPolicyInfoForPlayerAsync = function(_, player)
	if player == p4 then
		error("injected policy failure")
	end
	return { ArePaidRandomItemsRestricted = true }
end
local storeForPolicy = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
for _, p in { p3, p4 } do
	storeForPolicy.update(p, function(d)
		d.gold = { free = Config.Gacha.PullCost, paid = 1000 }
	end)
	check(req(p, "rollGacha", 1).ok, "制限対象でも無料通貨で抽選できる")
	check(keyOf(req(p, "rollGacha", 1)) == "gacha.paidRestricted", "購入通貨は制限対象・照会失敗時に消費しない")
	check(storeForPolicy.get(p).gold.paid == 1000, "制限で残高は減らない")
end
rt.services.PolicyService.GetPolicyInfoForPlayerAsync = policy

-- 同時に届いた 2 つの「1 回引く」：購入したお金 1 回分しかないとき、1 回だけ引ける（もう 1 つはお金が足りずに断る）。
-- 地域の規則の確認（PolicyService）を待っている間に、もう 1 つの要求が届く。いまは 1 人の要求を 1 つずつ処理する（busy）ので
-- 2 つ目は断られる。ガチャの側でも、お金を使う直前に改めて確かめている（busy の仕組みが変わっても守るため）
rt.services.PolicyService.GetPolicyInfoForPlayerAsync = function()
	rt.task.wait(0.5)
	return { ArePaidRandomItemsRestricted = false }
end
storeForPolicy.update(p2, function(d)
	d.gold = { free = 0, paid = Config.Gacha.PullCost }
end)
local itemsBefore = 0
for _ in storeForPolicy.get(p2).items do
	itemsBefore += 1
end
local pointsBefore = storeForPolicy.get(p2).points
local lobbyRemote = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Remotes"):FindFirstChild("LobbyRequest")
local invoke = rt.invokeHandlers[lobbyRemote:GetAttribute("__simid")]
local concurrent = {}
for i = 1, 2 do
	rt:spawn(function()
		concurrent[i] = invoke(p2, "rollGacha", 1)
	end)
end
rt:run(3)
local okCount = 0
for i = 1, 2 do
	if concurrent[i] and concurrent[i].ok then
		okCount += 1
	end
end
local itemsAfter = 0
for _ in storeForPolicy.get(p2).items do
	itemsAfter += 1
end
local gained = (itemsAfter - itemsBefore) + (if storeForPolicy.get(p2).points > pointsBefore then 1 else 0)
check(okCount == 1, `同時の 2 回の要求で引けるのは 1 回だけ（{okCount} 回）`)
check(
	storeForPolicy.get(p2).gold.paid == 0 and storeForPolicy.get(p2).gold.free == 0,
	"お金はちょうど 1 回分だけ減る（マイナスにならない）"
)
check(gained <= 1, `手に入ったのは 1 回分まで（{gained}）`)
rt.services.PolicyService.GetPolicyInfoForPlayerAsync = policy

-- 職業と装備
check(not req(p1, "setJob", "twinblade").ok, "特殊職は交換前には選べない")
check(req(p1, "setJob", "warrior").ok, "戦士にできる")
check(not req(p1, "equip", { kind = "active", slot = 1, item = "staff_fireball" }).ok, "剣のスロットに杖は付けられない")
check(req(p1, "equip", { kind = "active", slot = 1, item = "" }).ok, "外すことはできる")
check(not req(p1, "equip", { kind = "active", slot = 99, item = "" }).ok, "ないスロット")
check(not req(p1, "equip", "garbage").ok, "変な入力")
check(req(p1, "setJob", "mage").ok, "マジシャンに戻す")

-- 交換所
local ex = req(p1, "exchangeInfo")
check(ex.ok and #ex.catalog > 0, "exchangeInfo")
check(not req(p1, "exchange", "job:twinblade").ok, "ポイントが足りない")
check(not req(p1, "exchange", "no_such_item").ok, "ない品物")

-- ギルド：作成・申請・承認・役職・権限・参加範囲
check(req(p1, "createGuild", { name = "テスト騎士団", color = 2 }).ok, "ギルドを作れる")
local g = req(p1, "getState").profile.guild
check(g ~= nil and g.name == "テスト騎士団" and g.myRole == "master", "作った人はマスター")
local code = if g then g.id else ""
check(not req(p4, "createGuild", { name = "テスト騎士団" }).ok, "同じ名前は使えない")
check(not req(p4, "createGuild", { name = "ab" }).ok, "短すぎる名前")
check(keyOf(req(p2, "joinGuild", code)) == "guild.requested", "コードで加入を申請できる")
check(req(p2, "getState").profile.guild == nil, "承認されるまでは未所属")
check(req(p3, "joinGuild", code).ok, "P3 も申請")
g = req(p1, "getState").profile.guild
check(g and #g.pending == 2, "申請が 2 件見える")
check(req(p1, "decideRequest", { userId = p2.UserId, accept = true }).ok, "承認できる")
check(req(p1, "decideRequest", { userId = p3.UserId, accept = false }).ok, "却下できる")
check(req(p2, "getState").profile.guild ~= nil, "承認されたら所属になる")
local p3state = req(p3, "getState").profile
check(p3state.guild == nil and p3state.pendingGuild == nil, "却下されたら申請が消える")

-- C-44: 申請者本人へ承認・却下のリアルタイム通知が届くことの検証
local p2NotifiedApproved, p3NotifiedRejected = false, false
for _, f in rt:remoteFired("Notify") do
	local m = f.args[1]
	if type(m) == "table" then
		if f.to == p2 and m.key == "guild.joinApproved" then
			p2NotifiedApproved = true
		elseif f.to == p3 and m.key == "guild.joinRejected" then
			p3NotifiedRejected = true
		end
	end
end
check(p2NotifiedApproved, "承認された申請者に通知が届く（C-44）")
check(p3NotifiedRejected, "却下された申請者に通知が届く（C-44）")

check(req(p3, "joinGuild", code).ok, "取消テスト用の申請")
check(keyOf(req(p3, "joinGuild", code)) == "guild.alreadyRequested", "同じギルドへ二重申請できない")
check(req(p3, "cancelRequest").ok, "加入申請の取消")
check(
	not req(p3, "cancelRequest", "GUILD_NOT_REQUESTED").ok,
	"申請していないギルドの取消は断る（そのギルドの記録を書き換えない）"
)
check(req(p3, "getState").profile.pendingGuild == nil, "申請者側の取消")
check(#req(p1, "getState").profile.guild.pending == 0, "ギルド側からも申請が消える")
check(not req(p1, "decideRequest", { userId = p3.UserId, accept = true }).ok, "取消済み申請を後から承認できない")
check(not req(p2, "setGuildColor", 1).ok, "色はメンバーには変えられない")
check(not req(p2, "decideRequest", { userId = p3.UserId, accept = true }).ok, "メンバーは承認できない")
check(req(p1, "manageMember", { action = "sub", userId = p2.UserId }).ok, "サブマスターにできる")
check(req(p2, "getState").profile.guild.myRole == "sub", "サブマスターになった")
check(req(p2, "setGuildColor", 3).ok, "サブマスターは色を変えられる")
check(req(p1, "setGuildColor", 10).ok, "ギルドレベルは撤去したので、どの色も最初から選べる（#107）")
check(
	not req(p1, "manageMember", { action = "perm", userId = p2.UserId, perm = "open", value = true }).ok,
	"個別権限付与は廃止（会社決定 D-1〜D-3）"
)

-- ギルドマーク（会社決定 11.1b B-11）：マスターだけ変更可能
check(req(p1, "setGuildMark", { symbol = 3, bg = 2, color = 1 }).ok, "マスターはギルドマークを変更できる")
for _, bad in
	{
		{ symbol = 0 / 0, bg = 1, color = 1 },
		{ symbol = 1.5, bg = 1, color = 1 },
		{ symbol = 1, bg = math.huge, color = 1 },
		{ symbol = 1, bg = 1, color = -1 },
	}
do
	check(not req(p1, "setGuildMark", bad).ok, "壊れたギルドマークの番号は弾く")
end
check(
	req(p1, "setGuildMark", { symbol = 16, bg = 1, color = 1 }).ok,
	"ギルドレベルは撤去したので、どの図柄も最初から選べる（#107）"
)
check(req(p1, "setGuildMark", { symbol = 3, bg = 2, color = 1 }).ok, "Lv1から解放されている図柄（🦅）は変更できる")
check(req(p1, "getState").profile.guild.mark.symbol == 3, "正常な図柄変更が反映される")
-- マークの画像（デカールの番号。#108）：数字なら保存、数字でなければ断る。運営は /resetmark で図柄に戻せる
check(req(p1, "setGuildMark", { symbol = 3, bg = 2, color = 1, image = 1234567 }).ok, "マスターは画像の番号をマークにできる")
check(req(p1, "getState").profile.guild.mark.image == 1234567, "画像の番号が保存される")
check(keyOf(req(p1, "setGuildMark", { symbol = 3, bg = 2, color = 1, image = -1 })) == "guild.markImageInvalid", "数字でない画像の番号は断る")
check(keyOf(req(p1, "setGuildMark", { symbol = 3, bg = 2, color = 1, image = 1.5 })) == "guild.markImageInvalid", "小数の画像の番号は断る")
local AdminCommands = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Lobby"):FindFirstChild("AdminCommands"))
AdminCommands.resetMark(p1.UserId, req(p1, "getState").profile.guild.id)
rt:run(2.1)
local afterReset = req(p1, "getState").profile.guild.mark
check(afterReset.image == nil and afterReset.symbol == 3, "運営のコマンドで画像を外し、図柄はそのまま")
for _, bad in { 0 / 0, 1.5, 4, -1, math.huge } do
	check(keyOf(req(p1, "selectSet", bad)) == "common.invalid", "壊れた装備セットの番号は弾く")
end
check(req(p2, "getState").profile.guild.mark.symbol == 3, "変更されたマークが反映される")
check(not req(p2, "setGuildMark", { symbol = 4, bg = 1, color = 1 }).ok, "サブマスターはマークを変更できない")

-- マスター不在による昇格（会社決定 11.1b D-1〜D-3）
check(keyOf(req(p2, "manageMember", { action = "promote", userId = p1.UserId })) == "guild.masterStillActive", "活動直後は昇格できない")
local serverNow = req(p1, "getState").profile.serverTime
GuildStore.setOwnerActiveAtForTest(code, serverNow - (Config.Guild.MasterInactivityDays + 1) * 86400)
local promRes = req(p2, "manageMember", { action = "promote", userId = p1.UserId })
check(promRes.ok, "マスター不在30日以上でサブマスターが昇格")
check(req(p2, "getState").profile.guild.myRole == "master", "P2 が新マスターになった")
check(req(p1, "getState").profile.guild.myRole == "sub", "旧マスター P1 がサブマスターに入れ替わった")
check(req(p2, "manageMember", { action = "transfer", userId = p1.UserId }).ok, "P1 にマスターを戻す")
check(req(p1, "manageMember", { action = "unsub", userId = p2.UserId }).ok, "P2 をメンバーに戻す")

-- お知らせ（設計書 11.5 D-5）：マスター・サブリーダーだけ。長すぎると断る
check(req(p1, "setGuildNotice", "今夜21時に集合").ok, "マスターはお知らせを書ける")
check(req(p2, "getState").profile.guild.notice == "今夜21時に集合", "メンバーにお知らせが見える")
check(keyOf(req(p2, "setGuildNotice", "勝手なお知らせ")) == "guild.noPermission", "メンバーはお知らせを書けない")
check(keyOf(req(p1, "setGuildNotice", string.rep("あ", Config.Guild.NoticeMax + 1))) == "guild.noticeLength", "長すぎるお知らせは断る")
check(req(p1, "setGuildNotice", "").ok and req(p2, "getState").profile.guild.notice == nil, "空にするとお知らせが消える")

-- 部屋：誰でも開ける（会社決定 D-4）、参加範囲、傭兵、上限
check(req(p5, "joinGuild", code).ok, "P5 が申請")
check(req(p1, "decideRequest", { userId = p5.UserId, accept = true }).ok, "P5 を承認")
check(req(p5, "raiseFlag").ok, "ギルドメンバーは誰でも部屋を開けられる（会社決定 D-4）")
check(req(p2, "raiseFlag").ok, "同じギルドの部屋に他のメンバーも参加できる")
check(req(p1, "setGuildScope", "members").ok, "参加範囲をメンバーだけにできる")
rt:run(1)
check(keyOf(req(p3, "joinFlag", code)) == "flag.membersOnly", "メンバーだけのフラッグに傭兵は入れない")
check(req(p1, "setGuildScope", "open").ok, "参加範囲を戻す")
rt:run(1)
check(req(p3, "joinFlag", code).ok, "傭兵として入れる")
check(req(p4, "raiseFlag").ok, "未所属は臨時フラッグを掲げられる")
rt:run(4)
local board = req(p1, "getState").board
check(board and #board.flags == 2, "掲示板にフラッグが 2 本")
local mine = nil
for _, f in board.flags do
	if f.guildId == code then
		mine = f
	end
end
check(mine and mine.players == 3, "ギルドのフラッグに 3 人")
check(mine and mine.level == 1 and mine.cap == Config.Match.MaxPerTeam, "フラッグにレベルと固定人数上限")
-- フレンドのいるフラッグに印（設計書 11.6 L-2）：P4 と P2 はフレンド（最初に設定済み）
rt:run(12)
local seen = nil
for _, f in req(p4, "getState").board.flags do
	if f.guildId == code then
		seen = f.friend
	end
end
check(seen == true, "フレンドのいるフラッグに印が付く")
for _, f in req(p3, "getState").board.flags do
	check(not f.friend or f.guildId ~= code, "フレンドでない人には印が付かない")
end

-- 1人以上でカウントダウン。ここではプレビューを切って従来の通知経路を検査する。
rt:run(40)
local notified = false
for _, f in rt:remoteFired("Notify") do
	local m = f.args[1]
	if type(m) == "table" and m.key == "notify.readyInStudio" then
		notified = true
	end
end
check(notified, "開始条件がそろったお知らせが届く")

-- 募集スキル：旗手だけ、ギルドの募集クールタイム中は順番待ち
check(keyOf(req(p2, "recruit")) == "recruit.bannermanOnly", "旗手以外は募集できない")
local PlayerStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
for _, p in { p2, p5 } do
	PlayerStore.update(p, function(d)
		d.job = "bannerman" -- テストでは職業だけ直接変える
	end)
end
check(keyOf(req(p2, "recruit")) == "recruit.done", "旗手は募集できる")
check(keyOf(req(p2, "recruit")) == "recruit.cooldown", "続けては使えない")
rt:run(60)
check(keyOf(req(p5, "recruit")) == "recruit.queued", "同じギルドの別の人は順番待ち")
-- 募集クールタイムが明けた時点で、順番待ちの人の効果時間（3 分）がまだ残っている
rt:run(Config.Recruit.GuildCooldownSeconds - 60 + 10)
board = req(p1, "getState").board
local boosted = false
for _, f in board.flags do
	if f.guildId == code and f.boosted then
		boosted = true
	end
end
check(boosted, "募集クールタイムが明けたら順番待ちの募集が発動している")

-- 追放・譲渡・脱退
check(not req(p5, "manageMember", { action = "kick", userId = p1.UserId }).ok, "メンバーはマスターを追放できない")
check(req(p1, "manageMember", { action = "kick", userId = p5.UserId }).ok, "マスターはメンバーを追放できる")
check(req(p5, "getState").profile.guild == nil, "追放されたら未所属になる")

-- C-44: 追放された本人へ guild.kicked のリアルタイム通知が届くことの検証
local p5KickedNotified = false
for _, f in rt:remoteFired("Notify") do
	local m = f.args[1]
	if type(m) == "table" and f.to == p5 and m.key == "guild.kicked" then
		p5KickedNotified = true
	end
end
check(p5KickedNotified, "追放された本人に通知が届く（C-44）")

check(req(p1, "manageMember", { action = "transfer", userId = p2.UserId }).ok, "マスターを譲れる")
check(req(p2, "getState").profile.guild.myRole == "master", "譲られた人がマスター")
check(req(p1, "getState").profile.guild.myRole == "sub", "元のマスターはサブリーダー")
check(req(p1, "leaveGuild").ok, "ギルドを抜けられる")
check(req(p1, "getState").profile.guild == nil, "抜けたら未所属")

-- 改名・解散（設計書 11.5 D-3 の仮決定）
check(keyOf(req(p1, "renameGuild", "別の名前団")) == "guild.notMember", "未所属は改名できない")
check(req(p2, "renameGuild", "新しい騎士団").ok, "マスターは改名できる")
check(req(p2, "getState").profile.guild.name == "新しい騎士団", "名前が変わる")
check(keyOf(req(p2, "renameGuild", "もっと新しい団")) == "guild.renameCooldown", "続けて改名はできない")
check(req(p4, "createGuild", { name = "テスト騎士団" }).ok, "改名前の名前は空いて、ほかの人が使える")
local code4 = req(p4, "getState").profile.guild.id
check(req(p5, "joinGuild", code4).ok and req(p4, "decideRequest", { userId = p5.UserId, accept = true }).ok, "P5 が P4 のギルドへ")
check(keyOf(req(p5, "dissolveGuild")) == "guild.noPermission", "メンバーは解散できない")
check(keyOf(req(p4, "dissolveGuild")) == "guild.dissolveMembersLeft", "ほかのメンバーがいる間は解散できない")
check(req(p4, "manageMember", { action = "kick", userId = p5.UserId }).ok, "P5 を追放")
check(req(p4, "dissolveGuild").ok, "1 人になったら解散できる")
check(req(p4, "getState").profile.guild == nil, "解散したら未所属")
check(keyOf(req(p5, "joinGuild", code4)) == "guild.notFound", "解散したギルドには申請できない")
check(req(p5, "createGuild", { name = "テスト騎士団" }).ok, "解散したギルドの名前は空く")

-- ギルド3つまで所属、主ギルド切り替え、募集掲示板、敵対確認（会社決定 11.1b）
local gA = req(p1, "createGuild", { name = "ギルドアルファ" })
check(gA.ok, "P1 が1つ目のギルド作成")
local codeA = req(p1, "getState").profile.guild.id
local gB = req(p1, "createGuild", { name = "ギルドベータ" })
check(gB.ok, "P1 が2つ目のギルド作成（最大3所属）")
local codeB = req(p1, "getState").profile.guild.id
local gC = req(p1, "createGuild", { name = "ギルドガンマ" })
check(gC.ok, "P1 が3つ目のギルド作成（最大3所属）")
local codeC = req(p1, "getState").profile.guild.id

local p1State = req(p1, "getState").profile
check(#p1State.guildIds == 3, "P1 は3つのギルドに所属している")
check(keyOf(req(p1, "createGuild", { name = "ギルドデルタ" })) == "guild.maxGuilds", "4つ目のギルドは作成できない")

-- 募集掲示板の取得
check(
	req(p1, "setGuildRecruitment", { guildId = codeA, published = true, text = "アルファで募集中" }).ok,
	"リーダーが募集文を添えて公開する"
)
local rBoard = req(p1, "getRecruitmentBoard")
check(rBoard.ok and rBoard.board and #rBoard.board > 0, "募集掲示板からギルド一覧が取得できる")

-- 募集掲示板のギルド名絞り込み検索（C-34）
local searchHit = req(p1, "getRecruitmentBoard", { query = "アルファ", limit = 10 })
check(searchHit.ok and searchHit.board and #searchHit.board > 0, "アルファで検索してヒットする")
for _, e in searchHit.board do
	check(string.find(string.lower(e.name), "アルファ") ~= nil, "ヒットしたギルド名にクエリが含まれる")
end
local searchMiss = req(p1, "getRecruitmentBoard", { query = "絶対に存在しないギルド名XYZ999", limit = 10 })
check(searchMiss.ok and searchMiss.board and #searchMiss.board == 0, "存在しないクエリで0件になる")

-- 掲示板の並び順（人数順・同人数のギルドID順安定性 C-24）
local orderTestA = { guildId = "guild_b", players = 3, boost = 0, createdAt = 100 }
local orderTestB = { guildId = "guild_a", players = 3, boost = 0, createdAt = 100 }
check(MatchRules.boardOrder(orderTestB, orderTestA) == true, "同人数・同時刻ならギルドIDの昇順で安定")
check(MatchRules.boardOrder(orderTestA, orderTestB) == false, "逆順はfalse")

-- 主ギルド（メインギルド）の切り替え
check(req(p1, "switchGuild", codeA).ok, "主ギルドを codeA に切り替え")
check(req(p1, "getState").profile.guildId == codeA, "主ギルドが codeA になっている")
check(not req(p1, "switchGuild", {}).ok and req(p1, "getState").profile.guildId == codeA, "不正な切替入力で無所属にならない")

-- 主ギルド以外への参加を拒否し、無所属を選んだときだけ傭兵として入れる
check(req(p5, "joinGuild", codeB).ok, "P5 が codeB に申請")
check(req(p1, "decideRequest", { userId = p5.UserId, accept = true, guildId = codeB }).ok, "P1 が codeB で P5 を承認")
check(req(p5, "switchGuild", codeB).ok, "P5 が主ギルドを選ぶ")
check(req(p5, "joinFlag", codeB).ok, "P5 が codeB の部屋に参加")
rt:run(4)
local enemyTest = req(p1, "joinFlag", { guildId = codeA, confirmEnemy = false })
check(enemyTest.ok, "別の所属ギルドがいても敵対確認は出ない")
local enemyConfirmed = req(p1, "joinFlag", { guildId = codeA, confirmEnemy = true })
check(enemyConfirmed.ok, "旧クライアントの確認フラグがあっても通常参加")
check(keyOf(req(p1, "joinFlag", { guildId = codeB, confirmEnemy = true })) == "flag.ownGuildOnly", "確認フラグで主ギルド制限を回避できない")
local memberships = #req(p1, "getState").profile.guildIds
check(req(p1, "switchGuild", "").ok, "無所属で出撃する状態を選べる")
local unguilded = req(p1, "getState").profile
check(unguilded.guildId == "" and #unguilded.guildIds == memberships and unguilded.guild == nil, "同期後も無所属と既存所属を保持")
check(req(p1, "joinFlag", codeB).ok, "無所属を選んだ所属者も傭兵として参加")
local room, merc = rt.requireInstance(rt.game:GetService("ServerScriptService").Lobby.Matchmaker).roomOf(p1)
check(room == codeB and merc, "傭兵として記録される")
check(req(p1, "switchGuild", codeA).ok, "主ギルドへ戻せる")
check(
	rt.requireInstance(rt.game:GetService("ServerScriptService").Lobby.Matchmaker).flagOf(p1) == nil,
	"切り替え時に以前の傭兵部屋から抜ける"
)
req(p1, "leaveFlag")
req(p5, "leaveFlag")

-- 放置部屋の自動解散（C-24）
check(req(p5, "joinFlag", codeB).ok, "P5 が codeB の部屋に参加")
local flagData = MatchBridge.getFlag(codeB)
check(flagData ~= nil and countMembers(flagData.members) == 1, "P5 1人だけの部屋")
local simNow = if flagData and flagData.createdAt then flagData.createdAt else (rt.baseTime + rt.now)
MatchBridge.updateFlag(codeB, function(old)
	if old then
		old.createdAt = simNow - 360
	end
	return old
end)
rt:run(4)
local flagAfter = MatchBridge.getFlag(codeB)
check(flagAfter ~= nil and countMembers(flagAfter.members) == 1, "会社Q-9: 旧5分タイマーは1人参加を取り消さない")

-- サブマスターの昇格と競合排他（C-25）
check(req(p1, "manageMember", { action = "sub", userId = p5.UserId, guildId = codeB }).ok, "P1 が P5 をサブマスターに任命")
local promoteFail = req(p5, "manageMember", { action = "promote", userId = p5.UserId, guildId = codeB })
check(not promoteFail.ok and keyOf(promoteFail) == "guild.masterStillActive", "マスターが活動中なので昇格できない")
rt:run(2.1)
GuildStore.setOwnerActiveAtForTest(codeB, simNow - 31 * 86400)
-- Invoke immediately after seeding absence; the online owner's background sync must not overwrite the fixture first.
local promoteOk = rt:invokeServer("LobbyRequest", p5, "manageMember", { action = "promote", userId = p5.UserId, guildId = codeB })
check(promoteOk.ok and keyOf(promoteOk) == "guild.promoted", "30日以上不在ならサブマスターがマスターに昇格できる")
check(req(p5, "getState").profile.guild.myRole == "master", "P5 の役職がマスターに更新される")
local promoteAgain = req(p1, "manageMember", { action = "promote", userId = p1.UserId, guildId = codeB })
check(not promoteAgain.ok and keyOf(promoteAgain) == "guild.masterStillActive", "新マスター就任後は他者は昇格できない")

-- メンバー1人のみのマスターは脱退できず解散が必要
check(keyOf(req(p1, "leaveGuild", codeC)) == "guild.cannotLeaveOnlyOwner", "メンバーが自分1人だけのマスターは脱退できず解散が必要")
check(req(p1, "dissolveGuild", codeC).ok, "codeC を解散")
check(#req(p1, "getState").profile.guildIds == 2, "所属ギルドが2つに減る")
-- codeB は P5 がいるので P1 は脱退可能（マスターは P5 に引き継がれる）
check(req(p1, "leaveGuild", codeB).ok, "メンバーがいる codeB からはマスターでも脱退可能")
check(req(p1, "dissolveGuild", codeA).ok, "codeA を解散")
check(#req(p1, "getState").profile.guildIds == 0, "所属ギルドがすべてなくなる")

-- 称号（設計書 11.4 E-3）：達成した実績だけ選べる
check(not req(p1, "setTitle", "firstWin").ok, "removed title action is rejected")
local prof = req(p1, "getState").profile
check(prof.level == nil and prof.achievements == nil and prof.title == nil, "removed progression fields are absent from profile")

-- 退出
rt:removePlayer(p3)
rt:run(5)

-- かかしの練習場
local lobby = rt.workspace:FindFirstChild("Lobby")
local practice = lobby and lobby:FindFirstChild("Practice")
local scarecrows = 0
local adminScarecrows = 0
if practice then
	for _, c in practice:GetChildren() do
		if c.Name == "Scarecrow" then
			if rt.requireInstance(rt.game.ReplicatedStorage.Shared.AdminLayout).contains(c:GetPivot().Position) then
				adminScarecrows += 1
			else
				scarecrows += 1
			end
		end
	end
end
check(scarecrows == 3, `かかしが 3 体（{scarecrows}）`)
check(adminScarecrows == 3, `管理者室のかかしが 3 体（{adminScarecrows}）`)

-- C-70: かかし頭上の看板・DPSメーターの検証
local firstScarecrow: any = nil
if practice then
	for _, c in practice:GetChildren() do
		if c.Name == "Scarecrow" then
			firstScarecrow = c
			break
		end
	end
end
check(firstScarecrow ~= nil, "かかしが存在する")
local pGui = firstScarecrow and firstScarecrow:FindFirstChild("PracticeGui", true)
check(pGui ~= nil, "かかし頭上に PracticeGui が存在する（C-70）")
local dummyNameLabel = pGui and pGui:FindFirstChild("DummyName", true)
check(dummyNameLabel ~= nil and dummyNameLabel:GetAttribute("LocKey") == "practice.dummyName", "かかしの頭上名が多言語対応している（C-70）")
local dpsMeterLabel = pGui and pGui:FindFirstChild("DpsMeter", true)
check(dpsMeterLabel == nil, "removed DPS meter stays absent")

-- 練習場への入場とアクティブ装備セット反映・リアルタイム更新（C-46）
local roblox = require("@lune/roblox")
local CombatService = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("CombatService"))
p1:LoadCharacterAsync()
rt:run(0.5)
p1.Character:PivotTo(
	roblox.CFrame.new(rt.requireInstance(rt.game:GetService("ReplicatedStorage").Shared.LobbyLayout).PracticeCenter + roblox.Vector3.new(0, 2, 0))
)
rt:run(1.0)
check(p1:GetAttribute("InPractice") == true, "練習場内に入ると InPractice 属性が付与される")
local p1Entity = CombatService.entityOf(p1)
check(p1Entity ~= nil, "練習場内で CombatService に登録される")
local initialWeapons = p1Entity and table.clone(p1Entity.actives) or {}
check(#initialWeapons > 0, "練習場入場時に初期武器が装備されている")

-- 練習場内に留まったままセット切り替え（selectSet）を行うと即座に技・装備が更新される（C-46）
local set2Res = req(p1, "selectSet", 2)
check(set2Res.ok, "セット2へ切り替え成功")
rt:run(0.5)
local afterSetWeapons = p1Entity and p1Entity.actives or {}
check(#afterSetWeapons > 0, "セット2の武器が反映される")

-- 練習場内に留まったまま職業変更（setJob）を行うと即座に新職の装備へ更新される（C-46）
check(not req(p1, "setJob", "healer").ok, "Healer must first be unlocked")
PlayerStore.update(p1, function(data)
	data.points = 50
end)
check(req(p1, "exchange", "job_healer").ok, "Healer unlock costs 50 points")
check(PlayerStore.get(p1).points == 0, "Healer exchange deducts exactly 50 points")
local jobRes = req(p1, "setJob", "healer")
check(jobRes.ok, "ヒーラーへ職業変更成功")
rt:run(0.5)
local healerWeapons = p1Entity and p1Entity.actives or {}
for _, id in healerWeapons do
	check(id == "", "未装備の別職は空欄のまま（C-46/新仕様）")
end
PlayerStore.update(p1, function(data)
	data.items.staff_heal = true
end)
check(req(p1, "equip", { kind = "active", slot = 1, item = "staff_heal" }).ok, "祈りの技を選んで装備")
rt:run(0.5)
check(p1Entity.actives[1] == "staff_heal", "選んだ新系統の技が練習中に即時反映される")

-- 練習場から出ると登録解除される
p1.Character:PivotTo(roblox.CFrame.new(roblox.Vector3.new(0, 2, 0)))
rt:run(1.0)
check(p1:GetAttribute("InPractice") == nil, "練習場の外へ出ると InPractice 属性が解除される")
check(CombatService.entityOf(p1) == nil, "練習場から出ると CombatService から登録解除される")

local pushes = #rt:remoteFired("LobbyState")
check(pushes > 10, "LobbyState が送られている")

print(`早回し {math.floor(rt.now)} 秒 / LobbyState {pushes} 回 / Notify {#rt:remoteFired("Notify")} 回`)
check(#rt.errors == 0, `実行時エラー {#rt.errors} 件`)
for i, e in rt.errors do
	if i <= 5 then
		print("ERROR:", e)
	end
end
if #failures > 0 then
	for _, w in rt.warnings do
		print("warn:", w)
	end
	print("\n✗ " .. table.concat(failures, "\n✗ "))
	process.exit(1)
end
print("\n✓ ロビーの統合テスト OK")
