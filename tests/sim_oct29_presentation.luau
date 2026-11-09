--!strict
local R = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
for _, model in R.deserializeModel(require("@lune/fs").readFile("assets/models/MedievalFountain.rbxm")) do
	model.Parent = rt.game.ReplicatedStorage.ArtAssets
end
rt:runServerScript("Lobby")
local player = rt:addPlayer("Presentation")
rt:run(1)
local ctx = rt:createClient(player)
local rep = rt.game.ReplicatedStorage
local gauge = rt:require(ctx, rep.ClientCommon.SkillGauge)
local g = gauge.create(R.Instance.new("Frame"))
gauge.update(g, 0.5, false, false, 0)
assert(g.segments[1].glow.Color.B > 0.9 and g.segments[1].halo.Transparency < 1, "途中から青い光が見える")
assert(g.segments[41].piece.BackgroundTransparency > 0.5, "円周の進捗は半分")
gauge.update(g, 1, true, true, 0)
local position, size = g.sparks[1].part.Position, g.segments[1].piece.Size
gauge.update(g, 1, true, true, 0.2)
assert(g.sparks[1].part.Visible and position ~= g.sparks[1].part.Position, "満タンの光粒は円周に沿って動く")
assert(g.segments[1].piece.Size == size and g.segments[1].soft.ImageTransparency < 0.7, "輪は伸縮せず柔らかい光も消えない")
assert(g.segments[1].glow.Color.R > 0.9 and g.segments[1].glow.Color.B < 0.1, "満タンも赤みを保ち白い塗りにならない")
gauge.update(g, 0.3, false, false, 1)
assert(not g.sparks[1].part.Visible, "CT中は満タンの粒を隠す")
local presentation = rt.requireInstance(rep.Shared.ChatPresentation)
assert(table.concat(presentation.Order, ",") == "public,team,guild", "配送先は全体・味方・ギルドの順")
local common = rt:require(ctx, rep.ClientCommon.ChatChannels)
common.start()
local chat = rt.game:GetService("TextChatService")
-- 11/8：Robloxの新しいチャット画面は標準タブを止めると体験のチャットを出さないため、タブは有効のまま（実機A/Bで確認）
assert(
	chat.BubbleChatConfiguration.Enabled and chat.ChannelTabsConfiguration.Enabled,
	"吹き出しと標準タブ（体験のチャットの入口）を使用"
)
-- 11/9 ユーザー決定（D-14）：標準タブは名前の順に並ぶため、名前で全体→ギルド（ロビー）／全体→味方（戦場）にする
local locale = rt.requireInstance(rep.Shared.Locale)
for _, lang in locale.Languages do
	local public = locale.t("chat.channel.public", nil, lang)
	assert(public < locale.t("chat.channel.guild", nil, lang), lang .. "：タブ名の順で全体がギルドより前")
	assert(public < locale.t("chat.channel.team", nil, lang), lang .. "：タブ名の順で全体が味方より前")
end
local cameraConfig = rt.requireInstance(rep.Shared.Config).Camera
local cameraDistance = math.sqrt(cameraConfig.Height ^ 2 + cameraConfig.Back ^ 2)
assert(
	chat.BubbleChatConfiguration.MinimizeDistance > cameraDistance + 40
		and chat.BubbleChatConfiguration.MaxDistance >= chat.BubbleChatConfiguration.MinimizeDistance,
	"見下ろしのカメラから自分と近くの人の吹き出しが「…」に縮まない"
)
for _, mode in presentation.Order do
	local channel = R.Instance.new("TextChannel")
	channel:SetAttribute("ChatDestination", mode)
	if mode == "guild" then
		channel:SetAttribute("GuildId", "G")
	end
	local bubble = chat.OnBubbleAdded({ TextChannel = channel })
	assert(bubble.BackgroundColor3 == presentation.color(mode), "実際の吹き出しコールバックが配送先の色を返す")
