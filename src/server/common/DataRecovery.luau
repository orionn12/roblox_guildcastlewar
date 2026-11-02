--!strict
-- サーバー専用の保守処理。Remoteやチャットコマンドへ公開せず、承認済みの復旧時だけ呼び出す。
local DataStores = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local PlayerStore = require(script.Parent.PlayerStore)
local Recovery = {}

local function online(userId: number): boolean
	local player = Players:GetPlayerByUserId(userId)
	return player ~= nil and player.Parent ~= nil
end

local function validId(userId: number): boolean
	return userId > 0 and userId < math.huge and userId == math.floor(userId)
end

-- 読み取りだけ。ページは呼び出し側で順にたどる。
function Recovery.versions(userId: number): (any?, string?)
	if not validId(userId) then
		return nil, "invalid-user"
	end
	local ok, pages = pcall(function()
		return DataStores:GetDataStore("PlayerData_v1"):ListVersionsAsync("u_" .. userId, Enum.SortDirection.Descending, nil, nil, 50)
	end)
	return if ok then pages else nil, if ok then nil else "read-failed"
end

function Recovery.inspect(userId: number, version: string): (any?, string?)
	if not validId(userId) or version == "" then
		return nil, "invalid-request"
	end
	local ok, value = pcall(function()
		return DataStores:GetDataStore("PlayerData_v1"):GetVersionAsync("u_" .. userId, version)
	end)
	if not ok then
		return nil, "read-failed"
	end
	return PlayerStore.prepareRecovery(value)
end

local function sameReceipts(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then
		return false
	end
	for _, id in a do
		if type(id) ~= "string" or not table.find(b, id) then
			return false
		end
	end
	for _, id in b do
		if type(id) ~= "string" or not table.find(a, id) then
			return false
		end
	end
	return true
end

-- 調査時の最新Versionと一致した場合のみ復旧。並行更新・プレイ中・購入の巻き戻しは拒否。
function Recovery.restore(userId: number, sourceVersion: string, expectedVersion: string): (boolean, string?)
	if not validId(userId) or expectedVersion == "" then
		return false, "invalid-request"
	end
	if online(userId) then
		return false, "player-online"
	end
	local candidate, why = Recovery.inspect(userId, sourceVersion)
	if not candidate then
		return false, why
	end
	local reason = "changed-version"
	local ok, result = pcall(function()
		return DataStores:GetDataStore("PlayerData_v1"):UpdateAsync("u_" .. userId, function(current: any, info: DataStoreKeyInfo)
			reason = "changed-version"
			if not info or info.Version ~= expectedVersion or type(current) ~= "table" then
				return nil
			end
			if online(userId) or (current.lock and os.time() - current.lock.at < 90) then
				reason = "player-online"
				return nil
			end
			local supported = PlayerStore.prepareRecovery(current)
			if not supported then
				reason = "unsupported-format"
				return nil
			end
			if not sameReceipts(candidate.receipts, current.receipts or {}) then
				reason = "receipts-changed"
				return nil
			end
			-- 所属は共有ギルドと別保存なので巻き戻さず、現在の関係を保持する。
			local restored = table.clone(candidate) :: any
			for _, field in { "guildId", "guildIds", "pendingGuild", "pendingGuilds" } do
				restored[field] = current[field]
			end
			return restored, info:GetUserIds(), info:GetMetadata()
		end)
	end)
	return ok and result ~= nil, if not ok then "write-failed" elseif result == nil then reason else nil
end

return Recovery
