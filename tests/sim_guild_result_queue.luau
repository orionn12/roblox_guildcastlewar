-- 試合結果の順番待ち（設計書 12.6・16.4）：戦場で何度やり直しても反映できなかったギルドの結果を保存しておき、
-- あとでロビーのサーバーが反映する。二重に足さない。解散したギルドの結果は捨てる。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "result-queue-test" })
rt:mountProject("lobby.project.json")
local failing = false
local original = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = original(service, name)
	if name == "Guilds_v1" then
		local update = handle.UpdateAsync
		handle.UpdateAsync = function(store, key, fn)
			if failing then
				error("injected guild outage")
			end
			return update(store, key, fn)
		end
	end
	return handle
end
local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local guilds = rt.requireInstance(common:FindFirstChild("GuildStore"))
local p = rt:addPlayer("Master")
local function run(fn, seconds)
	local done, a, b = false, nil, nil
	rt:spawn(function()
		a, b = fn()
		done = true
	end)
	rt:run(seconds or 60)
	assert(done, "operation did not finish")
	return a, b
end
local ok, g = guilds.create(p.UserId, p.Name, "順番待ち団", 1)
assert(ok and type(g) == "table", "guild created")
local id = g.id
local result = { xp = 10, won = true, captures = 1, points = 50 }

-- 障害中：やり直しても反映できず "failed"。順番待ちに入れる
failing = true
local applied, why = run(function()
	return guilds.addResult(id, result, "queued-match#1")
end)
assert(not applied and why == "failed", "outage reports a retryable failure")
assert(guilds.queueResult(id, result, "queued-match#1"), "result is queued")
assert(rt.stores.data.Guilds_v1["g_" .. id].stats.matches == 0, "nothing applied during the outage")

-- 障害中に取り出しても、消さずに残す
local drained = run(function()
	return guilds.drainQueue(5)
end)
assert(drained == 0, "queue keeps entries while the outage continues")

-- 復旧したら反映して消す。もう一度取り出しても二重に足さない
failing = false
drained = run(function()
	return guilds.drainQueue(5)
end)
assert(drained == 1, "queued result applied after recovery (" .. tostring(drained) .. ")")
local saved = rt.stores.data.Guilds_v1["g_" .. id]
assert(saved.stats.matches == 1 and saved.stats.points == 50, "applied exactly once")
assert(rt.stores.data.GuildResultQueue_v1["queued-match#1|" .. id] == nil, "queue entry removed")
drained = run(function()
	return guilds.drainQueue(5)
end)
assert(drained == 0 and rt.stores.data.Guilds_v1["g_" .. id].stats.matches == 1, "no double counting")

-- 解散したギルドの結果は捨てる
assert(guilds.queueResult(id, result, "queued-match#2"), "second result queued")
assert(guilds.dissolve(id, p.UserId), "guild dissolved")
drained = run(function()
	return guilds.drainQueue(5)
end)
assert(drained == 1, "result for a dissolved guild is discarded")
assert(rt.stores.data.GuildResultQueue_v1["queued-match#2|" .. id] == nil, "discarded entry removed")
-- 見張り（14.2 #39）：障害が続いて古い結果が残っていると、ロビーのサーバーが警告する
local ok2, g2 = guilds.create(p.UserId, p.Name, "見張り確認団", 2)
assert(ok2 and type(g2) == "table", "second guild created")
failing = true
assert(guilds.queueResult(g2.id, result, "stuck-match#1"), "stuck result queued")
rt.stores.data.GuildResultQueueIndex_v1["stuck-match#1|" .. g2.id] = rt.baseTime + rt.now - 7200 -- 2時間前から残っている
local count, oldest = guilds.queueStatus(20)
assert(count == 1 and oldest >= 7000, "queue status reports count and age")
rt:runServerScript("Lobby")
rt:run(90)
local warned = false
for _, w in rt.warnings do
	if string.find(tostring(w), "試合結果の順番待ち", 1, true) then
		warned = true
	end
end
assert(warned, "the lobby warns when queued results stay unapplied")
failing = false

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 試合結果の順番待ちのテスト OK")
