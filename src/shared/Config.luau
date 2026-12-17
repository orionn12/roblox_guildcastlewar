--!strict
-- ゲーム全体の数値設定。設計書「10. テストで決める数値」の初期値。
-- ここは Roblox の API を使わない（Lune のテストからも読むため）。

local Config = {}
Config.OperationsNotice = { ja = "", en = "" } -- Empty hides the operator notice beneath the lobby guide.
-- #357：見た目だけの調整。戦闘・技・報酬の値とは分離する。
Config.Presentation = {
	SkillIcon = { DiskScale = 1, ArtScale = 1.06, FieldOfView = 24 },
	BattleUi = { QuickChatGap = 140 },
	LobbyMenu = { TouchMaxSide = 56, TouchControlReserve = 160 },
	ChatRow = { MaxWidth = 420 },
	Fountain = { Transparency = 0.56, Reflectance = 0.12, FlowSpeed = 0.32, UpdateInterval = 0.1 },
	Gauge = { SoftLightSize = 28, FullSoftLightSize = 48, SoftTransparency = 0.65, FullSoftTransparency = 0.4 },
}
-- New IDs default to test. Mark items[id] / jobs[id] public after operator testing.
Config.ContentRelease = { items = {} :: { [string]: string }, jobs = {} :: { [string]: string } }

-- プレイス（公開後に実際の PlaceId を入れる。0 のままだと Studio 単独テスト扱い）
-- 強化鯖（V2）：今は本鯖のID（検査の前提のため）。V2の体験は中身のない仮のプレースで先に作り、
-- そのIDをここへ入れてからこの版を公開する。本鯖のIDのままV2へ公開しない（公開前に必ず照合する。9章）。
Config.LobbyPlaceId = 121335238701774
Config.BattlePlaceId = 102033014751775

-- #146：無料と同じ抽選を1回直接引く。販売価格10 Robux。通貨は付与しない。
-- 0は未登録。別の有料抽選・限定商品・大口ゴールドパックは設けない。
Config.PaidGachaEnabled = false -- β期間だけ停止。本公開時にtrueへ戻す。無料抽選・購入済みレシートは維持。

Config.Products = {
	-- 強化鯖（V2）：有料ガチャは止めている（上のPaidGachaEnabled）ので購入画面は出ない。本鯖の有料ガチャを再開する前に、
	-- V2ではここを0にする（9章）。今0にすると本鯖のレシート処理の検査が通らないため、本鯖の値のまま。
	GachaOnce = { productId = 3718119482, robux = 10, draws = 1 },
	GachaEleven = { productId = 3722244880, robux = 100, draws = 11 },
}

Config.Server = {
	MaxPlayers = 50,
	NewTeamJoinLimit = 40, -- 自動割り振りは40人で停止。既存ギルド/友達は50人まで。
}

