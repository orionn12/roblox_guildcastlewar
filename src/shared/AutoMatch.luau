--!strict
-- Server-only decisions, shared by lobby routing and authoritative battle admission.
local Config = require("./Config")
local Corps = require("./CorpsRules")
local AutoMatch = {}
export type Battle = {
	remainingSeconds: number,
	totalPlayers: number,
	flags: { [string]: number },
	open: { [string]: boolean }?,
	autoClosed: boolean?,
	reserved: boolean?,
}
export type Choice = { guildId: string, temporary: boolean, replaces: string? }
function AutoMatch.choose(battle: Battle, guildId: string?, acceptsMercenaries: boolean?, random: ((number) -> number)?, incoming: number?): (Choice?, string?)
	battle = table.clone(battle)
	-- Only a new, empty battle creates corps. Never recreate a replaced corps
	-- when its guild later closes recruitment or loses its last human.
	battle.flags = if next(battle.flags) == nil then Corps.seed({}, {}) else table.clone(battle.flags)
	local size = incoming or 1
	if battle.remainingSeconds <= 0 then
		return nil, "join.cutoff"
	end
	if battle.totalPlayers + size > Config.Server.MaxPlayers then
		return nil, "join.full"
	end
	if guildId and battle.flags[guildId] ~= nil then
		if battle.flags[guildId] + size > Config.Match.MaxPerTeam then
			return nil, "join.flagFull"
		end
		return { guildId = guildId, temporary = false }, nil
	end
	if battle.autoClosed and not battle.reserved then
		return nil, "join.cutoff"
	end
	if not battle.reserved and battle.totalPlayers + size > Config.Server.NewTeamJoinLimit then
		return nil, "join.full"
	end
	if not battle.reserved and battle.remainingSeconds <= Config.Match.JoinCutoffSeconds then
		return nil, "join.cutoff"
	end
	if guildId then
		if acceptsMercenaries then
			for _, id in { "tmp_A", "tmp_B" } do
				local n = battle.flags[id]
				if n ~= nil and n + size <= Config.Match.MaxPerTeam then
					return { guildId = guildId, temporary = false, replaces = id }, nil
				end
			end
		end
		return { guildId = guildId, temporary = false }, nil
	end
	local candidates = {}
	local smallest = math.huge

	for id, n in battle.flags do
		if id ~= "CASTLE_GUARD" and (battle.open == nil or battle.open[id] ~= false) then
			if n + size <= Config.Match.MaxPerTeam then
				if n < smallest then
					smallest, candidates = n, { id }
				elseif n == smallest then
					table.insert(candidates, id)
				end
			end
		end
	end
	if #candidates == 0 then
		if battle.flags.tmp_A == nil and battle.flags.tmp_B == nil then
			return { guildId = "tmp_A", temporary = true }, nil
		end
		return nil, "join.noFlag"
	end
	-- 最初の傭兵は城を攻める遠征兵団から。以後は人数差と同数抽選を使う。
	if battle.totalPlayers == 0 and table.find(candidates, "tmp_A") then
		return { guildId = "tmp_A", temporary = true }, nil
	end
	table.sort(candidates)
	local index = if random then random(#candidates) else math.random(1, #candidates)
	local id = candidates[index]
	return { guildId = id, temporary = string.sub(id, 1, 4) == "tmp_" }, nil
end

return AutoMatch
