--!strict
-- 12/2ユーザー（#458・#459）：城を取った/取られたときの演出と、象徴の破壊と再構築の演出。
--   lune run tests/sim_capture_show.luau
-- ①知らせは枠なしで画面の中央に、取ったギルドの色の旗と紋章、文字を出し、数秒で消える
-- ②象徴は砕けて再構築される。演出のあいだは本物を見えなくするだけで、終われば元に戻り、手元の部品は残らない
-- ③再構築の演出は新しい城主の色で、結晶は元の固定色（#118）に落ち着く。演出は攻撃を受け付けない時間（15秒）の中で終わる
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local config = rt.requireInstance(rep.Shared.Config)
local rules = rt.requireInstance(rep.Shared.MatchRules)
local player = rt:addPlayer("Watcher")
player:LoadCharacterAsync()
player:SetAttribute("GuildId", "OUR_GUILD")
local ctx = rt:createClient(player)
local sfx = rt:require(ctx, rep.ClientCommon.Sfx)
sfx.play = function() end
rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.Hud).start()
local shatter = rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.SymbolShatter)
shatter.start()
-- 象徴（本物はサーバーが作る。ここでは同じ形の部品に印を付ける）
local heart = R.Instance.new("Part")
heart.Name, heart.Anchored, heart.Size = "Keepheart", true, R.Vector3.new(3.5, 5.2, 3.5)
heart.CFrame = R.CFrame.new(0, 6, 0)
heart.Color = rules.keepheartBase()
heart.Parent = rt.workspace
local facet = R.Instance.new("CornerWedgePart")
facet.Name, facet.Parent = "CrystalFacet", heart
rt.tagged.Keepheart = { heart } -- 模擬の CollectionService の印

local splash = ctx.playerGui:FindFirstChild("CaptureSplash", true)
assert(splash, "城の奪取の知らせ")
local guildColor = R.Color3.fromRGB(200, 60, 60)
for _, case in { { "OUR_GUILD", false }, { "THEIR_GUILD", true } } do
	local camera = rt.workspace.CurrentCamera
	local cameraBefore = camera.CFrame
	if case[2] then
		-- 自分のギルドが城主のときに取られる
		net.event("BattleState"):FireClient(player, { phase = "running", owner = "OUR_GUILD", ownerName = "Ours", guilds = {} })
		rt:run(0.05)
	end
	net.event("Feed")
		:FireClient(
			player,
			{ t = "capture", guildId = case[1], guild = "Guild Name", by = "Soldier", color = guildColor, image = 73398115863102, icon = "🐎" }
		)
	rt:run(0.05)
	assert(splash.Visible, "知らせを出す")
	assert(splash.BackgroundTransparency == 1, "枠（背景）を使わない")
	for _, d in splash:GetDescendants() do
		assert(not d:IsA("UIStroke") or d.Parent.Name == "Title", "枠線を使わない（文字の光だけ）: " .. d:GetFullName())
	end
	local flag = splash:FindFirstChild("Flag")
	assert(flag and flag.Cloth.Slice1.BackgroundTransparency == 0, "旗を出す")
	local cloth = flag.Cloth.Slice1.BackgroundColor3
	if case[2] then
		assert(cloth.R < guildColor.R, "取られたときは少し暗い色の旗")
	else
		assert(math.abs(cloth.R - guildColor.R) < 0.2 and cloth.R > cloth.B, "取ったギルドの色の旗")
	end
	assert(flag.Cloth.Crest.Image:find("73398115863102", 1, true), "ギルドの紋章の絵")
	assert(splash.Title.Text ~= "" and splash.Sub.Text:find("Guild Name", 1, true), "画面の中央に文字")
	assert(not splash.Active, "操作を奪わない")
	rt:run(0.5)
	assert(
		heart.LocalTransparencyModifier == 1 and facet.LocalTransparencyModifier == 1 and rt.workspace:FindFirstChild("SymbolShatterFx"),
		"象徴が砕ける演出のあいだ、本物は見えない"
	)
	assert(shatter.TOTAL < config.Symbol.InvulnerableSeconds, "演出は攻撃を受け付けない時間の中で終わる")
	assert(camera.CFrame ~= cameraBefore, "近くの破壊時に画面が揺れる")
	rt:run(shatter.TOTAL)
	assert(camera.CFrame == cameraBefore, `画面揺れは終われば元に戻り、ずれが残らない: {camera.CFrame} / {cameraBefore}`)
	assert(heart.LocalTransparencyModifier == 0 and facet.LocalTransparencyModifier == 0, "演出が終われば結晶の面も元に戻る")
	assert(heart.Color == rules.keepheartBase(), "結晶の色は固定のまま（#118）")
	assert(not rt.workspace:FindFirstChild("SymbolShatterFx"), "手元の破片を残さない")
	rt:run(math.max(0, 4.5 - 0.55 - shatter.TOTAL))
	assert(not splash.Visible, "知らせは数秒で消える")
end
-- 再構築の演出の色は城主の色を混ぜる。本物の結晶の色は変えない（#118）
local tinted = rules.keepheartColor(guildColor)
assert(tinted ~= rules.keepheartBase() and tinted.R > rules.keepheartBase().R, "城主の色を混ぜる")
assert(rules.keepheartColor(nil) == rules.keepheartBase(), "空き城は元の色")
-- 名前の長い英語でも文字が収まる（文字の大きさは自動で縮む）
assert(splash.Title.TextScaled and splash.Sub.TextScaled, "長い文字は縮めて収める")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 城の奪取の旗と文字・象徴の破壊と再構築")