Config.Match = {
	BotSight = 45,
	BotRoomSight = 80,
	BotPatrolReach = 4,
	BotRepathSeconds = 2,
	BotStuckSeconds = 2,
	BotAgentRadius = 2,
	BotGroundOffset = 3, -- Root target above a walkable floor, including stairs and plateaus.
	BotMoveLookahead = 16,
	BotNavigationStep = 4,
	BotNavigationNodes = 1200,
	BotIdleSeconds = 6, -- 11/30（#450）：行き先が遠いのにこの秒数ほぼ動けなければ、少しずれて出直す（棒立ち防止）
	BotHelpRange = 70, -- 11/30（#451）：戦っている味方を助けに行く距離
	BotHelpSeconds = 4, -- 攻撃した・された時刻からこの秒数は「戦っている」とみなす
	BotDefendCells = 2, -- 守る兵士が集まり・助けに行く範囲（象徴の部屋からのマス数）
	BotGroupRadius = 12, -- 先頭からこれより離れたら近くへ戻る
	BotSpreadMin = 5, -- 11/30（#452）：守るとき先頭のまわりで動く範囲（スタッド）
	BotSpreadMax = 11,
	BotSpacing = 5, -- 守るとき近くの味方とあける間
	DefenderStrength = 0.7, -- 11/28ユーザー（#441）：8割から7割へ戻す。所属を問わず兵士の強さは7割
	SoldierTeamSize = 5,
	TestDefenderStrength = 1,
	DefenderRespawnSeconds = 15,
	DefenderRespawnPenalty = 3,
	DefenderMaxRespawnSeconds = 30,
	NoCombatDisbandSeconds = 180, -- 旧設定の互換用。無戦闘で解散する処理は廃止。
	NoCombatWarnBeforeSeconds = 30, -- 旧設定の互換用。解散予告は行わない。
	DurationSeconds = 20 * 60,
	ArrivalWaitSeconds = 30, -- 戦場で全員の到着を待つ上限
	CountdownSeconds = 10, -- 到着後の出撃カウントダウン
	ResultSeconds = 4, -- 結果表示からロビーへ戻るまで
	ResultBoardRows = 50, -- 結果画面の全員の成績表に載せる最大人数
	RespawnSeconds = 5, -- 基本復活時間（設計書 11.1b G-10）
	RespawnPenalty = 3, -- 倒されるたびに追加される秒数
	MaxRespawnSeconds = 15, -- 復活時間の上限
	RespawnSurvivalWindow = 60, -- 生存による短縮の秒数単位
	RespawnReduction = 3, -- 生存単位ごとに短縮される秒数
	MinFlags = 1,
	MinTotalPlayers = 1,
	LobbyCountdownSeconds = 0, -- 出撃要求から直ちに割り当てる（会社 Q-9）。募集の秒読みなし
	JoinCutoffSeconds = 5 * 60, -- 残りがこれ以下で新規の自動割り振りを締め切る。
	HoldToWinSeconds = 0, -- 11/10：制圧による早期終了は廃止。時間切れのみ。
	AbsenceRulesInTest = false, -- 旧設定の互換用。残り1陣営での即勝利は廃止。
	RoomSecondsInTest = 20, -- 練習試合で雑談ルームを見せる時間
	MaxPerTeam = 20, -- ギルド・同盟全体の1試合定員
	MaxPerTemporaryTeam = 20,
}

-- 象徴（設計書 4.5）
--  ・硬さは固定値。攻城向きの専門職（砲術師）が 1 人で約 90 秒、10 人で約 15 秒で割れる程度
--  ・人数が増えるほど 1 人あたりの効きを弱める：同時に殴っている人数 n のとき、1 撃の効きは n^CrowdExponent 倍
--    （n 人の合計は n^(1+CrowdExponent) 倍 → 10 人で 6 倍の速さ = 90 秒 / 6 = 15 秒）
--  ・自然回復なし。壊されたらその場で全回復して新しい城主のもの（復活直後 15 秒は無敵）
--  ・MaxHp は tests/run.luau が「専門職 1 人で 90 秒前後」になっているかを確かめる
Config.Symbol = {
	MaxHp = 3550, -- 2026-10-20 会社：割れやすく（4735の約4分の3）
	InvulnerableSeconds = 15,
	CrowdExponent = -0.222,
	CrowdWindowSeconds = 5, -- この秒数以内に殴った人を「同時に殴っている」と数える
	-- 2026-10-28 会社 #350：城主以外のキャラが象徴のまわりにいると、人数に関係なく一定の速さで削れる
	-- （1人で相手をしながらでも割れるように。3550 ÷ 20 ≒ 3分。大人数なら攻撃したほうが早い）【仮調整】
	-- #351：削りは距離ではなく象徴室の床範囲で判定。
	SiegePerSecond = 20,
}

Config.Score = {
	PerHoldSecond = 1,
	Capture = 100,
	Kill = 5,
}

-- 固定カメラ。16:9を基準に同じ範囲を表示する【仮決定】。
-- 2026-10-22 会社：スマホで頭上の札が巨大でキャラが極小だった。スマホに合わせてキャラへ近づき、
-- 札とキャラの背丈がほぼ同じ大きさに見える距離にする（旧 高さ62・後ろ36＝距離72 → 距離18）
-- 2026-10-22 会社（2回目）：近すぎて戦いを楽しめない。札を半分（44×30）にし、距離を倍の36へ戻してつり合いをとる
-- 2026-10-22 会社（3回目）：まだ近く戦場を把握できない。見える範囲を大きく広げ（距離60。36の約2.8倍の広さ）、
-- キャラが小さくなりすぎないよう元の72よりは少し近くする。札はスマホのときだけ小さくする（GuildTags）
-- 2026-10-22 会社（4回目）：まだ周りが見えない。元の72寄りまで引く（距離66）。札はスマホ・PC・Xbox で別の大きさ
-- 2026-10-22 会社（5回目）：札は完璧。スマホでキャラが小さすぎるので少し近づける（距離60。全端末で同じ）
-- 2026-10-22 会社（6回目）：スマホでまだかなり小さい。もっと近づける（距離48。36は近すぎた）
Config.Camera = { Height = 41.6, Back = 24, FieldOfView = 50, Aspect = 16 / 9 }

