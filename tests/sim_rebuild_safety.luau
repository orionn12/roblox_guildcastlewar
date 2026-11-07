--!strict
-- 復旧元が不正なとき、派生索引や名前予約を消してから失敗しないことを確認する。
local Runtime = require("./sim/Runtime")
local serde = require("@lune/serde")
local rt = Runtime.new({ live = true, jobId = "rebuild-safety" })
rt:mountProject("lobby.project.json")
local guilds = rt.requireInstance(rt.game.ServerScriptService.Common.GuildStore)
local made, guild = guilds.create(123, "Owner", "Safety Amber", 1)
assert(made and type(guild) == "table", "復旧検査用のギルドを作る")
assert(guilds.queueResult(guild.id, { xp = 4, won = false, captures = 0, points = 20 }, "pending"), "試合結果を待ち行列に保存する")
local baseline = serde.encode("json", rt.stores.data)
local function fixture()
	for _, bucket in rt.stores.data do
		table.clear(bucket)
	end
	for name, bucket in serde.decode("json", baseline) do
		rt.stores.data[name] = rt.stores.data[name] or {}
		for key, value in bucket do
			rt.stores.data[name][key] = value
		end
	end
	return rt, guild
end

local cases = {
	function(rt, _guild)
		rt.stores.data.Guilds_v1.g_broken = "unreadable"
	end,
	function(rt, guild)
		rt.stores.data.Guilds_v1["g_" .. guild.id].id = "wrong-key"
	end,
	function(rt, guild)
		local duplicate = table.clone(rt.stores.data.Guilds_v1["g_" .. guild.id])
		duplicate.id, duplicate.name = "duplicate", " SAFETY AMBER "
		rt.stores.data.Guilds_v1.g_duplicate = duplicate
	end,
	function(rt, guild)
		rt.stores.data.Guilds_v1["g_" .. guild.id].stats.points = "broken"
	end,
	function(rt, guild)
		rt.stores.data.Guilds_v1["g_" .. guild.id].weekly = { week = 1, points = -1 }
	end,
	function(rt, _guild)
		rt.stores.data.GuildResultQueue_v1.bad = { at = "broken" }
	end,
	function(rt, _guild)
		rt.stores.data.GuildResultQueue_v1.bad = { at = rt.baseTime, id = "missing-result" }
	end,
}
for i, mutate in cases do
	local rt, guild = fixture()
	mutate(rt, guild)
	local recovery = rt.requireInstance(rt.game.ServerScriptService.Common.DataRecovery)

	local writes = rt.stores.writes
	local ok, reason = recovery.rebuildGuildIndexes(rt.baseTime)
	assert(not ok and reason == "invalid-source", `不正な復旧元を拒否する: {i}`)
	assert(rt.stores.writes == writes, `書込み前に止まる: {i}`)
end

do
	local clean, original = fixture()
	local ds = clean.services.DataStoreService
	local getStore = ds.GetDataStore
	local reads = 0
	ds.GetDataStore = function(self, name)
		local handle = getStore(self, name)
		local get = handle.GetAsync
		handle.GetAsync = function(store, key, options)
			assert(options and options.UseCache == false, "復旧元はローカルキャッシュを使わず読む")
			reads += 1
			return get(store, key, options)
		end
		return handle
	end
	clean.stores.data.GuildNames_v1["safety amber"] = { id = original.id }
	local recovery = clean.requireInstance(clean.game.ServerScriptService.Common.DataRecovery)
	local ok = recovery.rebuildGuildIndexes(clean.baseTime)
	assert(ok and reads > 0, "正常な復旧元は最新値を読んで再構築できる")
	assert(clean.stores.data.GuildNames_v1["safety amber"].token == original.nameToken, "欠けた名前予約トークンを修復する")
	local bad, reason = recovery.rebuildGuildIndexes(0 / 0)
	assert(not bad and reason == "invalid-time", "NaNの時刻は開始前に拒否する")
	ds.GetDataStore = getStore
end

-- 名前予約も含め全読取りを済ませてから書く。後半の読取り失敗で前半の予約を消さない。
do
	local rt, _guild = fixture()
	rt.stores.data.GuildNames_v1.orphan = "orphan"
	local ds = rt.services.DataStoreService
	local getStore = ds.GetDataStore
	ds.GetDataStore = function(self, name)
		local handle = getStore(self, name)
		if name == "GuildNames_v1" then
			local get = handle.GetAsync
			handle.GetAsync = function(store, key, options)
				if key ~= "orphan" then
					error("injected name read failure")
				end
				return get(store, key, options)
			end
		end
		return handle
	end
	local writes = rt.stores.writes
	local recovery = rt.requireInstance(rt.game.ServerScriptService.Common.DataRecovery)
	local ok, reason = recovery.rebuildGuildIndexes(rt.baseTime)
	assert(not ok and reason == "read-failed", "名前予約の読取り失敗を区別する")
	assert(rt.stores.writes == writes and rt.stores.data.GuildNames_v1.orphan == "orphan", "読取りが全部成功するまで消さない")
	ds.GetDataStore = getStore
end

-- OrderedDataStoreの一覧取得（GetSortedAsync）失敗でも、先に名前予約や他の索引を書き換えない。
do
	local rt, _guild = fixture()
	rt.stores.data.GuildNames_v1.orphan = "orphan"
	local ds = rt.services.DataStoreService
	local getOrdered = ds.GetOrderedDataStore
	ds.GetOrderedDataStore = function(self, name)
		local handle = getOrdered(self, name)
		if name == "GuildResultQueueIndex_v1" then
			handle.GetSortedAsync = function()
				error("injected ordered store read failure")
			end
		end
		return handle
	end
	local writes = rt.stores.writes
	local recovery = rt.requireInstance(rt.game.ServerScriptService.Common.DataRecovery)
	local ok, reason = recovery.rebuildGuildIndexes(rt.baseTime)
	assert(not ok and reason == "read-failed", "OrderedDataStoreの読取り失敗もread-failedとして書込み前に中断する")
	assert(
		rt.stores.writes == writes and rt.stores.data.GuildNames_v1.orphan == "orphan",
		"OrderedDataStoreの読取り失敗で名前予約やランキングを消さない"
	)
	ds.GetOrderedDataStore = getOrdered
end
print("PASS 共有索引再構築: 不正な復旧元・名前重複・読取り失敗で書込みなし")
