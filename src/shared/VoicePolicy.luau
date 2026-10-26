--!strict
-- ボイスの送受信対象。所属はサーバーだけが渡す。音声やIDを永続保存しない。
local VoicePolicy = {}
export type Mode = "near" | "guild" | "alliance" | "team"
-- zone：ロビーでいまいる部屋（#174）。近くのボイスは同じ部屋の人にだけ届く。戦場など部屋のない場所では nil
export type Member = { userId: number, mode: Mode, eligible: boolean, guild: string?, alliance: string?, team: string?, zone: string? }
VoicePolicy.Modes = { "near", "guild", "alliance", "team" }
local function group(member: Member, mode: Mode): string?
	return if mode == "guild" then member.guild elseif mode == "alliance" then member.alliance elseif mode == "team" then member.team else nil
end
function VoicePolicy.valid(mode: any): boolean
	return typeof(mode) == "string" and table.find(VoicePolicy.Modes, mode) ~= nil
end
function VoicePolicy.available(member: Member, mode: Mode): boolean
	local id = group(member, mode)
	return member.eligible and (mode == "near" or (id ~= nil and id ~= ""))
end
function VoicePolicy.recipients(source: Member, members: { Member }): { number }
	local ids = {}
	if not VoicePolicy.available(source, source.mode) then
		return ids
	end
	for _, listener in members do
		if listener.userId == source.userId or not listener.eligible or listener.mode ~= source.mode then
			continue
		end
		local sourceGroup = group(source, source.mode)
		if source.mode == "near" and source.zone ~= nil and listener.zone ~= nil and source.zone ~= listener.zone then
			continue -- 別の部屋の人には、近くのボイスは届かない
		end
		if source.mode == "near" or (sourceGroup ~= nil and sourceGroup ~= "" and sourceGroup == group(listener, source.mode)) then
			table.insert(ids, listener.userId)
		end
	end
	return ids
end
return VoicePolicy