Config.Character = {
	BaseHp = 300, -- 11/20 ユーザー決定：200→300（1回で倒されにくくする）
	BaseWalkSpeed = 18,
	CastSpeedMultiplier = 0.15, -- 10/07会社決定：通常の1〜2割。中間値を仮決定。
}

Config.Combat = {
	HitStopSeconds = 0.12, -- 被弾時の短い停止（2026-10-20 会社：ヒットストップをはっきり。0.06→0.12）【仮調整】
	AttackerHitStopSeconds = 0.07, -- 当てた側の動きも一瞬止める（見た目だけ。移動は止めない）【仮調整】
	GlobalCooldown = 0.75, -- どの技のあとも、次の技まで最低これだけ空ける
	CooldownMultiplier = 2,
	MinimumCooldown = 2,
	StaffMinimumCast = 0.8,
	GreatstaffMinimumCast = 4,
	GreatstaffMinimumCooldown = 20,
	Meteor = { Count = 6, Duration = 4, FallSeconds = 0.45, ImpactRadius = 4, Damage = 220, CastTime = 8, Cooldown = 60 },
	ShortCooldowns = {
		sword_slash = 2.5,
		fist_jab = 1.5,
		dagger_stab = 2,
		bow_quick = 2.5,
		staff_fireball = 3,
		staff_ice = 3.5,
		staff_purify = 3,
		staff_heal = 3.5,
	},
	AimAssistAngleDegrees = 30,
	RangedAimAssistAngleDegrees = 45, -- 2026-10-20 会社：遠距離の技（弾）は照準の補助を強めて当たりやすく【仮調整】
	ProjectileHitBonus = 0.8, -- 2026-10-20 会社：弾の当たり判定を少し太く（スタッド）【仮調整】
	AimAssistRange = 60,
	GroundSnapRadius = 7,
	StatusReapplyCooldown = 0,
	MaxBarricadesPerPlayer = 3,
	MaxTrapsPerPlayer = 3,
	RegenOutOfCombatSeconds = 4,
}

Config.Map = {
	Width = 9,
	Height = 12,
	CellSize = 40,
	WallHeight = 10,
	GateWidth = 8,
	StartDepth = 48,
	PlazaDepth = 0, -- 復活は象徴の横。北の旧復活部屋は撤去。
	MaxAttempts = 50,
	ExtraOpeningRatio = 0.18,
	MinRoutes = 2,
	MinDistance = 11,
	MaxDistance = 22,
	MinGates = 3,
	MinHighGrounds = 2,
	MinBranches = 3,
}

Config.Communication = {
	PinCooldownSeconds = 3,
	PinLifetimeSeconds = 12,
	-- 定型文チャット（設計書 11.8 U-7 の仮決定）。味方にだけ届く。文言は Strings の quick.<名前>
	QuickPhrases = { "gather", "attack", "defend", "retreat", "help", "thanks", "nice", "sorry" },
	QuickChatCooldownSeconds = 2,
	QuickBubbleSeconds = 3,
	-- 大広間のボイスの聞こえ方（11/6 ユーザー指示「範囲が狭い」）。キー＝話す人との距離（スタッド）、値＝音量（0〜1）。
	-- Robloxの標準のままだと6スタッドではっきり・30スタッドでかすか・120スタッドで聞こえなかった（11/4 実測）。
	-- 大広間（幅約126・奥行き約450）で、近くのまとまり（約30スタッド）は同じ大きさ、広間の幅くらい（約130）で聞こえなくなる。
	HallVoiceAttenuation = { [0] = 1, [30] = 1, [60] = 0.7, [90] = 0.4, [115] = 0.15, [130] = 0 } :: { [number]: number },
	-- 吹き出し（11/8 実機）：カメラからこの距離までは文字を出し、それより遠いと「…」に縮める・消す。
	-- カメラは自分から約48（Config.Camera）。画面の端（自分から65）の人でもカメラから約100なので、それまで文字を出す。
	BubbleMinimizeDistance = 100,
	BubbleMaxDistance = 110,
	-- 11/13 実機A/B：吹き出しが頭上の旗（戦場）・名前（ロビー）に重なって文字が隠れた。その上に出す（スタッド）
	BubbleVerticalOffset = 3.5,
}

