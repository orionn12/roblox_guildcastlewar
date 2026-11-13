--!strict
-- 公開メッセージのフィルター・保存失敗・旧版移行・削除を、本番に接続せず検査する。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "profile-message" })
rt:mountProject("lobby.project.json")
local rep, common = rt.game.ReplicatedStorage, rt.game.ServerScriptService.Common
local service = rt.services.DataStoreService
local getStore = service.GetDataStore
local ds = getStore(service, "PlayerData_v1")
local update = ds.UpdateAsync
local failSave = false
function ds.UpdateAsync(self, key, fn)
	if failSave then
		error("simulated write outage")
	end
	return update(self, key, fn)
end
service.GetDataStore = function(self, name, ...)
	return if name == "PlayerData_v1" then ds else getStore(self, name, ...)
end
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local store = rt.requireInstance(common.PlayerStore)
rt.requireInstance(common.SettingsService).start()
local p = rt:addPlayer("MessageAuthor")
rt.stores.data.PlayerData_v1["u_" .. p.UserId] =
	{ version = 9, equipmentVersion = 1, gold = { free = 789, paid = 3 }, receipts = { "kept" }, statusMessage = nil }
local data = store.load(p)
assert(data and data.version == 10 and data.statusMessage == "" and data.gold.free == 789, "移行後の初期本文と通貨")
local before = ds:GetAsync("u_" .. p.UserId)
assert(before.version == 9 and before.migrationBackups["10:1"].data.gold.free == 789, "版9からの移行前の写しを先に保存")
local calls, filterFailure = 0, false
rt.services.TextService.FilterStringAsync = function(_, text, author)
	calls += 1
	assert(author == p.UserId, "本文の作者本人でフィルター")
	if filterFailure then
		error("filter unavailable")
	end
	return {
		GetNonChatStringForBroadcastAsync = function()
			return if text == "mask me" then "#### me" else text
		end,
	}
end
local function request(text)
	rt:run(6)
	return rt:invokeServer("PlayerMessage", p, "set", text)
end
local r = request("mask me")
assert(r.ok and r.text == "#### me" and data.statusMessage == "#### me", "伏せ字も拒否せずそのまま保存/表示")
assert(p:GetAttribute("ProfileMessage") == "#### me" and calls == 1, "属性へ渡す本文もフィルター済み")
local public = store.publicProfile(p.UserId)
assert(public.message == "#### me" and public.online and public.gold == nil and public.migrationBackups == nil, "公開する項目を限定")
filterFailure = true
assert(not request("unfiltered").ok and data.statusMessage == "#### me", "フィルター障害では元の本文を保持し未検査の本文を出さない")
filterFailure = false
assert(not request(string.rep("あ", 51)).ok and not request("line\nbreak").ok and not request(string.char(255)).ok, "文字数/改行/不正UTF8を拒否")
failSave = true
local finished, failed = false, nil
rt.server.values.task.spawn(function()
	failed = request("write fails")
	finished = true
end)
rt:run(18)
assert(finished and failed and not failed.ok and data.statusMessage == "#### me", "保存障害では公開中の本文を変えない")
failSave = false
assert(request("").ok and data.statusMessage == "", "空欄で削除できる")
-- 11/13 Claude：作者がいないときはギルドの記録の本文（書いたときに通したもの）を見せる（D-19ユーザー決定）
local guilds = rt.requireInstance(common.GuildStore)
local presence = rt.requireInstance(common.GuildPresence)
rt.requireInstance(common.ProfileMirror).start()
local created, guild = guilds.create(900001, "Leader", "Message Guild", 1)
assert(created, "試験用ギルド")
local gid = (guild :: any).id
assert(request("加入前に書いた本文").ok, "未所属でも本文を保存できる")
assert(guilds.join(gid, p.UserId, "MessageAuthor"))
store.update(p, function(d)
	d.guildIds = { gid }
	d.guildId = gid
end)
rt:run(1)
assert(
	(guilds.get(gid, true).profileMessages or {})[tostring(p.UserId)] == "加入前に書いた本文",
	"加入時にも既存の公開本文を同期する"
)
local mirrorWrite = guilds.setProfileMessage
guilds.setProfileMessage = function()
	return false, "simulated guild write outage"
end
assert(request("書込み失敗中の古い本文").ok, "本人の本文保存とギルドへの転記失敗を区別する")
assert(request("再試行する最新の本文").ok, "転記の失敗中も本人の最新本文は保存できる")
guilds.setProfileMessage = mirrorWrite
rt:run(35)
assert(
	guilds.get(gid, true).profileMessages[tostring(p.UserId)] == "再試行する最新の本文",
	"転記失敗から復旧したら最新の本文だけを反映する"
)
assert(request("今日は夜9時ごろ来ます").ok, "上限内の本文を保存")
rt:run(1)
assert(guilds.get(gid, true).profileMessages[tostring(p.UserId)] == "今日は夜9時ごろ来ます", "書いた本文をギルドの記録へ写す")
presence.start(store.get, store.Changed)
rt:run(2)
assert(rt.stores.data["GuildSeen_v1_" .. gid][tostring(p.UserId)] % 2 == 1, "在席中はオンラインの印")
assert(store.release(p))
rt:removePlayer(p)
rt:run(1)
local seenValue = rt.stores.data["GuildSeen_v1_" .. gid][tostring(p.UserId)]
assert(seenValue % 2 == 0 and seenValue > 0, "退出でオフラインと時刻を書く")
local reads = 0
local function view()
	return store.publicProfile(p.UserId, guilds.get(gid, true))
