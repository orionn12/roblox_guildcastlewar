-- 本番モードの模擬環境で使う DataStore / MemoryStore の代わり。
-- ・保存できない値（Color3 などの Roblox の型、数字と文字が混ざったキー、関数）を入れたらエラーにする
--   （本番の DataStore / MemoryStore と同じく、実行時に失敗するのを先に見つけるため）
-- ・中身をファイルに書き出し・読み込みできる（ロビーと戦場を別のプロセスで動かしてつなぐため）

local serde = require("@lune/serde")

local Stores = {}

-- 保存できる値か確かめる。path はエラーの場所の表示用
local function validate(value, path)
	local t = typeof(value)
	if t == "nil" or t == "boolean" or t == "number" or t == "string" then
		if t == "number" and value ~= value then
			error(`保存できない値（NaN）: {path}`, 0)
		end
		return
	end
	if t ~= "table" then
		error(`保存できない型 {t}: {path}`, 0)
	end
	local n = #value
	local hasString, hasNumber = false, false
	for k, v in value do
		if type(k) == "number" then
			hasNumber = true
			if k < 1 or k > n or k ~= math.floor(k) then
				error(`配列に穴がある、または数字のキー: {path}[{k}]`, 0)
			end
		elseif type(k) == "string" then
			hasString = true
		else
			error(`保存できないキーの型 {type(k)}: {path}`, 0)
		end
		validate(v, `{path}.{tostring(k)}`)
	end
	if hasString and hasNumber then
		error(`配列と辞書が混ざった表: {path}`, 0)
	end
end
Stores.validate = validate

local function copy(value)
	if value == nil then
		return nil
	end
	return serde.decode("json", serde.encode("json", value))
end

function Stores.new(rt, initial)
	local self = {
		data = (initial and initial.data) or {}, -- name → key → value
		memory = (initial and initial.memory) or {}, -- name → key → { value, expires }（expires は os.time 基準）
		writes = 0,
	}

	local function now()
		return rt.baseTime + rt.now
	end

	function self.dataStore(name)
		self.data[name] = self.data[name] or {}
		local bucket = self.data[name]
		local store = {}
		function store.ListKeysAsync(_, prefix, pageSize)
			local keys = {}
			for key in bucket do
				if not prefix or key:sub(1, #prefix) == prefix then
					table.insert(keys, key)
				end
			end
			table.sort(keys)
			local size, offset = pageSize or 50, 1
			local pages = { IsFinished = #keys <= size }
			function pages:GetCurrentPage()
				local rows = {}
				for i = offset, math.min(offset + size - 1, #keys) do
					table.insert(rows, { KeyName = keys[i] })
				end
				return rows
			end
			function pages:AdvanceToNextPageAsync()
				offset += size
				self.IsFinished = offset + size > #keys
			end
			return pages
		end
		function store.GetAsync(_, key)
			return copy(bucket[key])
		end
		function store.SetAsync(_, key, value)
			validate(value, name .. "/" .. key)
			bucket[key] = copy(value)
			self.writes += 1
		end
		function store.UpdateAsync(_, key, fn)
			local new = fn(copy(bucket[key]))
			if new == nil then
				return nil
			end
			if new ~= nil then
				validate(new, name .. "/" .. key)
				bucket[key] = copy(new)
				self.writes += 1
			end
			return copy(bucket[key])
		end
		function store.RemoveAsync(_, key)
			bucket[key] = nil
			self.writes += 1
		end
		return store
	end

	-- 並び替えできる DataStore（値は整数だけ）
	function self.orderedStore(name)
		self.data[name] = self.data[name] or {}
		local bucket = self.data[name]
		local store = {}
		function store.SetAsync(_, key, value)
			assert(type(value) == "number" and value == math.floor(value), `OrderedDataStore には整数だけ: {name}/{key}`)
			bucket[key] = value
			self.writes += 1
		end
		function store.GetAsync(_, key)
			return bucket[key]
		end
		function store.UpdateAsync(_, key, fn)
			local value = fn(bucket[key])
			if value == nil then
				return nil
			end
			store:SetAsync(key, value)
			return value
		end
		function store.RemoveAsync(_, key)
			bucket[key] = nil
			self.writes += 1
		end
		function store.GetSortedAsync(_, ascending, pageSize)
			local rows = {}
			for k, v in bucket do
				table.insert(rows, { key = k, value = v })
			end
			table.sort(rows, function(a, b)
				if a.value ~= b.value then
					if ascending then
						return a.value < b.value
					end
					return a.value > b.value
				end
				return a.key < b.key
			end)
			local size, offset = pageSize or 50, 1
			local pages = { IsFinished = #rows <= size }
			function pages:GetCurrentPage()
				local page = {}
				for i = offset, math.min(offset + size - 1, #rows) do
					table.insert(page, rows[i])
				end
				return page
			end
			function pages:AdvanceToNextPageAsync()
				offset += size
				self.IsFinished = offset + size > #rows
			end
			return pages
		end
		return store
	end

	function self.sortedMap(name)
		self.memory[name] = self.memory[name] or {}
		local bucket = self.memory[name]
		local function live(key)
			local e = bucket[key]
			if e and e.expires > now() then
				return e
			end
			bucket[key] = nil
			return nil
		end
		local map = {}
		function map.GetAsync(_, key)
			local e = live(key)
			return if e then copy(e.value) else nil
		end
		function map.SetAsync(_, key, value, ttl)
			validate(value, name .. "/" .. key)
			bucket[key] = { value = copy(value), expires = now() + ttl }
			return true
		end
		function map.UpdateAsync(_, key, fn, ttl)
			local e = live(key)
			local new = fn(if e then copy(e.value) else nil)
			if new ~= nil then
				validate(new, name .. "/" .. key)
				bucket[key] = { value = copy(new), expires = now() + ttl }
				return copy(new)
			end
			return nil
		end
		function map.RemoveAsync(_, key)
			bucket[key] = nil
		end
		function map.GetRangeAsync(_, direction, count, lower, upper)
			assert(not lower or lower.sortKey == nil, "mock map only stores entries without sort keys")
			assert(not upper or upper.sortKey == nil, "mock map only stores entries without sort keys")
			local keys = {}
			for k in bucket do
				if live(k) and (not lower or not lower.key or k > lower.key) and (not upper or not upper.key or k < upper.key) then
					table.insert(keys, k)
				end
			end
			table.sort(keys, function(a, b)
				return if tostring(direction):match("Descending$") then a > b else a < b
			end)
			local list = {}
			for i = 1, math.min(count, #keys) do
				table.insert(list, { key = keys[i], value = copy(bucket[keys[i]].value) })
			end
			return list
		end
		return map
	end

	function self.snapshot()
		return { data = self.data, memory = self.memory }
	end

	return self
end

return Stores