-- 募集スキル（設計書 4.12）
--  ・効果 3 分。使った人ごとのクールタイム 3 分
--  ・ギルドごとの募集クールタイム 3 分（その間に別の人が使っても効果は出ない＝重ねがけ不可）
--  ・募集クールタイムが明けたとき、別の人の効果時間が残っていれば再び発動
Config.Recruit = {
	DurationSeconds = 180,
	CooldownSeconds = 180,
	GuildCooldownSeconds = 180,
	RequiredJob = "bannerman",
}

Config.Lobby = {
	EntranceCount = 1,
	StudioBattlePreview = true, -- Studioでもロビーから実際の戦場へ移行する
	FlagTtlSeconds = 90,
	PollSeconds = 3,
	GuildRoomRecheckSeconds = 10, -- ギルドルームでギルドを読めなかったとき、追い出さずに確かめ直すまでの秒数
}

Config.Gacha = {
	PullCost = 100, -- 1 回あたりのお金
	DuplicatePoints = 10,
	ExchangeGachaItemCost = 300,
	ExchangeSpecialItemCost = 150,
	ExchangeSpecialJobCost = 300, -- 2026-10-14会社決定：追加職300ポイント
	ExchangeHealerCost = 50, -- 10/28：ヒーラーは特殊職として解放。
	StarterGold = 1500, -- 最初に配るお金（15 回分。2026-10-22 会社）
}

-- 試合中の行動で入るお金（設計書 6）。行動しなければ入らない＝放置対策を兼ねる。量は【仮決定】
--  Per* は「この量ごとに 1 ゴールド」。移動は少なめで、1 試合あたりの上限も別にある
-- 日替わり/週替わり（会社Q-35の委任。初期値【仮決定】）。
local quests: {
	ActiveSeconds: number,
	Definitions: { { id: string, key: string, period: "daily" | "weekly", metric: "matches" | "contribution", target: number, reward: number } },
} =
	{
		ActiveSeconds = 30,
		Definitions = {
			{ id = "daily_match", key = "quest.dailyMatch", period = "daily", metric = "matches", target = 1, reward = 100 },
			{ id = "daily_contribution", key = "quest.dailyContribution", period = "daily", metric = "contribution", target = 100, reward = 100 },
			{ id = "daily_matches", key = "quest.dailyMatches", period = "daily", metric = "matches", target = 3, reward = 100 },
			{ id = "weekly_matches", key = "quest.weeklyMatches", period = "weekly", metric = "matches", target = 5, reward = 300 },
			{ id = "weekly_contribution", key = "quest.weeklyContribution", period = "weekly", metric = "contribution", target = 1000, reward = 300 },
			{ id = "weekly_many_matches", key = "quest.weeklyManyMatches", period = "weekly", metric = "matches", target = 15, reward = 300 },
		},
	}
Config.Quests = quests

Config.Money = {
	PullGold = 100, -- ガチャ1回分のお金（設計書 6）
	ActiveScoreThreshold = 40, -- 活躍の最低ライン（これ未満は上位でも活躍にしない。設計書 6【仮決定】）
	ActiveTopRatio = 0.3, -- 活躍＝その試合に出た全員のうち貢献度の上位 3 割（最低 1 人。設計書 6【仮決定】）
	ActiveMovementThreshold = 20, -- 動いたと判定する移動距離（スタッド）
	ActivityGraceSeconds = 15, -- 行動後の短い待機も行動時間に含める（仮決定）。開始前・放置は含めない。
	-- 倒れる直前まで行動していた人の復活待ちは行動時間に含める（戦った結果なので。2026-10-03 Claude 仮決定）
	MatchCap = math.huge, -- 10/28：上限撤廃。旧参照との互換用、計算では使用しない。
	DailyBattleRate = 0.2, -- 毎日の初出撃は 2 割増し（設計書 6・P-1）
	DailyWinRate = 0.2, -- 毎日の初勝利は 2 割増し（設計書 6・P-1）
	PremiumRate = 1.2, -- 会社Q-33。Premium会員のお金のみ。
	GuildRate = 1, -- 11/10：所属による倍率差はなくす。
	OccupationGoldPerSecond = 0.1, -- 個人の行動時間と重なる制圧1分につき6。20分で最大120、会員/日替わりは別。
}

