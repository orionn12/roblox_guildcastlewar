--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "guard-records" })
rt:mountProject("lobby.project.json")
local rep = rt.game:GetService("ReplicatedStorage")
rt.requireInstance(rep.Shared.Net).setup()
local config = rt.requireInstance(rep.Shared.Config)
config.GuardLog.MaxUsers, config.GuardLog.MaxEvents = 2, 3
local admin, target = rt:addPlayer("Operator"), rt:addPlayer("Subject")
config.AdminUserIds = { admin.UserId }
local guard = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.GuardLog)
guard.start()
for _ = 1, 1000 do
	guard.record(target, "skillRate")
end
local record = guard.read(target.UserId)
assert(record.total == 1000 and #record.events == 1, "連打は回数を数え詳細をまとめる")
record.counts.skillRate = 0
assert(guard.read(target.UserId).counts.skillRate == 1000, "読取結果から原本を変更できない")
local before = #rt:remoteFired("Notify")
guard.command(target.UserId, tostring(target.UserId))
rt:run(0.1)
assert(#rt:remoteFired("Notify") == before, "一般利用者には記録を返さない")
guard.command(admin.UserId, tostring(target.UserId))
rt:run(0.1)
local notice = rt:remoteFired("Notify")[before + 1]
assert(notice.to == admin and notice.args[1].args.total == 1000, "運営だけへ正しい件数")
for _ = 1, 5 do
	rt:run(2)
	guard.record(target, "movement", 200, 34)
end
assert(#guard.read(target.UserId).events == 3, "保持する詳細の上限")
rt:run(2)
guard.record(admin, "movement")
rt:run(2)
guard.record({ UserId = 9999 } :: any, "movement")
assert(guard.read(target.UserId) == nil and guard.read(9999), "古い対象から整理し人数上限を守る")
guard.erase(9999)
assert(guard.read(9999) == nil, "消去依頼で制限記録も削除")
assert(target.Parent and admin.Parent, "記録で自動退出させない")
assert(rt.game:GetService("TextChatService"):FindFirstChild("Admin_guard"), "運営用コマンドを登録")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 制限記録・まとめ/上限・原本保護・運営限定・消去・自動処罰なし OK")
