--!strict
-- 11/24：人の枠とは別に、各陣営を5人まで兵士で補う。
local Config = require("./Config")
local Progression = require("./Progression")
local Corps = {}
Corps.Order = { "tmp_A", "tmp_B" }
Corps.Defender = "tmp_B"
-- 11/28ユーザー（#447）：兵団の印は金の縁の盾に銀の図柄の紋章の絵（遠征兵団＝騎馬と剣、城塞兵団＝城と槍）。
-- 絵が読み込めないときは、下の図柄（icon）が透けて見える。
local EXPEDITION_IMAGE = 73398115863102
local FORTRESS_IMAGE = 88290958880629
Corps.Teams = {
	tmp_A = { id = "tmp_A", name = "遠征兵団", key = "corps.expedition", rgb = { 200, 60, 60 }, icon = "🐎", colorIndex = 1, image = EXPEDITION_IMAGE },
	tmp_B = { id = "tmp_B", name = "城塞兵団", key = "guard.guildName", rgb = { 60, 110, 210 }, icon = "🛡️", colorIndex = 2, image = FORTRESS_IMAGE },
}
function Corps.definition(id: string): any
	return (Corps.Teams :: any)[id]
end
function Corps.mark(id: string): { symbol: number, bg: number, color: number, image: number? }?
	local team = Corps.definition(id)
	if not team then
		return nil
	end
	for index, symbol in Progression.MarkSymbols do
		if symbol.icon == team.icon then
			return { symbol = index, bg = 1, color = team.colorIndex, image = team.image }
		end
	end
	return nil
end
function Corps.missing(humans: number): number
	return math.clamp(Config.Match.SoldierTeamSize - humans, 0, Config.Match.SoldierTeamSize)
end
-- 初回の予約にも両兵団を用意する。受け入れギルドはA→Bの順に置き換える。
function Corps.seed(flags: { [string]: number }, open: { [string]: boolean }?): { [string]: number }
	local result = table.clone(flags)
	local accepted = 0
	for id in flags do
		if id ~= "CASTLE_GUARD" and not Corps.definition(id) and (not open or open[id] ~= false) and id:sub(1, 4) ~= "tmp_" then
			accepted += 1
		end
	end
	for index, id in Corps.Order do
		if index > accepted and result[id] == nil then
			result[id] = 0
		end
	end
	return result
end
return Corps