-- 運営のチャットコマンド（/resetmark など）を使える人の UserId。会社が決めて入れる（空なら Studio の中だけで使える）
-- サーバー内の直近の制限記録。保持人数/事象の上限【仮決定】。
Config.GuardLog = { MaxUsers = 200, MaxEvents = 20 }

Config.AdminUserIds = { 9704392268, 3844597244, 3898935579 } :: { number }
-- 12/4ユーザー：管理者3名はすべての管理者機能を共有する（テスト用アカウントの箱も3名とも使える）。
function Config.isAdmin(userId: number): boolean
	return table.find(Config.AdminUserIds, userId) ~= nil
end
Config.Operations = { ProfileIssueDailyLimit = 200, ProfileIssueRetrySeconds = 60 }

Config.Guild = {
	NameMin = 3,
	NameMax = 20,
	RenameCooldownDays = 7, -- 改名できる間隔（設計書 11.5 D-3 の仮決定）
	NoticeMax = 100, -- ギルドのお知らせの最大文字数（設計書 11.5 D-5 の仮決定）
	-- 試合結果の順番待ちの見張り（14.2 #39）：残りがこれ以上、または一番古いものがこの秒数以上なら警告（10 分に 1 回まで）
	ResultQueueWarnCount = 20,
	ResultQueueWarnAgeSeconds = 3600,
	WeekOffsetHours = 9, -- 週間ランキングの区切り：月曜 0 時（日本時間）。設計書 11.5 D-6 の仮決定
	MasterInactivityDays = 30, -- マスター不在でサブマスター昇格できる日数（設計書 11.1b D-1〜D-3）
	MarkSymbols = 120, -- 飾り付きの旧121〜240は選択から外す。保存済み番号の表示は互換維持。
	MarkBgs = 8, -- ギルドマーク背景パターンの数
	MarkColors = 10, -- ギルドマーク色パレットの数
	MaxGuildsPerPlayer = 3, -- 1人が所属できるギルドの上限（設計書 11.1b）
	BaseMemberCap = 50,
	MemberCapPerLevel = 0, -- 定員はレベルに依存しない（会社決定）
	MaxMemberCap = 50,
	MaxLevel = 10,
	DailyBattleXp = 50, -- ギルドの初出撃ボーナスXP（設計書 16.7 C-19）
	DailyWinXp = 50, -- ギルドの初勝利ボーナスXP（設計書 16.7 C-19）
}

-- 2026-10-14ユーザー指示に基づく13.7の仮調整。採用内容は設計書へ記録。
Config.SystemTuning = {
	SmallBonus = 0.06,
	BackstabBonus = 0.10,
	EscapeSpeed = 0.08,
	CastResist = 0.10,
	Poise = 0.10,
	SkillWindow = 2,
	RegenSeconds = 3,
	RegenPerSecond = 2,
	BuffExtension = 1,
	PoisonDamage = 4,
	PoisonSeconds = 6,
	PoisonCloudSeconds = 4,
	StealthSeconds = 6,
	StealthNearDistance = 12,
	RevealSeconds = 6,
	RevealRadius = 45,
	RevealCreditFactor = 0.02,
	RevealCreditCap = 2,
	RevealCreditWindow = 10,
	ComboHits = 3,
	ComboInterval = 0.12,
}
Config.SystemSkills = {
	dagger_combo = { damage = 20, cooldown = 5, castTime = 0, range = 6, angle = 90 },
	stealth_poison = { damage = 0, cooldown = 12, castTime = 0.5, range = 20, radius = 8 },
	stealth_bind = { damage = 20, cooldown = 8, castTime = 0, range = 24, speed = 65 },
	stealth_hide = { damage = 0, cooldown = 16, castTime = 0, range = 0 },
	stealth_reveal = { damage = 0, cooldown = 18, castTime = 0, range = 0 },
	trap_thorn = { damage = 45, cooldown = 10, castTime = 0, range = 20, radius = 4, duration = 20, placeHp = 50 },
	scripture_bless = { damage = 0, cooldown = 12, castTime = 0.8, range = 0, radius = 10, duration = 5, buffDamage = 0.08 },
	scripture_bolt = { damage = 30, cooldown = 4, castTime = 0.5, range = 24, speed = 70 },
	scripture_guard = { damage = 0, cooldown = 14, castTime = 1, range = 0, radius = 10, duration = 5, guard = 0.10 },
}

