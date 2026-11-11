--!strict
-- ギルドレベル（設計書 4.7）と試合の報酬（設計書 6）。

local Config = require("./Config")

local Progression = {}

function Progression.hasRobloxPlus(player: Player): boolean
	local ok, subscribed = pcall(function()
		return (player :: any).HasRobloxSubscription
	end)
	return ok and subscribed == true
end

function Progression.hasRewardMembership(player: Player): boolean
	return Progression.hasRobloxPlus(player) or player.MembershipType == Enum.MembershipType.Premium
end

-- レベル n → n+1 に必要な貢献度
function Progression.xpToNext(level: number): number
	return math.floor(500 * level ^ 1.5)
end

-- 累計の貢献度からレベルと、次のレベルまでの進み具合を出す
function Progression.levelFromXp(totalXp: number): (number, number, number)
	local level = 1
	local rest = totalXp
	while level < Config.Guild.MaxLevel do
		local need = Progression.xpToNext(level)
		if rest < need then
			return level, rest, need
		end
		rest -= need
		level += 1
	end
	return level, 0, 0
end

function Progression.memberCap(level: number): number
	local g = Config.Guild
	return math.min(g.BaseMemberCap + (level - 1) * g.MemberCapPerLevel, g.MaxMemberCap)
end

-- ギルドの色（強さには関係しない）。ギルドレベルは撤去したので、すべて最初から選べる（設計書 4.7・#107）
Progression.FlagColors = {
	{ level = 1, name = "赤", rgb = { 200, 60, 60 } },
	{ level = 1, name = "青", rgb = { 60, 110, 210 } },
	{ level = 1, name = "緑", rgb = { 60, 170, 90 } },
	{ level = 1, name = "黄", rgb = { 225, 190, 50 } },
	{ level = 1, name = "紫", rgb = { 150, 80, 200 } },
	{ level = 1, name = "橙", rgb = { 235, 130, 40 } },
	{ level = 1, name = "水", rgb = { 70, 200, 220 } },
	{ level = 1, name = "桃", rgb = { 235, 120, 180 } },
	{ level = 1, name = "白", rgb = { 235, 235, 235 } },
	{ level = 1, name = "黒金", rgb = { 40, 35, 30 } },
}

-- ギルドマークの図柄。ギルドレベルは撤去したので、すべて最初から選べる（設計書 4.7・#107）
Progression.MarkSymbols = {
	[1] = { level = 1, icon = "🛡️" },
	[2] = { level = 1, icon = "⚔️" },
	[3] = { level = 1, icon = "🦅" },
	[4] = { level = 1, icon = "⭐" },
	[5] = { level = 1, icon = "🔥" },
	[6] = { level = 1, icon = "🏰" },
	[7] = { level = 1, icon = "🐉" },
	[8] = { level = 1, icon = "👑" },
	[9] = { level = 1, icon = "🌙" },
	[10] = { level = 1, icon = "☀️" },
	[11] = { level = 1, icon = "✝️" },
	[12] = { level = 1, icon = "🦁" },
	[13] = { level = 1, icon = "🦄" },
	[14] = { level = 1, icon = "🕊️" },
	[15] = { level = 1, icon = "⚡" },
	[16] = { level = 1, icon = "🔱" },
}

-- 11/10：Robloxの文字にない新しい絵文字（🪶♜♞🦬🦫🦤🦭🪼🪸🪷）は実機A/Bで「□」になったため、表示できる絵文字に替えた
-- （マークは番号で保存しているので、保存データは変わらない。その番号を使っていたギルドは新しい絵に変わる）
for _, icon in
	{
		"🦊",
		"🐺",
		"🐻",
		"🐼",
		"🐯",
		"🐱",
		"🐶",
		"🐭",
		"🐹",
		"🐰",
		"🦌",
		"🐎",
		"🐏",
		"🐗",
		"🦔",
		"🐢",
		"🐍",
		"🦎",
		"🐙",
		"🦑",
		"🦀",
		"🦂",
		"🐝",
		"🦋",
		"🐞",
		"🦜",
		"🦚",
		"🦢",
		"🦩",
		"🐧",
		"🐬",
		"🦈",
		"🐟",
		"🐚",
		"🌲",
		"🌳",
		"🍁",
		"🍀",
		"🌻",
		"🌹",
		"🌷",
		"🌾",
		"🍄",
		"🌵",
		"🌊",
		"❄️",
		"🌴",
		"🌪️",
		"☄️",
		"🪐",
		"🏹",
		"🪓",
		"⚜️",
		"🗡️",
		"🐴",
		"♟",
		"♠️",
		"♥️",
		"♦️",
		"♣️",
		"⚓",
		"⚖️",
		"⌛",
		"🗝️",
		"🦉",
		"🦇",
		"🐲",
		"🦖",
		"🦕",
		"🐅",
		"🐆",
		"🐘",
		"🦏",
		"🦛",
		"🦒",
		"🐪",
		"🐫",
		"🦘",
		"🦓",
		"🦍",
		"🦦",
		"🦥",
		"🦨",
		"🐓",
		"🦃",
		"🐸",
		"🐨",
		"🐳",
		"🐋",
		"🐠",
		"🐡",
		"🐊",
		"🌼",
		"🐵",
		"🌺",
		"🌸",
		"💠",
		"🔶",
		"🔷",
		"🔺",
		"🔻",
		"🔔",
		"🧭",
		"⚙️",
	}
