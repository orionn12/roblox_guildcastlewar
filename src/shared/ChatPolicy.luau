--!strict
-- 同じ配送規則を実チャットと運営用の送受信プレビューで使う。
local Policy = {}
export type Member = { zone: string?, guild: string?, alliance: string?, team: string? }
function Policy.canDeliver(mode: string, source: Member, target: Member): boolean
	if mode == "public" then
		-- ロビーの全体は、いまいる場所の全員（4.7・11/4）。場所のない戦場では全員
		return source.zone == nil or target.zone == nil or source.zone == target.zone
	end
	if mode == "near" then
		return source.zone == nil or target.zone == nil or source.zone == target.zone
	end
	local id = if mode == "guild" then source.guild elseif mode == "alliance" then source.alliance elseif mode == "team" then source.team else nil
	local other = if mode == "guild" then target.guild elseif mode == "alliance" then target.alliance elseif mode == "team" then target.team else nil
	return id ~= nil and id ~= "" and id == other
end
function Policy.preview(mode: string, zone: string): { { key: string, delivered: boolean } }
	local source: Member = { zone = zone, guild = "a", alliance = "alliance", team = "team" }
	local cases: { Member & { key: string } } = {
		{ key = "adminChat.same", zone = zone, guild = "a", alliance = "alliance", team = "team" },
		{ key = "adminChat.outside", zone = if zone == "hall" then "room1" else "hall", guild = "a", alliance = "alliance", team = "team" },
		{ key = "adminChat.ally", zone = zone, guild = "b", alliance = "alliance", team = "team" },
		{ key = "adminChat.enemy", zone = zone, guild = "enemy", alliance = "enemy", team = "enemy" },
		{ key = "adminChat.none", zone = zone },
	}
	local rows = {}
	for _, target in cases do
		table.insert(rows, { key = target.key, delivered = Policy.canDeliver(mode, source, target) })
	end
	return rows
end
return Policy
