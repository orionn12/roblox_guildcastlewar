--!strict
-- 削除の依頼（#361⑦）を、実際のDataStoreの過去版の作られ方で確かめる。
-- 公式（versioning-listing-and-caching）：過去版は「各キーのUTCの1時間ごとの最初の書き込み」で作られ、
-- 同じ1時間の後の書き込みはその版を上書きする。削除は数秒で終わるため、削除権の確保（UpdateAsync）と
-- RemoveAsync は同じ1時間に入り、削除権の版は削除印で上書きされて一覧から消える。
-- RemoveVersionAsync の細かい挙動は公式に書かれていないので、ここでは厳しい側に寄せる：
-- 一覧にない版・最新の版を消そうとするとエラーにする。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "erasure-hourly" })
rt:mountProject("lobby.project.json")
local common = rt.game.ServerScriptService.Common

type Entry = { Version: string, hour: number, IsDeleted: boolean, value: any }
local histories: { [string]: { Entry } } = {}
local seq = 0
local removeLatestTried = 0
local removeMissingTried = 0

local function hourNow(): number
	return math.floor((rt.baseTime + rt.now) / 3600)
end

local function record(key: string, value: any, deleted: boolean): string
	seq += 1
	local hour = hourNow()
	local id = string.format("h%d-w%d", hour, seq)
	local list = histories[key] or {}
	histories[key] = list
	local last = list[#list]
	local entry: Entry = { Version = id, hour = hour, IsDeleted = deleted, value = value }
	if last and last.hour == hour then
		list[#list] = entry -- 同じ1時間の書き込みは前の版を上書き
	else
		table.insert(list, entry)
	end
	return id
end

local getStore = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getStore(service, name)
	if name ~= "PlayerData_v1" then
		return handle
	end
	local rawUpdate, rawRemove = handle.UpdateAsync, handle.RemoveAsync
	function handle.UpdateAsync(self, k, fn)
		local updated = rawUpdate(self, k, fn)
		local version = if updated ~= nil then record(k, updated, false) else nil
		local list = histories[k]
		local latest = if list and #list > 0 then list[#list].Version else nil
		local info = newproxy(true)
		getmetatable(info).__index = { Version = version or latest }
		return updated, if version or latest then info else nil
	end
	function handle.RemoveAsync(self, k)
		local old = rawRemove(self, k)
		record(k, nil, true)
		return old
	end
	function handle.ListVersionsAsync(_, k, _, _, _, pageSize)
		local list = {}
		for _, e in histories[k] or {} do
			table.insert(list, { Version = e.Version, IsDeleted = e.IsDeleted })
		end
		local size, offset = pageSize or 50, 1
		local pages = { IsFinished = #list <= size }
		function pages:GetCurrentPage()
			local rows = {}
			for i = offset, math.min(offset + size - 1, #list) do
				table.insert(rows, list[i])
			end
			return rows
		end
		function pages:AdvanceToNextPageAsync()
			offset += size
			self.IsFinished = offset + size > #list
		end
		return pages
	end
	function handle.RemoveVersionAsync(_, k, version)
		local list = histories[k] or {}
		for i, e in list do
			if e.Version == version then
				if i == #list then
					removeLatestTried += 1
					error("cannot remove the latest version")
				end
				table.remove(list, i)
				return
			end
		end
		removeMissingTried += 1
		error("version not found: " .. tostring(version))
	end
	return handle
end

local store = rt.requireInstance(common.PlayerStore)
rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
local data = rt.stores.data.PlayerData_v1

local function hasProfileCopy(key: string): boolean
	for _, e in histories[key] or {} do
		if type(e.value) == "table" and (e.value.gold ~= nil or e.value.version ~= nil) then
			return true
		end
	end
	return false
end

local function prepare(name: string): (number, string)
	local player = rt:addPlayer(name)
	assert(store.load(player), "プロフィールを読み込む")
	store.update(player, function(d)
		d.gold.free = 1234
	end)
	assert(store.release(player), "保存して離れる")
	rt:removePlayer(player)
	return player.UserId, "u_" .. player.UserId
end

-- ① 何時間も前に遊んだ人：前の時間の版が別にあり、削除権と削除印は今の1時間に入る
local uid1, key1 = prepare("HoursAgo")
rt.now += 3 * 3600
assert(hourNow() > histories[key1][#histories[key1]].hour, "前提：最後の保存は前の時間")
local ok1 = store.erase(uid1, function()
	return true
end)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(ok1, "削除権の版が削除印で上書きされて一覧から消えても、削除は完了と報告する")
assert(data[key1] == nil, "現在のプロフィールは消える")
assert(not hasProfileCopy(key1), "プロフィールの中身を持つ過去版が残らない")
assert(removeLatestTried == 0, "最新の版（現在の値・削除印）は消そうとしない")
assert(removeMissingTried == 1, "削除権の版は削除印で上書き済みで、消そうとするとエラーになる場面を通った")

-- ② 抜けた直後（同じ1時間）に削除の依頼が来た人：プロフィールの保存と削除権・削除印が同じ時間の版になる
local before = removeMissingTried
local uid2, key2 = prepare("SameHour")
rt:run(5)
local ok2 = store.erase(uid2, function()
	return true
end)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(ok2, "同じ1時間の中でも削除は完了する")
assert(data[key2] == nil and not hasProfileCopy(key2), "プロフィールも、その中身を持つ過去版も残らない")
assert(removeLatestTried == 0, "最新の版は消そうとしない")
assert(removeMissingTried == before + 1, "同じ時間でも、削除権の版は削除印で上書き済み（エラーでも止まらない）")

-- ③ 削除権の版の削除が本当に失敗した（一覧に残っている）ときは、完了と報告しない
local uid3, key3 = prepare("RealFailure")
rt.now += 2 * 3600
local flaky = true
local getHandle = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getHandle(service, name)
	if name == "PlayerData_v1" then
		local rawRemove = handle.RemoveAsync
		local rawRemoveVersion = handle.RemoveVersionAsync
		function handle.RemoveAsync(self, k)
			-- 時間の境目をまたいだ場合：削除印が次の時間の版になり、削除権の版が一覧に残る
			rt.now += 3600
			return rawRemove(self, k)
		end
		function handle.RemoveVersionAsync(self, k, version)
			if flaky and data[k] == nil then
				flaky = false
				error("simulated transport failure")
			end
			return rawRemoveVersion(self, k, version)
		end
	end
	return handle
end
local strictStore = rt:require({ modules = {}, values = rt.server.values }, common.PlayerStore)
assert(not strictStore.erase(uid3, function()
	return true
end), "削除権の版が一覧に残ったまま消せなかったら、完了と報告しない")
assert(data[key3] == nil and hasProfileCopy(key3), "前提：中身を持つ削除権の版が残っている")
assert(
	strictStore.erase(uid3, function()
		return true
	end),
	"再試行で削除権の版も消して完了する"
)
assert(data[key3] == nil and not hasProfileCopy(key3), "再試行のあと、中身を持つ過去版は残らない")
assert(removeLatestTried == 0, "最新の版は消そうとしない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(
	"PASS 削除：1時間ごとの過去版（同じ時間は上書き）でも、削除権の版が消えた場合は完了・残った場合は再試行で消す"
)