do
	table.insert(Progression.MarkSymbols, { level = 1, icon = icon })
end

-- 旧121〜240の番号は保存したまま、同じ絵の飾りなしへ表示だけを読み替える。
local originalSymbols = #Progression.MarkSymbols
Progression.SelectableMarkSymbols = originalSymbols
for i = 1, originalSymbols do
	table.insert(Progression.MarkSymbols, { level = 1, icon = Progression.MarkSymbols[i].icon })
end
function Progression.canonicalSymbol(id: number): number
	return if id > originalSymbols and id <= originalSymbols * 2 then id - originalSymbols else id
end

function Progression.symbolUnlocked(symbolId: number, guildLevel: number): (boolean, number)
	if symbolId > Progression.SelectableMarkSymbols then
		return false, 1
	end
	local def = Progression.MarkSymbols[symbolId]
	if not def then
		return false, 1
	end
	return guildLevel >= def.level, def.level
end

Progression.Titles = {
	{ level = 1, title = "駆け出しの旗" },
	{ level = 3, title = "名の知れた旗" },
	{ level = 5, title = "城を知る旗" },
	{ level = 8, title = "歴戦の旗" },
	{ level = 10, title = "伝説の旗" },
}

function Progression.title(level: number): string
	local t = Progression.Titles[1].title
	for _, e in Progression.Titles do
		if level >= e.level then
			t = e.title
		end
	end
	return t
end

export type Contribution = {
	damage: number,
	structureDamage: number?,
	symbolDamage: number,
	kills: number,
	assists: number,
	support: number, -- 回復量・強化・設置物が受け止めたダメージなど
	damageTaken: number?, -- 前線で受け止めたダメージ（近接職・前衛タンクの貢献評価 C-37）
}

-- 個人の貢献度（ギルドの経験値にもなる）。参加時間は数えない（放置では増えない）
-- 設計書 16.7 C-37: 近接職（戦士・斥候）が前線で体を張って受けた被ダメージ、および象徴への攻撃を適正に評価
function Progression.contribution(c: Contribution): number
	return math.floor(c.damage / 10 + (c.structureDamage or 0) / 20 + c.symbolDamage / 3 + c.kills * 10 + c.assists * 5 + c.support / 10)
end

-- 試合中の行動（設計書 6：行動でお金が入る。11.1b M-2 決定）
export type Activity = {
	damageDealt: number, -- 敵・象徴・設置物に与えたダメージ
	ownerContributionScore: number?, -- earned while the team owns the castle; independent of final result
	contributionScore: number?, -- 成績と同じ貢献度。サーバーから渡し、活躍の最低ラインにも使う。
	damageTaken: number,
	support: number,
	moved: number, -- 歩いた距離（スタッド）
	kills: number,
	assists: number,
	captures: number,
	won: boolean?, -- 勝利したか
	active: boolean?, -- 活躍したか（試合内の順位で呼び出し側が決める。nil なら最低ラインだけで判定）
	playedSeconds: number?, -- 参加時間（秒）
	activeSeconds: number?, -- 実際に行動した時間（サーバー側で計測）
	matchDurationSeconds: number?, -- 試合の規定時間（秒）
	dailyBattle: boolean?, -- 毎日の初出撃（2 割増し。設計書 6・P-1）
	dailyWin: boolean?, -- 毎日の初勝利（2 割増し。設計書 6・P-1）
	occupationSeconds: number?, -- 行動時間と重なる城主の保持時間。
	guild: boolean?, -- ギルドとして出撃した（互換用。所属による倍率差はない。設計書 6・#105）
	premium: boolean?, -- Roblox側の会員情報からサーバーだけが設定
	fullTime: boolean?, -- 互換用。10分制圧の補正は廃止（設計書 6・#105）
}

export type MoneyLine = { key: string, amount: number }