end
view()
rt:run(1)
local offline = view()
assert(
	not offline.online and offline.lastSeenAt > 0 and offline.message == "今日は夜9時ごろ来ます",
	"作者がいなくても、ギルドの記録の本文と最後のログインを見せる"
)
assert(ds:GetAsync("u_" .. p.UserId).migrationBackups["10:1"], "通常保存でも移行前の写しを保持")
-- 作者がいないときはフィルターを呼ばない（呼ぶと失敗する。公式・11/13 A実機）
rt.services.TextService.FilterStringAsync = function()
	error("The sender must be connected to the current server")
end
local getAsync = ds.GetAsync
function ds.GetAsync(self, key, ...)
	if key == "u_" .. p.UserId then
		reads += 1
	end
	return getAsync(self, key, ...)
end
for _ = 1, 20 do
	rt:run(30)
	assert(view().message == "今日は夜9時ごろ来ます", "作者不在でフィルターが使えなくても保存済みの本文を出す")
end
assert(reads == 0, "一覧の表示で他人の保存データを読まない（E-32②）")
ds.GetAsync = getAsync
-- 作者が戻ると通し直し、結果を保存とギルドの記録へ反映する
local rejoined = rt:addPlayer("ReturningAuthor")
local rejoinKey = "u_" .. rejoined.UserId
rt.stores.data.PlayerData_v1[rejoinKey] =
	{ version = 10, equipmentVersion = 1, gold = { free = 55, paid = 0 }, statusMessage = "保存済み", guildIds = { gid }, guildId = gid }
assert(guilds.join(gid, rejoined.UserId, "ReturningAuthor"))
rt.services.TextService.FilterStringAsync = function(_, _, author)
	assert(author == rejoined.UserId, "通し直しも作者本人のIDで")
	return {
		GetNonChatStringForBroadcastAsync = function()
			return "再検査済み"
		end,
	}
end
local reloaded = store.load(rejoined)
rt:run(1)
assert(reloaded and reloaded.statusMessage == "再検査済み", "ログインで通し直した結果を保存する")
assert(
	store.publicProfile(rejoined.UserId).message == "再検査済み" and rejoined:GetAttribute("ProfileMessage") ~= nil,
	"在室中は今回通した本文"
)
assert(guilds.get(gid, true).profileMessages[tostring(rejoined.UserId)] == "再検査済み", "通し直した結果をギルドの記録へ写す")
assert(store.release(rejoined))
rt:removePlayer(rejoined)
-- ログインの通し直しに失敗したら、前に通った保存済みの本文を使う（未検査の本文ではない）
local again = rt:addPlayer("FilterDownAuthor")
rt.stores.data.PlayerData_v1["u_" .. again.UserId] =
	{ version = 10, equipmentVersion = 1, gold = { free = 1, paid = 0 }, statusMessage = "前に通った本文" }
rt.services.TextService.FilterStringAsync = function()
	error("filter unavailable")
end
local kept = store.load(again)
assert(
	kept and kept.statusMessage == "前に通った本文" and store.publicProfile(again.UserId).message == "前に通った本文",
	"通し直しの障害では保存済みの本文を保持して表示"
)
assert(store.release(again))
rt:removePlayer(again)
local departing = rt:addPlayer("DepartDuringFilter")
rt.stores.data.PlayerData_v1["u_" .. departing.UserId] = { version = 10, equipmentVersion = 1, gold = { free = 66, paid = 0 }, statusMessage = "退出前" }
rt.services.TextService.FilterStringAsync = function()
	rt:removePlayer(departing)
	return {
		GetNonChatStringForBroadcastAsync = function()
			return "退出前"
		end,
	}
end
assert(store.load(departing) == nil and store.get(departing) == nil, "再フィルター中に退出した人を読み込み済みに戻さない")
assert(ds:GetAsync("u_" .. departing.UserId).lock == nil, "再フィルター中の退出では保存ロックを解放する")
-- 削除の依頼：本人のデータ、ギルドの記録の本文、すべてのギルドの在席の記録を消す
assert(store.erase(p.UserId))
assert(guilds.eraseUserEverywhere(p.UserId))
assert(store.publicProfile(p.UserId, guilds.get(gid, true)).message == "", "削除した人の本文を出さない")
assert((guilds.get(gid, true).profileMessages or {})[tostring(p.UserId)] == nil, "ギルドの記録の本文も消す")
assert(rt.stores.data["GuildSeen_v1_" .. gid][tostring(p.UserId)] == nil, "在席と最後のログインの記録も消す")
assert(ds:GetAsync("u_" .. p.UserId) == nil, "本文と移行前の写しを同じ現在キーごと削除")
-- 脱退すると、そのギルドの記録から本文と在席を消す
assert(guilds.leave(gid, rejoined.UserId))
assert((guilds.get(gid, true).profileMessages or {})[tostring(rejoined.UserId)] == nil, "脱退で本文を消す")
assert(rt.stores.data["GuildSeen_v1_" .. gid][tostring(rejoined.UserId)] == nil, "脱退で在席の記録を消す")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(
	"PASS 公開メッセージ：版9→10の写し・伏せ字・障害保護・上限・作者不在の表示・通し直し・他人の保存を読まない・削除・脱退"
)
