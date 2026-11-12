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
assert(request("今日は夜9時ごろ来ます").ok, "上限内の本文を保存")
assert(store.release(p))
rt:removePlayer(p)
store.publicProfile(p.UserId)
rt:run(1)
local offline = store.publicProfile(p.UserId)
assert(
	not offline.online and offline.lastSeenAt > 0 and offline.message == "今日は夜9時ごろ来ます",
	"退出後の最終接続時刻と保存済み本文"
)
assert(ds:GetAsync("u_" .. p.UserId).migrationBackups["10:1"], "通常保存でも移行前の写しを保持")
rt.services.TextService.FilterStringAsync = function(_, _, author)
	assert(author == p.UserId, "読み出しでも保存した作者のIDを使う")
	return {
		GetNonChatStringForBroadcastAsync = function()
			return "再検査済み"
		end,
	}
end
rt:run(31)
store.publicProfile(p.UserId)
rt:run(1)
assert(store.publicProfile(p.UserId).message == "再検査済み", "保存済み本文は読み出し時に再フィルターする")
rt.services.TextService.FilterStringAsync = function()
	error("filter unavailable on retrieval")
end
rt:run(31)
store.publicProfile(p.UserId)
rt:run(1)
assert(store.publicProfile(p.UserId).message == "", "読み出しのフィルター障害では本文を出さない")
assert(ds:GetAsync("u_" .. p.UserId).statusMessage == "今日は夜9時ごろ来ます", "表示失敗で保存した本文を消さない")
local rejoined = rt:addPlayer("ReturningAuthor")
local rejoinKey = "u_" .. rejoined.UserId
rt.stores.data.PlayerData_v1[rejoinKey] = { version = 10, equipmentVersion = 1, gold = { free = 55, paid = 0 }, statusMessage = "保存済み" }
local reloaded = store.load(rejoined)
assert(reloaded and reloaded.statusMessage == "保存済み", "再接続時のフィルター障害でも永続本文を保持")
assert(
	store.publicProfile(rejoined.UserId).message == "" and rejoined:GetAttribute("ProfileMessage") == "",
	"再接続で未検査の保存本文を公開しない"
)
assert(rt:invokeServer("PlayerMessage", rejoined, "get").text == "", "取得の応答も今回の検査を通った本文だけ")
assert(store.release(rejoined))
rt:removePlayer(rejoined)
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
assert(store.erase(p.UserId))
assert(store.publicProfile(p.UserId).message == "", "削除した人のキャッシュを残さない")
assert(ds:GetAsync("u_" .. p.UserId) == nil, "本文と移行前の写しを同じ現在キーごと削除")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 公開メッセージ：版9→10の写し・伏せ字・障害保護・上限・削除・限定公開・最終接続")
