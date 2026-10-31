--!strict
-- 匿名の日別・JST時間帯別集計。人物・招待先・発言・IPは保存しない。
local Players = game:GetService("Players")
local Run = game:GetService("RunService")
local Http = game:GetService("HttpService")
local Stats = {}
local function store(): DataStore
	return game:GetService("DataStoreService"):GetDataStore("GameStatistics_v1")
end
local pending: { [string]: { [string]: number } } = {}
local cached: { [string]: { [string]: number } } = {}
local retry: { day: string, id: string, counts: { [string]: number } }? = nil
local flushing, started = false, false
local function day(): string
	return os.date("!%Y%m%d", os.time() + 9 * 3600)
end
local function excluded(): boolean
	return workspace:GetAttribute("PrivateDebugOwner") ~= nil
end
function Stats.add(key: string, n: number?)
	if excluded() or #key > 150 or not key:match("^[%w_%.:%-]+$") then
		return
	end
	local amount = n or 1
	if amount ~= amount or math.abs(amount) == math.huge then
		return
	end
	local d = day()
	pending[d] = pending[d] or {}
	pending[d][key] = (pending[d][key] or 0) + amount
end
local function merge(target: { [string]: number }, source: { [string]: number })
	for key, n in source do
		target[key] = (target[key] or 0) + n
	end
end
function Stats.flush()
	if flushing or excluded() then
		return
	end
	flushing = true
	if not retry then
		local d, counts = next(pending)
		if not d then
			flushing = false
			return
		end
		pending[d] = nil
		retry = { day = d, id = Http:GenerateGUID(false), counts = counts }
	end
	local batch = retry
	assert(batch, "統計の送信バッチ")
	local ok = false
	if Run:IsStudio() then
		cached[batch.day] = cached[batch.day] or {}
		merge(cached[batch.day], batch.counts)
		ok = true
	else
		ok = pcall(function()
			store():UpdateAsync("day_" .. batch.day, function(old: any)
				local result = old or { counts = {}, batches = {} }
				if not table.find(result.batches, batch.id) then
					merge(result.counts, batch.counts)
					table.insert(result.batches, batch.id)
					while #result.batches > 512 do
						table.remove(result.batches, 1)
					end
				end
				return result
			end)
		end)
	end
	if ok then
		retry = nil
	end
	flushing = false
end
function Stats.snapshot(requestedDay: string?, readLive: boolean?): any
	local d = requestedDay or day()
	if not d:match("^%d%d%d%d%d%d%d%d$") then
		return { ok = false }
	end
	-- 0件も表示し、未記録・読込失敗と「まだ発生していない」を区別する。
	local counts = { ["guard.defended"] = 0, ["guard.defeated"] = 0, ["symbol.capture.direct"] = 0, ["symbol.capture.erosion"] = 0 }
	local ok = true
	if Run:IsStudio() and not readLive then
		merge(counts, cached[d] or {})
	else
		local success, saved = pcall(function()
			return store():GetAsync("day_" .. d)
		end)
		ok = success
		if success and type(saved) == "table" then
			merge(counts, saved.counts or {})
		end
	end
	if not (Run:IsStudio() and readLive) then
		merge(counts, pending[d] or {})
		if retry and retry.day == d then
			merge(counts, retry.counts)
		end
	end
	return {
		ok = ok,
		day = d,
		timezone = "Asia/Tokyo",
		counts = counts,
		localPlayers = #Players:GetPlayers(),
		temporary = Run:IsStudio() and not readLive,
		pendingBatch = retry ~= nil,
	}
end
function Stats.event(name: string, value: number?, fields: { [string]: any }?)
	local n = value or 1
	if name == "MatchResultByJob" and fields and type(fields.job) == "string" then
		Stats.add("job." .. fields.job)
	elseif name == "GachaPull" then
		Stats.add("economy.gachaDraws", n)
	elseif name == "InviteSent" or name == "InviteArrived" or name == "InviteJoined" then
		Stats.add("invite." .. name, n)
	end
end
function Stats.start()
	if started then
		return
	end
	started = true
	local function joined(player: Player)
		Stats.add("connections")
		task.spawn(function()
			local ok, country = pcall(function()
				return game:GetService("LocalizationService"):GetCountryRegionForPlayerAsync(player)
			end)
			if ok and type(country) == "string" and country:match("^[A-Z][A-Z]$") then
				Stats.add("country." .. country)
			end
		end)
	end
	Players.PlayerAdded:Connect(joined)
	for _, p in Players:GetPlayers() do
		joined(p)
	end
	task.spawn(function()
		while true do
			task.wait(60)
			local hour = os.date("!%H", os.time() + 9 * 3600)
			Stats.add("hour." .. hour .. ".playerMinutes", #Players:GetPlayers())
			Stats.flush()
		end
	end)
	game:BindToClose(function()
		Stats.flush()
	end)
end
return Stats
