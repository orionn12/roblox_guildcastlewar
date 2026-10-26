--!strict
local q = require("../src/shared/Quests")
local start = 1790521200 -- 月曜0時JST
local state, gold = q.apply(nil, start, "m1", { matches = 1, contribution = 100 })
assert(gold == 200, "日替わり2件を各100で一度だけ受け取る")
local again, duplicate = q.apply(state, start, "m1", { matches = 1, contribution = 100 })
assert(duplicate == 0 and again.weekly.weekly_matches == 1, "重複した結果は進捗も報酬も増やさない")
local rows = q.view(state, start)
assert(rows[1].completed and rows[2].progress == 100 and rows[3].progress == 1, "表示値と保存値が一致")
for i = 2, 5 do
	state, gold = q.apply(state, start + i, "m" .. i, { matches = 1, contribution = 225 })
end
assert(gold == 600, "週替わり2件を各300で受取")
local nextDay, daily = q.apply(state, start + 86400, "next-day", { matches = 1, contribution = 100 })
assert(daily == 200 and nextDay.weekly.weekly_matches == 5, "日替わりだけ更新し週替わりは維持")
local nextWeek, weekly = q.apply(nextDay, start + 7 * 86400, "next-week", { matches = 1, contribution = 100 })
assert(weekly == 200 and nextWeek.weekly.weekly_matches == 1, "月曜に週替わり更新")
local idle, idleGold = q.apply(nil, start, "idle", { matches = 0, contribution = 0 })
assert(idleGold == 0 and idle.daily.daily_match == 0, "放置は進捗も報酬もなし")
assert(q.normalize({ daily = "invalid", receipts = { 3, false } }, start).day, "旧/不正データを安全に初期化")
print("✓ 日替わり・週替わり・自動受取・重複排除・期間更新・放置除外 OK")
local full, total = q.default(start), 0
for i = 1, 15 do
	local amount
	full, amount = q.apply(full, start, "full-" .. i, { matches = 1, contribution = 100 })
	total += amount
end
assert(#q.list == 6 and total == 1200, "three daily at 100 and three weekly at 300")
assert(full.pendingGold == 1200 and full.pendingDaily == 3 and full.pendingWeekly == 3, "presentation aggregates each completed quest")
local rollover = q.normalize(full, start + 7 * 86400)
assert(rollover.pendingGold == 1200, "unseen rewards survive period rollover")
local acknowledged, accepted = q.acknowledge(rollover, start + 7 * 86400, full.pendingId)
assert(accepted and acknowledged.pendingGold == 0 and #acknowledged.receipts == 15, "acknowledgement clears only the presentation, preserving deduplication")
