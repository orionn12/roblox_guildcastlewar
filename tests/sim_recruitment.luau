--!strict
-- 本番のストア経路で新設ギルドを募集できることを確認する。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "recruitment-test" })
rt:mountProject("lobby.project.json")
local failIndex = false
local ordered = rt.services.DataStoreService.GetOrderedDataStore
rt.services.DataStoreService.GetOrderedDataStore = function(service, name)
	local handle = ordered(service, name)
	if name == "GuildRecruiting_v1" then
		local update = handle.UpdateAsync
		handle.UpdateAsync = function(store, ...)
			if failIndex then
				error("募集索引の一時障害")
			end
			return update(store, ...)
		end
	end
	return handle
end
local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local guilds = rt.requireInstance(common:FindFirstChild("GuildStore"))
local made, g = guilds.create(123, "Master", "新設の募集団", 1)
assert(made, "新しい団を作成する")
local function listed(id)
	for _, row in guilds.recruiting(20) do
		if row.id == id then
			return row
		end
	end
	return nil
end
assert(guilds.setRecruitment(g.id, 123, true, ""), "leader opts in to public recruitment")
assert(listed(g.id), "一度も試合をしていない団も募集掲示板に載る")
assert(rt.stores.data.GuildRanking_v1[g.id] == nil, "募集登録で戦功順位に架空の記録を作らない")
assert(guilds.setRecruitment(g.id, 123, true, "初心者歓迎"), "募集文を設定する")
assert(listed(g.id).notice == "初心者歓迎", "募集文の変更を表示する")
assert(guilds.dissolve(g.id, 123), "団を解散できる")
assert(listed(g.id) == nil, "解散した団は募集しない")
failIndex = true
local madeAgain, retry = guilds.create(456, "Master2", "索引復旧テスト", 1)
assert(madeAgain, "募集索引が失敗してもギルド本体の保存は維持する")
assert(listed(retry.id) == nil, "索引未反映の状態を再現する")
assert(guilds.setRecruitment(retry.id, 456, true, "Welcome"), "publish after index failure")
failIndex = false
rt:run(61)
assert(guilds.get(retry.id, true), "保存済みの団を読み直せる")
assert(listed(retry.id), "復旧後の取得で索引を再登録する")
local foreign = table.clone(guilds.get(retry.id, true))
foreign.id = "REMOTE"
foreign.name = "別サーバーの団"
rt.stores.data.Guilds_v1.g_REMOTE = foreign
rt.stores.data.GuildRecruiting_v1.REMOTE = rt.baseTime + rt.now
rt:run(31) -- 別サーバーからの変更は一覧キャッシュの期限後に反映される。
assert(listed("REMOTE"), "ローカルで作成していない団も索引から読み込める")
foreign.memberCount = 999
assert(guilds.get("REMOTE", true), "満員状態を再取得できる")
assert(listed("REMOTE") == nil, "満員の団は除外する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 募集掲示板：戦績なしの新設・告知更新・解散")
