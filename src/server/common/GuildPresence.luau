--!strict
-- ギルドの一覧に出す「オンライン／最後のログイン」（#374・11/13 Claude）。
-- ギルドごとの並び替えできる DataStore（GuildSeen_v1_<ギルドID>）に、メンバーごとの1つのキーで持つ。
--  値 = 時刻(os.time) * 2 + (オンラインなら1)
-- ・1回の GetSortedAsync でギルド全員分を読む（メンバーごとに保存データを読まない。E-32②）
-- ・書き込みは本人のキーだけ（同じキーへの書き込みが集中しない）
-- ・オンラインの印は HEARTBEAT ごとに書き直す。落ちたサーバーの印は STALE 秒で無効
-- ・削除の依頼では、すべてのギルドの本人のキーを消す（GuildStore.eraseUserEverywhere）
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local GuildPresence = {}

local HEARTBEAT = 300
local STALE = HEARTBEAT * 2 + 60
local READ_SECONDS = 60
local PAGE = 100 -- 1ギルドは最大50人（Config.Guild.MaxMemberCap）

type Entry = { online: boolean, seenAt: number }
local cache: { [string]: { at: number, rows: { [string]: Entry } } } = {}
local loading: { [string]: boolean } = {}
local erased: { [number]: boolean } = {}
local changedEvent = Instance.new("BindableEvent")
GuildPresence.Changed = changedEvent.Event -- (guildId)

local function now(): number
	return os.time()
end

local function store(guildId: string): OrderedDataStore?
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore("GuildSeen_v1_" .. guildId)
	end)
	return if ok then result else nil
end

-- 保存や読み込みの枠を使い切らない。枠が分からない環境（模擬など）では使ってよい
local function budget(kind: Enum.DataStoreRequestType, need: number): boolean
	local ok, left = pcall(function()
		return DataStoreService:GetRequestBudgetForRequestType(kind)
	end)
	return not ok or type(left) ~= "number" or left >= need
end

function GuildPresence.decode(value: any): Entry?
	if type(value) ~= "number" or value < 0 then
		return nil
	end
	local seenAt = math.floor(value / 2)
	return { online = value % 2 == 1 and now() - seenAt < STALE, seenAt = seenAt }
end

local function write(guildIds: { string }, userId: number, online: boolean)
	if erased[userId] then
		return
	end
	local value = now() * 2 + (if online then 1 else 0)
	for _, guildId in guildIds do
		if guildId ~= "" and budget(Enum.DataStoreRequestType.SetIncrementSortedAsync, 10) then
			local s = store(guildId)
			if s then
				pcall(function()
					s:SetAsync(tostring(userId), value)
				end)
				local c = cache[guildId]
				if c then
					c.rows[tostring(userId)] = { online = online, seenAt = math.floor(value / 2) }
				end
			end
		end
	end
end

-- ギルド全員の状態。古ければ裏で読み直し、読み終えたら Changed を1回だけ出す
function GuildPresence.rows(guildId: string): { [string]: Entry }
	local c = cache[guildId]
	if (not c or now() - c.at >= READ_SECONDS) and not loading[guildId] then
		if budget(Enum.DataStoreRequestType.GetSortedAsync, 3) then
			loading[guildId] = true
			task.spawn(function()
				local s = store(guildId)
				local ok, page = pcall(function()
					return if s then s:GetSortedAsync(false, PAGE):GetCurrentPage() else {}
				end)
				loading[guildId] = nil
				if not ok then
					-- 読めなかったときは前の結果を使い、すぐには読み直さない
					if c then
						c.at = now()
					else
						cache[guildId] = { at = now(), rows = {} }
					end
					return
				end
				local rows: { [string]: Entry } = {}
				for _, row in page :: any do
					local uid = tostring(row.key)
					local entry = GuildPresence.decode(row.value)
					if entry and not erased[tonumber(uid) or 0] then
						rows[uid] = entry
					end
				end
				cache[guildId] = { at = now(), rows = rows }
				changedEvent:Fire(guildId)
			end)
		end
	end
	return if c then c.rows else {}
