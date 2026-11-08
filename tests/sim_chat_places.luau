--!strict
-- 文字チャットの送り先（設計書4.7・11/4 ユーザー決定）
--  戦場：全体・味方の2つ、最初は味方／ロビー：全体・ギルドの2つ、最初は全体
local R = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local fs = require("@lune/fs")
local process = require("@lune/process")

local function check(project: string, lobby: boolean)
	local rt = Runtime.new()
	rt:mountProject(project)
	local rep = rt.game.ReplicatedStorage
	rt.requireInstance(rep.Shared.Net).setup()
	local comm = rt.requireInstance(rt.game.ServerScriptService.Common.Communication)
	comm.start(lobby)
	local chat = rt.game:GetService("TextChatService")
	local folder = chat.TextChannels
	local guild
	if lobby then
		guild = R.Instance.new("TextChannel")
		guild.Name = "Guild_G"
		guild:SetAttribute("GuildId", "G")
		guild.Parent = folder
	end
	-- クライアントが名前を表示名に付け替えるので、属性で探す
	local function find(mode: string): Instance?
		for _, c in folder:GetChildren() do
			if c:GetAttribute("ChatDestination") == mode then
				return c
			end
		end
		return nil
	end
	local public, allies = find("public"), find("team")
	local p = rt:addPlayer("Chat")
	local ctx = rt:createClient(p)
	local channels = rt:require(ctx, rep.ClientCommon.ChatChannels)
	channels.start()
	rt:run(1)
	local target = chat.ChatInputBarConfiguration.TargetTextChannel
	local row = ctx.playerGui.ChatDestinationUi.Destinations
	if lobby then
		assert(public and not allies, "ロビーは全体とギルドだけ（味方はない）")
		assert(target == public, "ロビーの最初の送り先は全体")
		-- 11/4 実機：ギルドに入っていない人（テストB）にもギルドのボタンが出ていた
		assert(row.ChatTab_public.Visible and not row.ChatTab_guild.Visible, "ギルドに入っていない人にはギルドのボタンを出さない")
		guild:AddUserAsync(p.UserId)
		rt:run(0.5)
		assert(row.ChatTab_public.Visible and row.ChatTab_guild.Visible and not row.ChatTab_team.Visible, "ロビーのボタンは全体・ギルド")
		assert(row.ChatTab_public.Position.X.Scale < row.ChatTab_guild.Position.X.Scale, "全体を左に")
		assert(math.abs(row.ChatTab_guild.Size.X.Scale - 0.5) < 1e-6, "2つのボタンで幅を分ける")
		-- #355②・PC-05：吹き出し色（全体＝白、ギルド＝薄緑）とロビーZone別の全体チャット配送判定
		local pubBubble = chat.OnBubbleAdded({ TextChannel = public } :: any)
		local guildBubble = chat.OnBubbleAdded({ TextChannel = guild } :: any)
		assert(pubBubble.BackgroundColor3 == R.Color3.new(1, 1, 1), "ロビー全体チャットの吹き出し背景は白")
		assert(guildBubble.BackgroundColor3 == R.Color3.fromRGB(221, 248, 222), "ロビーギルドチャットの吹き出し背景は薄緑")
		assert(pubBubble.TextColor3 == R.Color3.fromRGB(24, 32, 40) and pubBubble.BackgroundTransparency == 0.04, "吹き出しの文字色と透過率")
		local pSame = rt:addPlayer("SameZone")
		local pOther = rt:addPlayer("OtherZone")
		p:SetAttribute("LobbyZone", "hall")
		pSame:SetAttribute("LobbyZone", "hall")
		pOther:SetAttribute("LobbyZone", "room:other")
		local pubDeliver = (public :: any).ShouldDeliverCallback
		assert(
			pubDeliver({ TextSource = { UserId = p.UserId } }, { UserId = pSame.UserId }) == true,
			"同じLobbyZoneにいる相手にはロビー全体チャットが届く"
		)
		assert(
			pubDeliver({ TextSource = { UserId = p.UserId } }, { UserId = pOther.UserId }) == false,
			"別のLobbyZoneにいる相手にはロビー全体チャットが届かない"
		)
	else
		assert(public and allies, "戦場は全体と味方")
		assert((allies :: any):GetAttribute("ChatDefault") == true and (public :: any):GetAttribute("ChatDefault") == false, "戦場の既定は味方")
		assert(target == allies, "戦場の最初の送り先は味方")
		assert(row.ChatTab_public.Visible and row.ChatTab_team.Visible and not row.ChatTab_guild.Visible, "戦場のボタンは全体・味方")
		assert(row.ChatTab_public.Position.X.Scale < row.ChatTab_team.Position.X.Scale, "全体を左に")
		-- 本人が全体を選んだら、最初の送り先に戻さない
		rt:click(row.ChatTab_public)
		local alliesChannel = allies :: any
		alliesChannel:SetAttribute("ChatDefault", false)
		alliesChannel:SetAttribute("ChatDefault", true)
		rt:run(0.5)
		assert(chat.ChatInputBarConfiguration.TargetTextChannel == public, "選んだ送り先を勝手に戻さない")
		-- #355②・PC-05：戦場の吹き出し色（全体＝白、味方＝薄青）と陣営別の味方チャット配送判定
		local pubBubble = chat.OnBubbleAdded({ TextChannel = public } :: any)
		local teamBubble = chat.OnBubbleAdded({ TextChannel = allies } :: any)
		assert(pubBubble.BackgroundColor3 == R.Color3.new(1, 1, 1), "戦場全体チャットの吹き出し背景は白")
		assert(teamBubble.BackgroundColor3 == R.Color3.fromRGB(216, 235, 255), "戦場味方チャットの吹き出し背景は薄青")
		local pAlly = rt:addPlayer("AllyPlayer")
		local pEnemy = rt:addPlayer("EnemyPlayer")
		p:SetAttribute("AllyChatId", "G1")
		pAlly:SetAttribute("AllyChatId", "G1")
		pEnemy:SetAttribute("AllyChatId", "G2")
		local pubDeliver = (public :: any).ShouldDeliverCallback
		local teamDeliver = (allies :: any).ShouldDeliverCallback
		assert(
			teamDeliver({ TextSource = { UserId = p.UserId }, MessageId = "m1", Text = "ally" }, { UserId = pAlly.UserId }) == true,
			"同じ陣営（AllyChatId一致）には味方チャットが届く"
		)
		assert(
			teamDeliver({ TextSource = { UserId = p.UserId }, MessageId = "m1", Text = "ally" }, { UserId = pEnemy.UserId }) == false,
			"敵陣営（AllyChatId不一致）には味方チャットが届かない"
		)
		assert(
			pubDeliver({ TextSource = { UserId = p.UserId }, MessageId = "m2", Text = "all" }, { UserId = pEnemy.UserId }) == true,
			"戦場の全体チャットは敵陣営にも届く"
		)
	end
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end
-- 模擬環境は1回の実行で1つしか作れないので、引数 lobby でロビーを検査する
local lobby = process.args[1] == "lobby"
check(if lobby then "lobby.project.json" else "battle.project.json", lobby)
-- 戦場ではギルドチャットを作らない（戦場に入ったときの GuildChat.sync を呼ばない）
local source = fs.readFile("src/server/battle/MatchService.luau")
assert(not string.find(source, "GuildChat%.sync[,(]"), "戦場でギルドチャットを作らない")
print(
	if lobby
		then "✓ 文字チャット：ロビーは全体・ギルド（既定は全体）OK"
		else "✓ 文字チャット：戦場は全体・味方（既定は味方）OK"
)
