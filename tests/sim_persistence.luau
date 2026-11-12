-- 保存失敗・二重ログイン・購入再送・移動失敗の回帰テスト。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")

local rt = Runtime.new({ live = true, jobId = "persistence-test" })
rt:mountProject("lobby.project.json")
local handles = {}
local getDataStore = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getDataStore(service, name)
	handles[name] = handle
	return handle
end

local function setup()
	local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
	local store = rt.requireInstance(common:FindFirstChild("PlayerStore"))
	local config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
	config.LobbyPlaceId = 111
	config.BattlePlaceId = 222
	local p = rt:addPlayer("Alice")
	assert(store.load(p), "test profile loads")
	return rt, store, config, p, common
end

local function run(rt, fn, seconds)
	local done, result = false, nil
	rt:spawn(function()
		result = fn()
		done = true
	end)
	rt:run(seconds or 20)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	assert(done, "operation did not finish")
	return result
end

-- 変更がない間も更新し、8回目の読み込みでも生きたロックを奪わない。
do
	local rt, store, _, p = setup()
	store.start()
	rt:run(125)
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	-- 保存は 60 秒ごと（プレイヤーごとに時刻をずらす）。直近 60 秒以内にロックが更新されていること
	assert(record.lock.at >= rt.baseTime + rt.now - 61, "idle profile lock must be renewed")
	record.lock = { jobId = "another-server", at = rt.baseTime + rt.now }
	assert(run(rt, function()
		return store.load(p)
	end) == nil, "active lock must never be stolen on final retry")
	assert(record.lock.jobId == "another-server", "foreign lock stays intact")
	assert(not store.save(p), "cancelled UpdateAsync is not a successful save")
	assert(not store.release(p), "failed release must retain the unsaved profile")
	assert(store.get(p) ~= nil, "failed release retains data")
end

-- 旧チケットの移行は無料/購入分を維持し、期限切れロックだけ回収する。
do
	local rt, store, config, p = setup()
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	record.version = 1
	record.gold = nil
	record.tickets = { free = 3, paid = 2 }
	record.lock = { jobId = "dead-server", at = rt.baseTime - 100 }
	local data = store.load(p)
	assert(data and data.gold.free == 3 * config.Gacha.PullCost and data.gold.paid == 2 * config.Gacha.PullCost, "ticket migration preserves both balances")
	assert(store.save(p), "migrated data saves")
	assert(rt.stores.data.PlayerData_v1["u_" .. p.UserId].tickets == nil, "old tickets removed")
end