end

-- そのギルドの1人分。このサーバーにいる人はオンライン
function GuildPresence.of(guildId: string?, userId: number): Entry
	if erased[userId] then
		return { online = false, seenAt = 0 }
	end
	local here = Players:GetPlayerByUserId(userId)
	if here and here.Parent then
		return { online = true, seenAt = now() }
	end
	if not guildId or guildId == "" then
		return { online = false, seenAt = 0 }
	end
	local entry = GuildPresence.rows(guildId)[tostring(userId)]
	return if entry then { online = entry.online and now() - entry.seenAt < STALE, seenAt = entry.seenAt } else { online = false, seenAt = 0 }
end

-- 脱退・追放のあと（失敗しても削除の依頼のときに消し直す）
function GuildPresence.forget(guildId: string, userId: number)
	local c = cache[guildId]
	if c then
		c.rows[tostring(userId)] = nil
	end
	local s = store(guildId)
	if s then
		pcall(function()
			s:RemoveAsync(tostring(userId))
		end)
	end
end

-- 削除の依頼：消せたら true。キーがあるかを確かめずに消す（RemoveAsync は無いキーでも成功する）
function GuildPresence.erase(guildId: string, userId: number): boolean
	erased[userId] = true
	local c = cache[guildId]
	if c then
		c.rows[tostring(userId)] = nil
	end
	local s = store(guildId)
	if not s then
		return false
	end
	local ok = pcall(function()
		s:RemoveAsync(tostring(userId))
	end)
	return ok
end

-- 削除のあと、同じ人が新しく遊び始めたら記録してよい
function GuildPresence.clearErased(userId: number)
	erased[userId] = nil
end

local function guildIdsOf(data: any): { string }
	local ids: { string } = {}
	if type(data) == "table" then
		for _, id in (if type(data.guildIds) == "table" then data.guildIds else {}) :: { string } do
			if type(id) == "string" and id ~= "" and not table.find(ids, id) then
				table.insert(ids, id)
			end
		end
		if type(data.guildId) == "string" and data.guildId ~= "" and not table.find(ids, data.guildId) then
			table.insert(ids, data.guildId)
		end
	end
	return ids
end

local function same(a: { string }, b: { string }): boolean
	if #a ~= #b then
		return false
	end
	for _, id in a do
		if not table.find(b, id) then
			return false
		end
	end
	return true
end

-- changed：PlayerStore.Changed。所属が変わったときだけ書き直す（お金などの変化では書かない）
function GuildPresence.start(getData: (Player) -> any, changed: RBXScriptSignal?)
	local known: { [Player]: { string } } = {}
	local function mark(player: Player)
		local data = getData(player)
		if data then
			local ids = guildIdsOf(data)
			-- 抜けたギルドには「オフライン」を書いて、オンラインの印を残さない
			local previous = known[player]
			if previous then
				for _, old in previous do
					if not table.find(ids, old) then
						write({ old }, player.UserId, false)
					end
				end
			end
			known[player] = ids
			write(ids, player.UserId, true)
		end
	end
	local function added(player: Player)
		-- 保存データの読み込みを待ってから書く（最大60秒）
		for _ = 1, 60 do
			if not player.Parent or getData(player) then
				break
			end
			task.wait(1)
		end
		if player.Parent and not known[player] then
			mark(player)
		end
	end
	Players.PlayerAdded:Connect(added)
	for _, player in Players:GetPlayers() do
		task.spawn(added, player)
	end
	if changed then
		changed:Connect(function(player: Player)
			local ids = known[player]
			if ids and player.Parent and not same(ids, guildIdsOf(getData(player))) then
				mark(player)
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		local ids = known[player]
		known[player] = nil
		if ids then
			write(ids, player.UserId, false)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(HEARTBEAT)
			for _, player in Players:GetPlayers() do
				mark(player)
				task.wait(0.2)
			end
		end
	end)
	return mark
end

return GuildPresence