Config.CompanyCombat = {
	Power = { none = 0, tiny = 4, minimum = 10, low = 20, upperLow = 30, medium = 45, upperMedium = 65, large = 90, huge = 120 },
	Cast = { none = 0, fastest = 0.25, low = 0.8, upperLow = 1.2, medium = 2, large = 4, huge = 6, longest = 8 },
	Cooldown = { shortest = 3, low = 6, medium = 12, large = 24, huge = 45 },
	Range = 45,
	MediumRadius = 10,
	LargeRadius = 18,
	ProjectileSpeed = 70,
	WindRange = 14, -- 2026-10-20 会社：ウィンドランスの射程を伸ばす（9→14）【仮調整】
	WindAngle = 100,
	WindPush = 45,
	ChargeSlow = 4,
	ChargeFast = 1,
	MeteorDuration = 4,
	MeteorFall = 0.65,
	MeteorHitInterval = 0.12,
	BurnChance = 0.3,
	BurnSeconds = 30,
	BurnInterval = 3,
	DotFraction = 0.01,
	PoisonInterval = 10,
	FreezeChance = 0.5,
	FreezeSeconds = 5,
	FrozenWindBonus = 0.2,
	QuakeInterval = 0.5,
	QuakePulses = 10,
	QuakeRootSeconds = 3,
	QuakeOuterRoot = 0.2,
	QuakeInnerRoot = 0.4,
	QuakeStun = 0.1,
	ExecuteChance = 0.3,
	ThunderTargets = 3,
	ThunderTicks = 10,
	ThunderInterval = 0.06, -- 2026-10-20 会社：10連打をとても速く（1秒ごと→0.06秒ごと）
	HealTicks = 10,
	HealInterval = 1,
	-- 2026-10-21 会社：回復技の基礎回復量（ヒーリング80・クイックヒール30・サンクチュアリ1秒ごと6・ソウルリンク1秒ごと5）
	Heal = { healing = 80, quick = 30, sanctuary = 6, link = 5 },
	LinkSeconds = 30, -- 2026-10-21 会社：ソウルリンクは30秒・クールタイム15秒・線は2本まで
	LinkCooldown = 15,
	LinkMax = 2,
	LinkRange = 60,
	PurifyRadius = 18, -- 2026-10-21 会社：祝福の範囲を広げる（中10→大18）
	WaterPower = 70, -- 2026-10-21 会社：ウォーターキャノンの威力70
	SanctuaryRange = 16,
	BarrierSeconds = 3,
	BlessSeconds = 180,
	BlessBonus = 0.2,
	GuardSeconds = 30,
	PhysicalGuard = 0.3,
	FastCast = 0.6,
	LightSeconds = 5,
	DoubleCast = 0.2,
	SourceSeconds = 120,
	ShieldCooldown = 60, -- 2026-10-20 会社：1分に1回・1回だけ無効
	ShieldSeconds = 3,
	MagicGrace = 0.02,
	RapidCast = 0.3,
	Concentration = 0.2,
	ConcentrationThreshold = 0.3,
	CastRegenInterval = 0.5,
	CastRegen = 0.01,
	FrenzySpeed = 0.2,
	AlmsSeconds = 60,
	LowHp = 0.3,
	MonkReduction = 0.2,
	MonkRegenSeconds = 10,
	CrisisCooldown = 30,
	CrisisWindow = 0.5,
	CrisisAllies = 3,
	InterruptedHeal = 0.05,
	BuffGrace = 0.02,
	BuffGift = 0.02,
	PhysicalLinkCooldown = 30,
	SelfHp = 0.2,
	SelfElementReduction = 0.2,
	SelfStatusResist = 0.1,
}

Config.ProfileMessageMaxLength = 50

Config.MigrationBackupRetentionSeconds = 30 * 24 * 60 * 60 -- 移行前の写しは30日間保持。

return Config
