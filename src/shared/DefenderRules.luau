--!strict
-- 守備兵団は、人の相手がいない陣営の相手だけをする。
local Rules = {}
Rules.GuildId = "CASTLE_GUARD"
Rules.ReturnDelay = 10
function Rules.count(owner: string?, teams: { [string]: number }): (number, boolean)
	if owner == Rules.GuildId then
		local largest = 0
		for _, n in teams do
			largest = math.max(largest, n)
		end
		return largest, false
	end
	local present, largest = 0, 0
	for _, n in teams do
		if n > 0 then
			present += 1
			largest = math.max(largest, n)
		end
	end
	return if present > 1 then 0 else largest, present > 1
end
return Rules
