--!strict
-- 試合の開始条件と途中参加のルール（設計書 4.11）。

local Config = require("./Config")
local AutoMatch = require("./AutoMatch")

export type FlagInfo = {
	guildId: string,
	players: number,
	boost: number?, -- 募集効果の重ねがけ数
	createdAt: number?,
}

local MatchRules = {}

-- 開始条件：フラッグ 2 本以上、合計 4 人以上
function MatchRules.canStart(flags: { FlagInfo }): boolean
	local count, total = 0, 0
	for _, f in flags do
		if f.players > 0 then
			count += 1
			total += f.players
		end
	end
	return count >= Config.Match.MinFlags and total >= Config.Match.MinTotalPlayers
end

-- 1 試合に入れる部屋を選ぶ（古い順。サーバーの人数の上限まで。部屋の数の上限はない：設計書 11.1b）
function MatchRules.selectFlags(flags: { FlagInfo }): { FlagInfo }
	local sorted = table.clone(flags)
	table.sort(sorted, function(a, b)
		local ta, tb = a.createdAt or 0, b.createdAt or 0
		if ta ~= tb then
			return ta < tb
		end
		return a.guildId < b.guildId
	end)
	local selected = {}
	local total = 0
	for _, f in sorted do
		if f.players > 0 and total + f.players <= Config.Server.NewTeamJoinLimit then
			table.insert(selected, f)
			total += f.players
		end
	end
	return selected
end

export type BattleInfo = AutoMatch.Battle

-- 途中参加できるか。guildId が nil なら傭兵（ギルド外を受け入れているフラッグのうち、最少人数のフラッグに入る）
-- 戻り値：参加できるか、入るフラッグ（新しいフラッグとして入るときは guildId そのもの）、理由（翻訳表のキー）
function MatchRules.canJoin(battle: BattleInfo, guildId: string?): (boolean, string?, string?)
	if battle.remainingSeconds <= 0 or (battle.remainingSeconds <= Config.Match.JoinCutoffSeconds and (guildId == nil or battle.flags[guildId] == nil)) then
		return false, nil, "join.cutoff"
	end
	if battle.totalPlayers >= Config.Server.MaxPlayers then
		return false, nil, "join.full"
	end
	if guildId == nil then
		local choice, why = AutoMatch.choose(battle, nil)
		return choice ~= nil, if choice then choice.guildId else nil, why
	end
	local mine = battle.flags[guildId]
	if mine == nil then
		if battle.autoClosed then
			return false, nil, "join.cutoff"
		end
		if battle.totalPlayers >= Config.Server.NewTeamJoinLimit then
			return false, nil, "join.newTeamClosed"
		end
		return true, guildId, nil
	end
	local cap = MatchRules.maxPerFlag(guildId)
	if mine >= cap then
		return false, nil, "join.flagFull"
	end
	return true, guildId, nil
end

-- 臨時陣営はA/Bの2つ（設計書4.8）。
MatchRules.TempLetters = { "A", "B" }
function MatchRules.tempTeamId(letter: string): string
	return "tmp_" .. letter
end
function MatchRules.tempLetterOf(teamId: string): string?
	local letter = string.match(teamId, "^tmp_([AB])$")
	return letter
end

-- 旧サーバー発行券の互換用。公開Remoteから参加先を指定する経路は廃止。
function MatchRules.canJoinAs(battle: BattleInfo, target: string): (boolean, string?)
	if battle.remainingSeconds < Config.Match.JoinCutoffSeconds then
		return false, "join.cutoff"
	end
	if battle.totalPlayers >= Config.Server.MaxPlayers then
		return false, "join.full"
	end
	local n = battle.flags[target]
	local temp = MatchRules.tempLetterOf(target) ~= nil
	if n ~= nil then
		local open = temp or battle.open == nil or battle.open[target] ~= false
		if not open then
			return false, "join.membersOnly"
		end
		if n >= MatchRules.maxPerFlag(target) then
			return false, "join.flagFull"
		end
		return true, nil
	end
	if not temp then
		return false, "join.noFlag"
	end
	-- Both corps are created at match setup. A missing ID was replaced by a
	-- guild; a delayed legacy ticket must not resurrect it.
	return false, "join.noFlag"
end

-- 臨時チームIDは tmp_ 接頭辞で識別。通常ギルド・同盟は20人、臨時は10人。
function MatchRules.maxPerFlag(guildId: string?): number
	if guildId and string.sub(guildId, 1, 4) == "tmp_" then
		return Config.Match.MaxPerTemporaryTeam
	end
	return Config.Match.MaxPerTeam
end

-- 象徴への 1 撃の効き（設計書 4.5）。同時に殴っている人数 n が多いほど 1 人あたりは効きにくい
function MatchRules.symbolCrowdFactor(n: number): number
	return math.max(1, n) ^ Config.Symbol.CrowdExponent
end

-- 掲示板の並び順（設計書 16.8 C-24）：募集効果 → 人数（多い順） → 古い順 → ギルドID順（安定化）
function MatchRules.boardOrder(a: FlagInfo, b: FlagInfo): boolean
	local ba, bb = a.boost or 0, b.boost or 0
	if ba ~= bb then
		return ba > bb
	end
	if a.players ~= b.players then
		return a.players > b.players
	end
	local ca, cb = a.createdAt or 0, b.createdAt or 0
	if ca ~= cb then
		return ca < cb
	end
	return a.guildId < b.guildId
end

-- 12/2（#459）：再構築の演出で使う色。空き城は元の水色、城主がいれば城主の色を混ぜる（結晶そのものは固定色・#118）
-- （このモジュールはRobloxの外の検査でも読むので、Color3 は呼ばれたときに作る）
function MatchRules.keepheartBase(): Color3
	return Color3.fromRGB(70, 205, 235)
end
function MatchRules.keepheartColor(ownerColor: Color3?): Color3
	local base = MatchRules.keepheartBase()
	if typeof(ownerColor) ~= "Color3" then
		return base
	end
	return base:Lerp(ownerColor, 0.55)
end

return MatchRules
