--!strict
-- 遅れて届く結果とランキング障害を再現する。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "guild-results-test" })
rt:mountProject("lobby.project.json")
local service = rt.services.DataStoreService
local original = service.GetOrderedDataStore
local getDataStore = service.GetDataStore
local beforeNameWrite = nil
local beforeGuildRead = nil
service.GetDataStore = function(self, name)
	local handle = getDataStore(self, name)
	if name == "GuildNames_v1" then
		local update = handle.UpdateAsync
		handle.UpdateAsync = function(store, ...)
			if beforeNameWrite then
				local callback = beforeNameWrite
				beforeNameWrite = nil
				callback()
			end
			return update(store, ...)
		end
	elseif name == "Guilds_v1" then
		local get = handle.GetAsync
		handle.GetAsync = function(store, key)
			if beforeGuildRead then
				beforeGuildRead(key)
			end
			return get(store, key)
		end
	end
	return handle
end
local beforeWrite = nil
local failWrites = false
local failWeekly = false
local failInitialization = true
service.GetOrderedDataStore = function(self, name)
	if failInitialization then
		error("起動時のストア取得障害")
	end
	if failWeekly and string.find(name, "GuildRankingWeek_", 1, true) then
		error("週間ストア取得障害")
	end
	local handle = original(self, name)
	for _, method in { "SetAsync", "UpdateAsync" } do
		local write = handle[method]
		handle[method] = function(store, ...)
			if failWrites then
				error("ランキング保存障害")
			end
			if beforeWrite then
				local callback = beforeWrite
				beforeWrite = nil
				callback()
			end
			return write(store, ...)
		end
	end
	return handle
end
local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local guilds = rt.requireInstance(common:FindFirstChild("GuildStore"))
local created = guilds.create(123, "Owner", "保存不可テスト", 1)
assert(not created, "本番の初期取得障害で作成成功を返さない")
failInitialization = false
local ok, guild = guilds.create(123, "Owner", "並行結果テスト", 1)
assert(ok, "テスト用ギルドを作成できる")
assert(rt.stores.data.Guilds_v1["g_" .. guild.id] ~= nil, "復旧後の作成は永続ストアに保存する")
local result = { xp = 10, won = true, captures = 1, points = 50 }
local function run(fn)
	local done, value = false, nil
	rt:spawn(function()
		value = fn()
		done = true
	end)
	rt:run(40)
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	assert(done, "処理が時間内に完了する")
	return value
end

beforeWrite = function()
	assert(guilds.addResult(guild.id, result, "newer"))
end
assert(run(function()
	return guilds.addResult(guild.id, result, "older")
end))
local saved = guilds.get(guild.id, true)
assert(saved.stats.points == 100, "二試合の戦績は100点")
assert(rt.stores.data.GuildRanking_v1[guild.id] == 100, "遅延した保存で累計順位が巻き戻らない")
assert(rt.stores.data["GuildRankingWeek_" .. saved.weekly.week][guild.id] == 100, "週間順位も巻き戻らない")

failWrites = true
assert(run(function()
	return guilds.addResult(guild.id, result, "repair")
end) == false, "順位保存失敗を成功扱いしない")
failWrites = false
assert(run(function()
	return guilds.addResult(guild.id, result, "repair")
end))
assert(guilds.get(guild.id, true).stats.matches == 3, "再送で試合数を二重加算しない")
assert(rt.stores.data.GuildRanking_v1[guild.id] == 150, "再送で順位を修復する")

failWeekly = true
assert(run(function()
	return guilds.addResult(guild.id, result, "weekly-repair")
end) == false, "本番の週間取得障害をメモリ保存で隠さない")
failWeekly = false
assert(run(function()
	return guilds.addResult(guild.id, result, "weekly-repair")
end))
assert(guilds.get(guild.id, true).stats.matches == 4, "週間障害の再送も重複しない")
beforeNameWrite = function()
	assert(guilds.rename(guild.id, 123, "先に改名した団", rt.baseTime), "先行した改名は成功する")
end
local renamed, reason = guilds.rename(guild.id, 123, "遅れて改名した団", rt.baseTime)
assert(not renamed and reason == "guild.renameCooldown", "並行する改名でも待ち時間を守る")
assert(guilds.get(guild.id, true).name == "先に改名した団", "先行した改名を上書きしない")
assert(rt.stores.data.GuildNames_v1["遅れて改名した団"].released == true, "失敗した改名の予約を解放する")
assert(guilds.dissolve(guild.id, 123))
assert(run(function()
	return guilds.addResult(guild.id, result, "after-dissolve")
end) == false, "解散済みの団に結果を加算しない")
assert(rt.stores.data.GuildRanking_v1[guild.id] == nil, "解散後に順位が復活しない")
local made, same = guilds.create(456, "Owner2", "同名競合の元", 1)
assert(made, "同名競合用の団を作成できる")
beforeNameWrite = function()
	assert(guilds.rename(same.id, 456, "同名競合の先", rt.baseTime), "先行する同名改名は成功する")
end
local changed = guilds.rename(same.id, 456, "同名競合の先", rt.baseTime)
assert(not changed, "並行した同名改名は拒否する")
assert(rt.stores.data.GuildNames_v1["同名競合の先"].id == same.id, "失敗した操作が成功した予約を消さない")

local createdRelease, releasing = guilds.create(789, "Owner3", "古い予約の解放", 1)
assert(createdRelease, "解放競合用の団を作成できる")
beforeNameWrite = function()
	beforeNameWrite = function()
		rt.stores.data.GuildNames_v1["古い予約の解放"] = { id = releasing.id, at = rt.baseTime, token = "new-reservation" }
	end
end
assert(guilds.rename(releasing.id, 789, "解放競合の新名", rt.baseTime), "改名本体は成功する")
assert(rt.stores.data.GuildNames_v1["古い予約の解放"].token == "new-reservation", "遅延した解放は同じ団の新しい予約も消さない")

rt.stores.data.GuildNames_v1["更新された予約"] = { id = "GHOST", at = rt.baseTime - 3600, token = "stale" }
beforeGuildRead = function(key)
	if key == "g_GHOST" then
		beforeGuildRead = nil
		rt.stores.data.GuildNames_v1["更新された予約"] = { id = "GHOST", at = rt.baseTime + rt.now, token = "fresh" }
	end
end
local reclaimed = guilds.create(999, "Owner4", "更新された予約", 1)
assert(not reclaimed, "古い予約の調査中に更新された予約を奪わない")
assert(rt.stores.data.GuildNames_v1["更新された予約"].token == "fresh", "最新の予約が残る")
print("PASS ギルド結果：並行保存・障害復旧・重複排除・解散後の遅延結果")
