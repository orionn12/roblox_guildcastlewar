--!strict
-- 移行前の値を同じ保存に含める。別キーへの書込みやAPI呼出しはしない。
local Backup = {}
local function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for k, v in value do
		result[k] = copy(v)
	end
	return result
end
function Backup.retain(source: any, now: number, retention: number): any
	local result = table.clone(source)
	local kept = {}
	for id, entry in source.migrationBackups or {} do
		if type(entry) == "table" and type(entry.at) == "number" and now - entry.at < retention then
			kept[id] = copy(entry)
		end
	end
	result.migrationBackups = if next(kept) then kept else nil
	return result
end
function Backup.prepare(source: any, version: number, equipmentVersion: number, now: number, retention: number): any
	local result = Backup.retain(source, now, retention)
	if (source.version or 1) < version or (source.equipmentVersion or 0) < equipmentVersion then
		local id = tostring(version) .. ":" .. tostring(equipmentVersion)
		local entries = result.migrationBackups or {}
		if not entries[id] then
			local original = copy(source)
			original.lock, original.migrationBackups = nil, nil
			entries[id] = { at = now, fromVersion = source.version or 1, fromEquipmentVersion = source.equipmentVersion or 0, data = original }
		end
		result.migrationBackups = entries
	end
	return result
end
-- 保守時の読取り用。自動で本体へ書き戻さない。
function Backup.read(source: any, target: string, now: number, retention: number): any?
	local entries = Backup.retain(source, now, retention).migrationBackups
	return if entries and entries[target] then copy(entries[target].data) else nil
end
return Backup