end
-- 11/3：ロビーの窓（LobbyUi＝5）の暗幕より下。職業選びなどの窓に重ならない
assert(ctx.playerGui.ChatDestinationUi.DisplayOrder < 5, "会話の送り先ボタンはロビーの窓より下に描く")
-- 11/3：チャット欄が消えたあとにボタンだけ残らない（入力欄を使っている間と、その少しあとだけ出す）
local channels = rt:require(ctx, rt.game:GetService("ReplicatedStorage").ClientCommon.ChatChannels)
assert(channels.rowVisible(true, true, 300, 0), "入力欄を使っている間は出す")
assert(channels.rowVisible(true, true, 300, channels.FocusGraceSeconds - 0.5), "押す間は消さない")
assert(not channels.rowVisible(true, true, 300, channels.FocusGraceSeconds + 1), "入力欄を離れてしばらくしたら消す")
assert(not channels.rowVisible(true, true, 300, math.huge), "一度も使っていなければ出さない")
assert(not channels.rowVisible(false, true, 300, 0), "チャットが閉じていれば出さない")
-- D-9（11/4）：中央の窓を開いている間だけ標準チャット欄を閉じ、最後の窓を閉じたら元に戻す
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local starterGui = ctx.values.game:GetService("StarterGui")
local screen = ui.screen("ChatHoldTest", 5)
starterGui:SetCore("ChatActive", true)
local _, _, closeFirst = ui.panel(screen, "first")
assert(starterGui:GetCore("ChatActive") == false and ui.chatHoldCount() == 1, "窓を開くと標準チャット欄を閉じる")
local _, _, closeSecond = ui.panel(screen, "second")
assert(ui.chatHoldCount() == 2, "重ねて開いた窓も数える")
closeFirst()
assert(starterGui:GetCore("ChatActive") == false, "まだ窓が残っている間は閉じたまま")
closeSecond()
assert(starterGui:GetCore("ChatActive") == true and ui.chatHoldCount() == 0, "最後の窓を閉じたら元の開いた状態に戻す")
closeSecond()
closeFirst()
assert(ui.chatHoldCount() == 0, "同じ窓を2回閉じても数がずれない")
starterGui:SetCore("ChatActive", false)
local _, _, closeThird = ui.panel(screen, "third")
closeThird()
assert(starterGui:GetCore("ChatActive") == false, "開く前に閉じていたチャット欄は閉じたまま")
starterGui:SetCore("ChatActive", true)
local _, _, closeFourth = ui.panel(screen, "fourth")
ui.closePanels(screen)
assert(starterGui:GetCore("ChatActive") == true and ui.chatHoldCount() == 0, "まとめて閉じても元に戻す")
closeFourth()
ui.confirm("確認", "common.yes", "common.no", function() end)
assert(starterGui:GetCore("ChatActive") == false, "確認の窓の間も閉じる")
local no = ctx.playerGui:FindFirstChild("ConfirmNo", true)
assert(no, "確認の窓のいいえ")
rt:click(no)
assert(starterGui:GetCore("ChatActive") == true and ui.chatHoldCount() == 0, "確認を閉じたら元に戻す")
screen:Destroy()
local selector = ctx.playerGui.ChatDestinationUi.Destinations
assert(selector.ChatTab_public.Position.X.Scale < selector.ChatTab_team.Position.X.Scale, "全体を左に表示")
assert(selector.ChatTab_team.Position.X.Scale < selector.ChatTab_guild.Position.X.Scale, "ギルドを右に表示")
local fountain = rt.workspace.Lobby:FindFirstChild("CastleFountain", true)
assert(fountain and fountain:GetAttribute("SourceAssetId") == "1666042982", "指定の噴水をロビーに配置")
for _, part in fountain:GetDescendants() do
	assert(not part:IsA("LuaSourceContainer") and not part:IsA("Humanoid"), "噴水は装飾のみ")
	if part:IsA("BasePart") then
		assert(not part.CanCollide and not part.CanQuery and not part.CanTouch, "移動・攻撃・照準の対象にしない")
	end
end
assert(presentation.color("public") ~= presentation.color("team") and presentation.color("team") ~= presentation.color("guild"), "吹き出しの3色")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS ネオンゲージ・光粒・配送先の順序と色・指定の装飾噴水")
