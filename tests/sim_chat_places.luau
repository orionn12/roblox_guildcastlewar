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
	-- 11/9 ユーザー決定（D-14）：送り先はRobloxの標準タブだけ。ゲームのボタンは出さない
	assert(not ctx.playerGui:FindFirstChild("ChatDestinationUi"), "送り先のボタンは出さない（標準タブで選ぶ）")
	-- 標準タブは最後に入ったチャンネルほど前に並ぶので、全体に最後に入る
	local function lastJoin(id: number): Instance?
		local last = nil
		for _, join in rt.chatJoins do
			if join.id == id then
				last = join.channel
			end
		end
		return last
	end
	if lobby then
		assert(public and not allies, "ロビーは全体とギルドだけ（味方はない）")
		assert(target == public, "ロビーの最初の送り先は全体")
		assert(lastJoin(p.UserId) == nil, "ロビーではギルドの判定より先に全体へ入れない")
		guild:AddUserAsync(p.UserId)
		comm.joinPublic(p)
		rt:run(0.5)
		assert(lastJoin(p.UserId) == public, "ギルドのあとで全体に入る（タブは全体→ギルド）")
		comm.joinPublic(p)
		local joins = 0
		for _, join in rt.chatJoins do
			if join.id == p.UserId and join.channel == public then
				joins += 1
			end
		end
		-- 11/9 実機A：全体から外して入れ直すと、そのクライアントは全体へ送れなくなった
		assert(joins == 1 and #(public :: any):GetChildren() == 1, "全体へは1回だけ入れ、入れ直さない")
		assert(chat.ChatInputBarConfiguration.TargetTextChannel == public, "送り先は全体のまま")
		local late = rt:addPlayer("NoGuildState")
		rt:run(comm.PublicJoinFallbackSeconds + 1)
		assert(lastJoin(late.UserId) == public, "ギルドの判定が来なくても、しばらくしたら全体に入る")
		-- #355②・PC-05：吹き出し色（全体＝白、ギルド＝薄緑）とロビーZone別の全体チャット配送判定
		local pubBubble = chat.OnBubbleAdded({ TextChannel = public } :: any)
		local guildBubble = chat.OnBubbleAdded({ TextChannel = guild } :: any)
		assert(pubBubble.BackgroundColor3 == R.Color3.new(1, 1, 1), "ロビー全体チャットの吹き出し背景は白")
		assert(
			guildBubble.BackgroundColor3 == R.Color3.fromRGB(196, 242, 196),
			"ロビーギルドチャットの吹き出し背景は薄緑（11/13 暖色の補正のあとでも緑に見える濃さ）"
		)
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
		-- 11/13 実機A/B：味方の直後に全体へ入れるとタブが「味方→全体」になることがあった。間をあけて全体を最後にする
		local function joinedPublicNow()
			for _, join in rt.chatJoins do
				if join.id == p.UserId and join.channel == public then
					return true
				end
			end
			return false
		end
		assert(comm.PublicJoinDelaySeconds >= 1 and not joinedPublicNow(), "味方の直後には全体へ入れず、間をあける")
		rt:run(comm.PublicJoinDelaySeconds + 0.5)
		assert(joinedPublicNow(), "間のあとで全体に入る")
		local joinedAllies, joinedPublic = 0, 0
		for index, join in rt.chatJoins do
			if join.id == p.UserId then
				if join.channel == allies then
					joinedAllies = index
				elseif join.channel == public then
					joinedPublic = index
				end
			end
		end
		assert(joinedAllies > 0 and joinedPublic > joinedAllies, "味方に入ってから全体に入る（タブは全体→味方）")
		-- 本人がタブで全体を選んだら、最初の送り先（味方）に勝手に戻さない
		chat.ChatInputBarConfiguration.TargetTextChannel = public :: any
		channels.refresh()
		rt:run(0.5)
		assert(chat.ChatInputBarConfiguration.TargetTextChannel == public, "選んだ送り先を勝手に戻さない")
		-- #355②・PC-05：戦場の吹き出し色（全体＝白、味方＝薄青）と陣営別の味方チャット配送判定
		local pubBubble = chat.OnBubbleAdded({ TextChannel = public } :: any)
		local teamBubble = chat.OnBubbleAdded({ TextChannel = allies } :: any)
		assert(pubBubble.BackgroundColor3 == R.Color3.new(1, 1, 1), "戦場全体チャットの吹き出し背景は白")
		assert(
			teamBubble.BackgroundColor3 == R.Color3.fromRGB(186, 216, 255),
			"戦場味方チャットの吹き出し背景は薄青（11/13 暖色の補正のあとでも青に見える濃さ）"
		)
		-- 11/13 実機A/B：吹き出しが頭上の旗に重なって文字が隠れた
		assert(chat.BubbleChatConfiguration.VerticalStudsOffset >= 3, "吹き出しは頭上の旗より上に出す")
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
