--!strict
-- 11/19 ユーザー実機：Robloxの言語は日本語、ゲームの設定は英語。保存した言語がサーバーから届く前に
-- 画面を作ると、作り直さない部品（左下の操作の案内など）が日本語のまま残った。
-- 本番の端末では、画面を作る前に保存した言語が届くのを待つこと、届かなければRobloxの言語で進むことを確かめる。
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")

local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local rep = rt.game.ReplicatedStorage
rt.requireInstance(rep.Shared.Net).setup()

local clock = 0
local cases = {}
for _, arriveAfter in { 1, false } do
	local p = rt:addPlayer(if arriveAfter then "SavedEnglish" else "NoSettings")
	local ctx = rt:createClient(p, { locale = "ja-jp", touch = true, live = true })
	local case = { player = p, ctx = ctx, arriveAfter = arriveAfter, readyAt = -1, locale = rt:require(ctx, rep.Shared.Locale) }
	local ui = rt:require(ctx, rep.ClientCommon.Ui)
	rt:spawn(function()
		ui.setupLanguage(6)
		ui.setupScreen()
		case.readyAt = clock
	end)
	table.insert(cases, case)
end
-- 言語の切り替えより先に Changed を受け取る部品でも、受け取った時点で英語になっていること
-- （Robloxでは受け手の呼ばれる順が決まっていない。先に付けた受け手が先に呼ばれる模擬環境で、わざと先に付ける）
local early = rt:addPlayer("EarlyListener")
local earlyCtx = rt:createClient(early, { locale = "ja-jp", touch = true })
local earlyLocale = rt:require(earlyCtx, rep.Shared.Locale)
local seen: string? = nil
rt:require(earlyCtx, rep.ClientCommon.ClientSettings).Changed:Connect(function()
	seen = earlyLocale.language()
end)
rt:require(earlyCtx, rep.ClientCommon.Ui).setupLanguage()
-- 3Dの文字（看板・入口の案内）も、言語が変わったら付け直す
local part = R.Instance.new("Part")
local surface = R.Instance.new("SurfaceGui")
local sign = R.Instance.new("TextLabel")
sign.Parent, surface.Parent, part.Parent = surface, part, rt.workspace
rt.requireInstance(rep.Shared.WorldText).set(sign, "lobby.roomVacant")
rt:require(earlyCtx, rep.ClientCommon.WorldLocalizer).start()
-- 11/20 A/B実機：試合後のロビーで、保存した言語より先に結果の画面が開くと日本語のまま残った
local resultScreen = rt:require(earlyCtx, rep.ClientCommon.Ui).screen("ResultLanguage")
rt:require(earlyCtx, rep.ClientCommon.MatchResultPanel).open(resultScreen, { won = true, winnerName = "Guild", money = 4, ranking = {}, board = {} })
local resultTitle = resultScreen:FindFirstChild("PanelTitle", true) :: TextLabel
assert(resultTitle and resultTitle.Text == "勝利！", "結果の画面は最初Robloxの言語: " .. tostring(resultTitle and resultTitle.Text))
assert(sign.Text == "空き", "最初はRobloxの言語（日本語）: " .. sign.Text)
for step = 1, 80 do
	rt:run(0.1)
	clock = step * 0.1
	for _, case in cases do
		if case.arriveAfter and math.abs(clock - case.arriveAfter) < 0.05 then
			case.player:SetAttribute("Settings", '{"language":"en"}')
		end
	end
	if math.abs(clock - 1) < 0.05 then
		early:SetAttribute("Settings", '{"language":"en"}')
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))

local function hintOf(case): string
	local hint = case.ctx.playerGui:FindFirstChild("ControllerMenuHint", true) :: TextLabel?
	assert(hint, "左下の操作の案内がない")
	return hint.Text
end
local english, fallback = cases[1], cases[2]
assert(english.locale.language() == "en", "保存した英語が届いてから言語を決める")
assert(not hintOf(english):find("[\227-\233]"), "左下の案内が英語: " .. hintOf(english))
assert(english.readyAt >= 0.9 and english.readyAt < 3, "届いたらすぐ進む: " .. english.readyAt)
assert(fallback.locale.language() == "ja", "届かなければRobloxの言語（日本語）で進む")
assert(hintOf(fallback):find("[\227-\233]"), "届かなかった人は日本語の案内")
assert(fallback.readyAt >= 5.9 and fallback.readyAt < 7, "待つのは最大6秒: " .. fallback.readyAt)
assert(seen == "en", "先に付けた受け手にも、切り替え後の言語で届く: " .. tostring(seen))
assert(resultTitle.Text == "Victory!", "言語が変わったら結果の見出しも作り直す: " .. resultTitle.Text)
for _, label in resultScreen:GetDescendants() do
	if label:IsA("TextLabel") then
		assert(not label.Text:find("[\227-\233]"), "結果の中身も英語: " .. label.Text)
	end
end
assert(sign.Text == "Vacant", "言語が変わったら3Dの文字も付け直す: " .. sign.Text)
print(
	"PASS 保存した言語が届いてから画面を作る・受け手の順に関係なく切り替え後の言語・3Dの文字と結果の画面も付け直す"
)
