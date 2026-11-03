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
assert(chat.BubbleChatConfiguration.Enabled and not chat.ChannelTabsConfiguration.Enabled, "吹き出しと順序固定の選択欄を使用")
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