-- 行動からお金を計算する（設計書 11.1b M-2 決定：0〜3回分。ガチャ1回＝100ゴールド）。
--  ・まったく動かなかった（放置）：0
--  ・普通に戦った：1 回分（100）
--  ・ownerContributionScoreあり：通常/活躍の時間配分＋城主中の貢献、基本上限300。
--  ・なし：旧計算の互換用（通常100、勝利/活躍各100）。実際の対戦は新計算を渡す。
--  行動した時間に応じるので早く終わると少ない（時間比率で配分）。
--  毎日の初出撃・初勝利ボーナス（C-19）は時間減額なしで加算。
function Progression.money(a: Activity): (number, { MoneyLine })
	local M = Config.Money
	local lines: { MoneyLine } = {}

	-- 放置判定（まったく動かず、戦闘行動もなし）
	local hasMoved = a.moved >= M.ActiveMovementThreshold
	local hasCombatAction = a.damageDealt > 0 or a.support > 0 or a.kills > 0 or a.assists > 0 or a.captures > 0
	if not hasMoved and not hasCombatAction then
		return 0, lines
	end

	-- 活躍判定（スコアが閾値以上）【仮決定】
	local score = a.contributionScore
		or Progression.contribution({
			damage = a.damageDealt,
			symbolDamage = 0,
			kills = a.kills,
			assists = a.assists,
			support = a.support,
			damageTaken = a.damageTaken,
		})
	local earnedMode = a.ownerContributionScore ~= nil
	local active = score >= M.ActiveScoreThreshold and (earnedMode or a.active ~= false)

	-- 基本のガチャ回数（0〜3回分）
	local basePulls = 1 -- 普通に戦った
	table.insert(lines, { key = "money.standard", amount = M.PullGold })

	if a.won and not earnedMode then
		table.insert(lines, { key = "money.win", amount = M.PullGold })
		basePulls += 1
	end
	if active then
		table.insert(lines, { key = "money.active", amount = M.PullGold })
		basePulls += 1
	end

	-- 時間によるスケーリング。10/28：1試合の金額上限は設けない。
	local matchDuration = a.matchDurationSeconds or Config.Match.DurationSeconds
	local played = math.min(matchDuration, a.activeSeconds or a.playedSeconds or matchDuration)
	local timeRatio = if matchDuration > 0 then math.clamp(played / matchDuration, 0, 1) else 0

	local raw = basePulls * M.PullGold * timeRatio
	local total = math.floor(raw)
	-- 時間補正と丸めを内訳にも反映し、表示の合計を受取額と一致させる。
	local allocated = 0
	for i, line in lines do
		local cumulative = math.floor(total * i / #lines)
		line.amount = cumulative - allocated
		allocated = cumulative
	end

	if earnedMode then
		local ownerBonus = math.floor(M.PullGold * math.clamp((a.ownerContributionScore or 0) / M.ActiveScoreThreshold, 0, 1))
		local extra = ownerBonus
		if extra > 0 then
			table.insert(lines, { key = "money.ownerContribution", amount = extra })
			total += extra
		end
	end
	local occupation = math.floor(math.max(0, a.occupationSeconds or 0) * M.OccupationGoldPerSecond)
	if occupation > 0 then
		table.insert(lines, { key = "money.occupation", amount = occupation })
		total += occupation
	end
	-- 所属による倍率は全員1倍。
	local base = total
	if a.guild and M.GuildRate > 1 then
		local extra = math.floor(base * (M.GuildRate - 1))
		if extra > 0 then
			table.insert(lines, { key = "money.guild", amount = extra })
			total += extra
		end
	end
	-- 毎日の初出撃・初勝利はそれぞれ 2 割増し（ギルドの倍率をかけた額に対して）
	local beforeDaily = total
	if a.dailyBattle and M.DailyBattleRate > 0 then
		local extra = math.floor(beforeDaily * M.DailyBattleRate)
		table.insert(lines, { key = "money.dailyBattle", amount = extra })
		total += extra
	end
	if a.dailyWin and not earnedMode and M.DailyWinRate > 0 then
		local extra = math.floor(beforeDaily * M.DailyWinRate)
		table.insert(lines, { key = "money.dailyWin", amount = extra })
		total += extra
	end

	if a.premium and M.PremiumRate > 1 then
		local extra = math.floor(total * (M.PremiumRate - 1) + 1e-6)
		table.insert(lines, { key = "money.premium", amount = extra })
		total += extra
	end
	return total, lines
end

-- UTC の日付番号（1 日ごとの報酬の判定用）
-- 週の番号（週間ランキング。月曜 0 時に変わる。時差は Config.Guild.WeekOffsetHours）
function Progression.weekNumber(unixSeconds: number): number
	local day = (unixSeconds + Config.Guild.WeekOffsetHours * 3600) / 86400
	-- 1970-01-01 は木曜なので、3 日ずらして月曜始まりにする
	return math.floor((day + 3) / 7)
end

function Progression.dayNumber(unixSeconds: number): number
	return math.floor(unixSeconds / 86400)
end

return Progression
