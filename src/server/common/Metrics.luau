--!strict
-- 見るべき数字の記録（設計書 11.10 O-2 の仮決定）。Roblox の AnalyticsService に送る。
--  ・遊んだ人数・継続率・課金額は Roblox の標準の集計（Creator Hub の Analytics）で見る
--  ・ここでは、このゲーム固有の数字だけを送る：
--      新規の導線（ロビー到着 → 職業選び → 案内 → フラッグ参加 → 戦場到着 → 試合完了）
--      お金の出入り（試合の行動・実績・購入 → ガチャ）
--      試合（長さ・終わり方・人数）、フラッグの待ち時間、ガチャ回数
-- 送信に失敗してもゲームは止めない。テスト用に直近の記録を Metrics.recent に残す。

local AnalyticsService = game:GetService("AnalyticsService")
local Statistics = require(script.Parent.Statistics)

local Metrics = {}

export type Record = { kind: string, userId: number, name: string, value: number?, fields: { [string]: any }? }

local RECENT_LIMIT = 500
Metrics.recent = {} :: { Record }

-- 新規の導線の段階（数字は Roblox の onboarding funnel の step。一度きりの段階だけ）
Metrics.Onboarding = {
	EnterLobby = 1,
	ChooseClass = 2,
	FinishTutorial = 3,
	JoinFlag = 4,
	EnterBattle = 5,
	FinishBattle = 6,
}

local CURRENCY = "Gold"

local function remember(r: Record)
	table.insert(Metrics.recent, r)
	if #Metrics.recent > RECENT_LIMIT then
		table.remove(Metrics.recent, 1)
	end
end

local warnedSend = false
local function send(fn: () -> ...any)
	local ok, err = pcall(fn)
	if not ok and not warnedSend then
		-- Studio や未公開の体験では送れないことがある。数字のためにゲームは止めない
		-- （出来事のたびに警告を出すと出力が埋まるので、最初の 1 回だけ）
		warnedSend = true
		warn("[Metrics] 送信できませんでした（以後の失敗は表示しません）:", err)
	end
end

function Metrics.onboarding(player: Player, stepName: string)
	if workspace:GetAttribute("PrivateDebugOwner") ~= nil then
		return
	end
	local step = (Metrics.Onboarding :: any)[stepName]
	if not step then
		return
	end
	remember({ kind = "onboarding", userId = player.UserId, name = stepName, value = step })
	send(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, stepName)
	end)
end

-- 数字の出来事（試合の長さ、待ち時間、ガチャ回数など）
function Metrics.event(player: Player, name: string, value: number?, fields: { [string]: any }?)
	if workspace:GetAttribute("PrivateDebugOwner") ~= nil then
		return
	end
	Statistics.event(name, value, fields)
	remember({ kind = "event", userId = player.UserId, name = name, value = value, fields = fields })
	send(function()
		AnalyticsService:LogCustomEvent(player, name, value, fields)
	end)
end

-- 職業・武器ごとの使用率・勝率の記録（設計書 11.1b O-2）
function Metrics.matchJobResult(player: Player, jobId: string, actives: { string }, won: boolean, durationSeconds: number)
	local winVal = if won then 1 else 0
	Metrics.event(player, "MatchResultByJob", winVal, {
		job = jobId,
		won = won,
		duration = durationSeconds,
	})
	for _, wid in actives do
		if wid ~= "" then
			Metrics.event(player, "MatchResultByWeapon", winVal, {
				weapon = wid,
				job = jobId,
				won = won,
			})
		end
	end
end

-- お金の出入り。source=true で入り、false で出。how は "Gameplay" / "IAP" / "Shop" など
function Metrics.gold(player: Player, source: boolean, amount: number, balance: number, how: string, sku: string?)
	if workspace:GetAttribute("PrivateDebugOwner") ~= nil then
		return
	end
	if amount <= 0 then
		return
	end
	Statistics.add(if source then "economy.goldSource" else "economy.goldSink", amount)
	remember({ kind = if source then "goldSource" else "goldSink", userId = player.UserId, name = how, value = amount, fields = { sku = sku } })
	send(function()
		local flow = if source then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink
		local transaction = (Enum.AnalyticsEconomyTransactionType :: any)[how]
		AnalyticsService:LogEconomyEvent(player, flow, CURRENCY, amount, balance, if transaction then transaction.Name else how, sku)
	end)
end

-- テスト用：条件に合う記録の数
function Metrics.count(kind: string, name: string?, userId: number?): number
	local n = 0
	for _, r in Metrics.recent do
		if r.kind == kind and (name == nil or r.name == name) and (userId == nil or r.userId == userId) then
			n += 1
		end
	end
	return n
end

return Metrics