-- 所属を残して無所属を選んだ状態は、保存・再読み込みで勝手に主ギルドへ戻らない。
do
	local _rt, store, _, p = setup()
	store.update(p, function(data)
		data.guildId = ""
		data.guildIds = { "OWN_A", "OWN_B" }
	end)
	assert(store.release(p), "unguilded choice saves")
	local data = store.load(p)
	assert(data.guildId == "" and #data.guildIds == 2, "unguilded choice and memberships survive reloading")
end

-- 装備セットが 1 つしかない古いデータは、読み込むと 3 つにそろう（セット 2・3 を選べる）
do
	local rt, store, _, p = setup()
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	record.guildIds, record.pendingGuilds = nil, nil
	record.guildId, record.pendingGuild = "legacy-member", "legacy-request"
	record.lock = { jobId = "dead-server", at = rt.baseTime - 100 }
	local data = store.load(p)
	assert(
		data and data.guildIds[1] == "legacy-member" and data.pendingGuilds[1] == "legacy-request",
		"旧単一所属/申請を既定の空配列で失わない"
	)
end

do
	local rt, store, _config, p = setup()
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	record.equipmentSets = { record.equipmentSets and record.equipmentSets[1] or { job = "warrior", loadout = { actives = {}, passives = {} } } }
	record.lock = { jobId = "dead-server", at = rt.baseTime - 100 }
	local data = store.load(p)
	assert(data and #data.equipmentSets == 3, `old data with one set is filled to three sets ({data and #data.equipmentSets})`)
	assert(data.equipmentSets[2].job ~= nil and data.equipmentSets[3].job ~= nil, "filled sets have a class")
end

-- Removing personal progression preserves currency, equipment, receipts and battle records on save/reload.
do
	local rt, store, _, p = setup()
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	record.version = 2
	record.xp = 12345
	record.achievements = { firstWin = true }
	record.title = "firstWin"
	record.gold = { free = 321, paid = 123 }
	record.items = { oldWeapon = true }
	record.receipts = { "paid-before-migration" }
	record.stats.wins = 7
	record.stats.damage = 5432
	record.lock = { jobId = "dead-server", at = rt.baseTime - 100 }
	local data = store.load(p)
	assert(data and data.version == 10, "personal progression and four-slot migration version")
	assert(data.xp == nil and data.achievements == nil and data.title == nil, "legacy progression removed")
	assert(data.gold.free == 321 and data.gold.paid == 123, "both balances preserved without achievement payout")
	assert(data.retiredItems.oldWeapon and data.receipts[1] == "paid-before-migration", "equipment and paid receipt preserved")
	assert(data.stats.wins == 7 and data.stats.damage == 5432, "battle statistics preserved")
	assert(store.save(p), "migrated profile saves")
	local saved = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	assert(saved.xp == nil and saved.achievements == nil and saved.title == nil, "removed fields stay absent after save")
	assert(store.load(p).gold.paid == 123, "reload preserves paid balance")
end

-- 旧6枠の選択・所持品・3セットを保ち、4枠へ移行してメモを撤去する。
do
	local rt, store, _, p = setup()
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	record.version = 3
	local legacy = {
		weapons = { "sword_slash", "sword_rush", "fist_jab", "fist_palm", "shield_bash", "shield_guard" },
		armors = { "heavy_iron", "heavy_helm", "heavy_regen", "acc_life", "acc_ward", "acc_vigor" },
	}
	for _, ids in { legacy.weapons, legacy.armors } do
		for _, id in ids do
			record.items[id] = true
		end
	end
	record.loadouts.warrior = legacy
	record.activeSet = 2
	record.equipmentSets = {
		{ job = "warrior", loadout = legacy, label = "front" },
		{ job = "warrior", loadout = legacy, label = "guard" },
		{ job = "warrior", loadout = legacy, label = "backup" },
	}
	record.lock = { jobId = "dead-server", at = rt.baseTime - 100 }
	local data = store.load(p)
	assert(data and data.version == 10 and data.activeSet == 2, "migration retains active set")
	assert(#data.equipmentSets == 3 and data.equipmentSets[2].label == nil, "3セットを保持し廃止したメモを撤去")
	for _, set in data.equipmentSets do
		assert(#set.loadout.actives == 4 and #set.loadout.passives == 4, "all saved presets migrated to four slots")
		assert(
			set.loadout.actives[1] == "sword_slash" and set.loadout.actives[2] == "sword_rush" and set.loadout.actives[3] == "" and set.loadout.actives[4] == "",
			"採用した片手剣だけ移行、両手剣は空欄"
		)
		assert(set.loadout.passives[1] == "" and set.loadout.passives[4] == "", "旧防具からパッシブを自動付与しない")
	end
	assert(data.retiredItems.fist_palm and not data.items.acc_vigor and not data.retiredItems.acc_vigor, "廃止技は保管し旧防具は破棄")
	assert(
		data.items.sword_bash and data.retiredItems.shield_guard and not data.items.heavy_regen,
		"旧盾技は強打へ移行し旧IDも保管、旧防具は破棄"
	)
	assert(#data.loadouts.warrior.actives == 4 and store.save(p), "class loadout is migrated and saved")
	assert(#store.load(p).equipmentSets[2].loadout.actives == 4, "migration is stable after save/reload")
end

-- 直前の5枠の魔法装備では両手杖を共用枠へ移し、外れた武器も失わない。
do
	local rt, store, _, p = setup()
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	record.version = 4
	record.job = "mage"
	local legacy = {
		weapons = { "staff_fireball", "staff_ice", "staff_thunder", "gstaff_meteor", "gstaff_flame" },
		armors = { "robe_sage", "robe_guard", "robe_mend", "acc_life", "acc_focus" },
	}
	for _, ids in { legacy.weapons, legacy.armors } do
		for _, id in ids do
			record.items[id] = true
		end
	end
	record.loadouts.mage = legacy
	record.activeSet = 3
	record.equipmentSets = {
		{ job = "mage", loadout = legacy, label = "one" },
		{ job = "mage", loadout = legacy, label = "two" },
		{ job = "mage", loadout = legacy, label = "three" },
	}
	record.lock = { jobId = "dead-server", at = rt.baseTime - 100 }
	local data = store.load(p)
	assert(data and data.version == 10 and data.activeSet == 3, "5枠移行でも選択中セットを維持")
	for _, set in data.equipmentSets do
		assert(#set.loadout.actives == 4 and #set.loadout.passives == 4 and set.label == nil, "魔法装備も4枠・メモ撤去")
		assert(set.loadout.actives[3] == "gstaff_meteor" and set.loadout.actives[4] == "gstaff_water", "既存の隕石装備を共用枠に保持")
	end
	assert(data.items.gstaff_water and data.retiredItems.gstaff_flame and not data.items.robe_mend, "外れた両手杖と法衣を所持品に保持")
	assert(store.save(p), "5枠からの移行を保存")
	assert(store.load(p).equipmentSets[3].loadout.actives[3] == "gstaff_meteor", "保存後も隕石を保持")
end

-- 購入は保存できるまで確定しない。再送でも金額は一度だけ。
do
	local rt, store, config, p = setup()
	config.Products.GachaOnce.productId = 123
	local monetization = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Lobby"):FindFirstChild("Monetization"))
	rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
	monetization.start()
	local processReceipt = rt.services.MarketplaceService.ProcessReceipt
	local receipt = { PlayerId = p.UserId, ProductId = 123, PurchaseId = "purchase-1" }
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	record.lock.jobId = "other"
	local pending = roblox.Enum.ProductPurchaseDecision.NotProcessedYet
	local granted = roblox.Enum.ProductPurchaseDecision.PurchaseGranted
	assert(processReceipt(receipt) == pending, "failed purchase save stays pending")
	assert(processReceipt(receipt) == pending, "unpersisted receipt retry must remain pending")
	assert(#store.get(p).receipts == 1 and store.get(p).gold.paid == 0, "直接抽選は再送でも1回、通貨の付与なし")
	record.lock.jobId = "persistence-test"
	assert(processReceipt(receipt) == granted, "purchase confirmed after successful save")
	assert(processReceipt(receipt) == granted, "saved receipt retry succeeds")
	assert(#rt.stores.data.PlayerData_v1["u_" .. p.UserId].receipts == 1, "結果と購入記録を永続化")
	for i = 2, 105 do
		receipt.PurchaseId = "purchase-" .. i
		assert(processReceipt(receipt) == granted, "later purchase saved")
	end
	receipt.PurchaseId = "purchase-1"
	assert(processReceipt(receipt) == granted, "old receipt retry succeeds")
	assert(#store.get(p).receipts == 105 and store.get(p).gold.paid == 0, "100件を超える古いレシートも二重抽選なし")
end

-- API障害とyieldを再現し、保存中の変更がスナップショットに混ざらず次の保存に残るか。
do
	local rt, store, _, p = setup()
	local handle = handles.PlayerData_v1
	local update = handle.UpdateAsync
	local attempts = 0
	handle.UpdateAsync = function(self, key, fn)
		attempts += 1
		if attempts == 1 then
			rt.task.wait(0.2)
			error("injected datastore outage")
		end
		return update(self, key, fn)
	end
	local before = store.get(p).gold.free
	rt.task.delay(0.1, function()
		store.update(p, function(d)
			d.gold.free += 17
		end)
	end)
	assert(
		run(rt, function()
			return store.save(p)
		end, 3),
		"save retries transient failure"
	)
	assert(rt.stores.data.PlayerData_v1["u_" .. p.UserId].gold.free == before, "in-flight snapshot is immutable")
	assert(store.get(p).gold.free == before + 17, "concurrent change remains in memory")
	handle.UpdateAsync = update
	assert(store.save(p), "next save persists later change")
	assert(rt.stores.data.PlayerData_v1["u_" .. p.UserId].gold.free == before + 17, "later change persisted")
end

-- 保存失敗なら移動しない。移動失敗ならロックを取り直す。成功後は古いサーバーが書かない。
do
	local rt, store, _, p, common = setup()
	local travel = rt.requireInstance(common:FindFirstChild("Travel"))
	local teleports = rt.services.TeleportService
	local record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	record.lock.jobId = "other"
	assert(not travel.toLobby({ p }), "save failure blocks teleport")
	assert(#rt.teleports == 0 and store.get(p) ~= nil, "failed travel preserves local profile")
	record.lock.jobId = "persistence-test"
	local send = teleports.TeleportAsync
	teleports.TeleportAsync = function()
		error("injected teleport failure")
	end
	assert(not travel.toLobby({ p }), "teleport API failure is reported")
	assert(store.get(p) ~= nil, "teleport failure restores profile")
	assert(rt.stores.data.PlayerData_v1["u_" .. p.UserId].lock.jobId == "persistence-test", "lock reacquired after failed teleport")
	teleports.TeleportAsync = send
	local before = store.get(p).gold.free
	store.onBeforeRelease(function(player)
		store.update(player, function(d)
			d.gold.free += 7
		end)
	end)
	assert(travel.toLobby({ p }), "successful travel")
	assert(store.get(p) == nil, "departing player cannot mutate a released profile")
	record = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	assert(record.gold.free == before + 7 and record.lock == nil, "final activity is saved before release")
	assert(not store.save(p), "late saves after transfer are rejected")
	assert(not travel.toLobby({ p }), "duplicate teleport is rejected")
end

-- 試合結果は試合IDごとに一度だけ反映し、保存の一時障害はやり直す。
do
	local rt, _, _, p, common = setup()
	local guildStore = rt.requireInstance(common:FindFirstChild("GuildStore"))
	local ok, g = guildStore.create(p.UserId, p.Name, "結果テスト団", 1)
	assert(ok and type(g) == "table", "guild created")
	local id = g.id
	local handle = handles.Guilds_v1
	local update = handle.UpdateAsync
	local failures = 0
	handle.UpdateAsync = function(self, key, fn)
		if failures < 2 then
			failures += 1
			error("injected guild outage")
		end
		return update(self, key, fn)
	end
	local result = { xp = 10, won = true, captures = 1, points = 50 }
	assert(
		run(rt, function()
			return guildStore.addResult(id, result, "match-A#1")
		end, 30),
		"guild result retries transient failure"
	)
	handle.UpdateAsync = update
	assert(
		run(rt, function()
			return guildStore.addResult(id, result, "match-A#1")
		end),
		"resending the same match is accepted"
	)
	assert(
		run(rt, function()
			return guildStore.addResult(id, result, "match-A#2")
		end),
		"next match is added"
	)
	local saved = rt.stores.data.Guilds_v1["g_" .. id]
	assert(saved.stats.matches == 2 and saved.stats.wins == 2 and saved.stats.points == 100, `same match counted once ({saved.stats.matches})`)
	assert(saved.xp == 20, "xp counted once per match")
	assert(saved.recentMatches[1] == "match-A#2" and #saved.recentMatches == 2, "recent match ids kept newest first")
end

-- 改名と解散（本番の保存経路）：名前の予約が移り、解散で名前とランキングが消える。
do
	local rt, _, _, p, common = setup()
	local guildStore = rt.requireInstance(common:FindFirstChild("GuildStore"))
	local ok, g = guildStore.create(p.UserId, p.Name, "改名前の団", 1)
	assert(ok and type(g) == "table", "guild created")
	local id = g.id
	assert(
		run(rt, function()
			return guildStore.addResult(id, { xp = 1, won = false, captures = 0, points = 5 }, "m#1")
		end),
		"result added"
	)
	local names = rt.stores.data.GuildNames_v1
	assert(names["改名前の団"].id == id, "name reserved")
	local renamed, why = guildStore.rename(id, p.UserId, "改名後の団", rt.baseTime + rt.now)
	assert(renamed, "rename succeeds: " .. tostring(why))
	assert(names["改名前の団"].released == true and names["改名後の団"].id == id, "reservation moves to the new name")
	local again, why2 = guildStore.rename(id, p.UserId, "三つ目の団", rt.baseTime + rt.now + 60)
	assert(not again and why2 == "guild.renameCooldown", "rename cooldown")
	assert(names["三つ目の団"] == nil, "failed rename does not keep a reservation")
	assert(rt.stores.data.GuildRanking_v1[id] ~= nil, "guild is ranked")
	assert(guildStore.dissolve(id, p.UserId), "dissolve succeeds")
	assert(names["改名後の団"].released == true, "dissolve releases the name")
	assert(guildStore.create(p.UserId, p.Name, "改名後の団", 1), "released name is immediately reusable")
	assert(rt.stores.data.GuildRanking_v1[id] == nil, "dissolve removes ranking row")
	assert(rt.stores.data.Guilds_v1["g_" .. id].dissolved == true, "guild record kept as dissolved")
end

-- 作成の途中で落ちて残った名前の予約は、10分たっていてギルドが無ければ引き取れる。作成中・読めないときは奪わない。
do
	local rt, _, _, p, common = setup()
	local guildStore = rt.requireInstance(common:FindFirstChild("GuildStore"))
	local names = rt.stores.data.GuildNames_v1
	local now = rt.baseTime + rt.now
	names["置き去りの団"] = { id = "GHOST1", at = now - 3600 }
	names["作成中の団"] = { id = "GHOST2", at = now - 5 }
	names["古い形の団"] = "GHOST3"
	local ok1 = guildStore.create(p.UserId, p.Name, "置き去りの団", 1)
	assert(ok1, "stale reservation without a guild is reclaimed")
	local ok2, why2 = guildStore.create(p.UserId, p.Name, "作成中の団", 1)
	assert(not ok2 and why2 == "guild.nameTaken", "fresh reservation is respected")
	-- 読み込みに失敗したら奪わない
	local handle = handles.Guilds_v1
	local get = handle.GetAsync
	handle.GetAsync = function()
		error("injected outage")
	end
	local ok3, why3 = guildStore.create(p.UserId, p.Name, "古い形の団", 1)
	assert(not ok3 and why3 == "guild.nameTaken", "reservation kept when the owner cannot be checked")
	handle.GetAsync = get
	local ok4 = guildStore.create(p.UserId, p.Name, "古い形の団", 1)
	assert(ok4, "legacy string reservation without a guild is reclaimed")
end

-- 販売の可否（PolicyService）：照会に失敗したら売らず、1分後に聞き直す。
do
	local rt, _, _, p = setup()
	local monetization = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Lobby"):FindFirstChild("Monetization"))
	-- Explicitly test the future paid release; production beta remains disabled.
	rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config).PaidGachaEnabled = true
	local policy = rt.services.PolicyService
	local original = policy.GetPolicyInfoForPlayerAsync
	policy.GetPolicyInfoForPlayerAsync = function()
		error("injected policy outage")
	end
	assert(monetization.canBuy(p) == false, "policy failure blocks sales")
	policy.GetPolicyInfoForPlayerAsync = original
	assert(monetization.canBuy(p) == false, "failure is remembered briefly")
	rt:run(61)
	assert(monetization.canBuy(p) == true, "policy is queried again after a failure")
end

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 保存・購入・移動の障害回帰テスト OK")
