--!strict
local Runtime = require("./sim/Runtime")
local process = require("@lune/process")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local player = rt:addPlayer("GuildViewer")
local ctx = rt:createClient(player, { touch = process.args[1] == "phone" })
if process.args[1] == "pad" then
	ctx.uis.GamepadEnabled, ctx.uis.KeyboardEnabled, ctx.uis.MouseEnabled = true, false, false
end
local common, lobby = rep.ClientCommon, rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient
local ui, state = rt:require(ctx, common.Ui), rt:require(ctx, lobby.State)
local profile = { guildIds = {}, myGuilds = {}, pendingGuilds = {}, guildId = "" }
state.profile = profile
local creates = 0
net.func("LobbyRequest").OnServerInvoke = function(_, action, payload)
	if action == "createGuild" then
		creates += 1
		assert(payload.name == "UI Guild" and payload.color == nil, "creation sends name only")
		-- 本物のサーバー（LobbyService）と同じ形の成功の知らせ
		return { ok = true, message = { key = "guild.created", args = { name = "UI Guild", code = "UIG123" } } }
	elseif action == "guildColors" then
		local colors = {}
		for i, def in rt.requireInstance(rep.Shared.Progression).FlagColors do
			table.insert(colors, { index = i, rgb = def.rgb, available = true })
		end
		return { ok = true, colors = colors }
	elseif action == "getState" then
		return { ok = true, profile = profile }
	end
	return { ok = true }
end
local screen = ui.screen("GuildRevisionUi")
local panel = rt:require(ctx, lobby.GuildPanel)
panel.open(screen)
rt:run(0.2)
assert(not screen:FindFirstChild("CreateNameBox", true), "code application and creation are separate tabs")
rt:click(screen:FindFirstChild("GuildTab_create", true))
rt:run(0.2)
local name = screen:FindFirstChild("CreateNameBox", true)
assert(name and not screen:FindFirstChild("CodeBox", true), "creation tab contains name only")
name.Text = "UI Guild"
rt:click(screen:FindFirstChild("CreateGuildButton", true))
assert(creates == 0, "confirmation precedes server creation")
rt:click(player.PlayerGui:FindFirstChild("ConfirmNo", true))
assert(creates == 0 and name.Text == "UI Guild", "cancel preserves draft without creating")
rt:click(screen:FindFirstChild("CreateGuildButton", true))
profile.pendingGuilds = { "PEND01" }
state.refresh()
rt:run(0.2)
rt:click(player.PlayerGui:FindFirstChild("ConfirmYes", true))
rt:run(0.3)
assert(creates == 1 and screen:FindFirstChild("GiftCelebration", true), "yes creates once and shows celebration")
assert(screen:FindFirstChild("GiftAmount", true).Text == "", "guild celebration does not promise money")
assert(screen:FindFirstChild("GuildCrest", true) and not screen:FindFirstChild("GiftChest", true), "ギルド作成は宝箱でなく旗の絵")
-- 11/12 Claude（A/B実機v160）：旗の上に宝箱用の金貨が浮き、ボタンが「プレゼントを受け取る」のままだった
assert(not screen:FindFirstChild("GiftCoin", true), "旗の絵に宝箱用の金貨を重ねない")
assert(screen:FindFirstChild("GiftAccept", true).Text == "OK", "何も受け取らないお祝いでプレゼントと書かない")
-- 11/14 Claude（B実機v168）：成功の緑の通知（コード入り）がお祝いの見出しに重なった
local toasts = player.PlayerGui:FindFirstChild("Toasts")
local toastCount = 0
if toasts then
	for _, d in toasts:GetDescendants() do
		if d:IsA("TextLabel") then
			toastCount += 1
		end
	end
end
assert(toastCount == 0, "ギルド作成の成功は上の通知に出さない（お祝いの見出しに重ねない）")
local note = screen:FindFirstChild("GiftNote", true)
assert(note and string.find(note.Text, "UIG123", 1, true), "ギルドコードはお祝いの中に出す")
assert(screen:FindFirstChild("GiftDetail", true).Text == "UI Guild", "お祝いにギルド名")
ui.closePanels(screen)
local guild = {
	id = "ABCDEF",
	name = "UI Guild",
	myRole = "master",
	color = { 200, 60, 60 },
	colorIndex = 1,
	members = {
		{ userId = player.UserId, name = "GuildViewer", role = "master", approve = true },
		{ userId = 999002, name = "SubTarget", role = "member", approve = false },
	},
	memberCount = 2,
	memberCap = 50,
	stats = {},
	mark = { symbol = 1, bg = 1, color = 1, image = 123 },
}
profile = { guildIds = { guild.id }, myGuilds = { guild }, guildId = guild.id, pendingGuilds = {} }
state.profile = profile
panel.open(screen)
rt:run(0.2)
rt:click(screen:FindFirstChild("GuildTab_myGuilds", true))
rt:run(0.2)
assert(
	screen:FindFirstChild("GuildDiscussionBox", true) and screen:FindFirstChild("RecruitmentMessageBox", true),
	"discussion and recruitment have separate fields"
)
for _, header in screen:GetDescendants() do
	if header.Name == "GuildMemberHeader" then
		local name = header:FindFirstChild("GuildMemberName")
		local status = header:FindFirstChild("GuildMemberStatus")
		assert(name and status and not name.TextWrapped and not status.TextWrapped, "名前/役職/状況は同じ一行")
	end
end
assert(not screen:FindFirstChild("ProfileMessageInput", true), "ギルドの編集内にメッセージ入力欄を置かない")
local actions = screen:FindFirstChild("GuildMemberActions", true)
assert(actions and not actions.Visible, "一覧の操作は初期状態では閉じる")
rt:click(screen:FindFirstChild("GuildMemberToggle_999002", true))
assert(actions.Visible, "そのメンバーを選んだときだけ操作を表示")
local actionButtons = 0
for _, child in actions:GetChildren() do
	if child:IsA("TextButton") then
		actionButtons += 1
		assert(
			child.Size.X.Scale == 1
				and child.Size.X.Offset == 0
				and child.Size.Y.Scale == 0
				and child.Size.Y.Offset == 44
				and child.TextWrapped
				and child.TextSize == 16,
			"guild member action buttons use full-width 44px rows so Japanese labels do not clip"
		)
	end
end
assert(actionButtons == 4, "master sees four vertical action buttons for a regular member")
local count = 0
for _, child in screen:GetDescendants() do
	if child:IsA("TextButton") and string.sub(child.Name, 1, 10) == "SymbolBtn_" then
		count += 1
		assert(not child.Selectable and not child.Active, "custom image disables preset selection")
		-- 11/10：名前順（1, 10, 100…）でなく番号順に並べる
		assert(child.LayoutOrder == tonumber(string.sub(child.Name, 11)), "紋章は番号順に並ぶ")
		local layout = child.Parent:FindFirstChildOfClass("UIGridLayout")
		assert(layout and layout.SortOrder == require("@lune/roblox").Enum.SortOrder.LayoutOrder, "紋章の一覧は番号順で並べる")
	end
end
assert(
	count == rt.requireInstance(rep.Shared.Config).Guild.MarkSymbols and count == 120,
	"飾りなし120紋章だけを表示し、独自画像の間は選択不可"
)
local progression = rt.requireInstance(rep.Shared.Progression)
for i = 1, 120 do
	assert(progression.MarkSymbols[i + 120].icon == progression.MarkSymbols[i].icon, "既存の飾り付き番号は同じ絵の飾りなしで表示")
end
for _, role in { "master", "sub", "recruiter", "member" } do
	guild.myRole, guild.canPromote = role, false
	guild.members = { { userId = player.UserId, name = "Viewer", role = role } }
	for i, targetRole in { "master", "sub", "recruiter", "member" } do
		if role ~= targetRole or role == "member" then
			table.insert(guild.members, { userId = 9000 + i, name = targetRole, role = targetRole })
		end
	end
	ui.closePanels(screen)
	panel.open(screen)
	rt:run(0.1)
	for i, targetRole in { "master", "sub", "recruiter", "member" } do
		local toggle = screen:FindFirstChild("GuildMemberToggle_" .. (9000 + i), true)
		local allowed = role == "master" and targetRole ~= "master" or role == "sub" and (targetRole == "recruiter" or targetRole == "member")
		assert((toggle ~= nil) == allowed, role .. "→" .. targetRole .. " 権限外の開閉ボタンも出さない")
		if toggle then
			rt:click(toggle)
			local row = toggle.Parent.Parent:FindFirstChild("GuildMemberActions")
			assert(row.Visible, "操作の対象者だけを開く")
			for _, button in row:GetChildren() do
				if button:IsA("TextButton") and role == "sub" then
					assert(
						button.Text ~= "サブマスターにする" and button.Text ~= "マスターを譲る",
						"サブマスターの権限外操作は出さない"
					)
				end
			end
			rt:click(toggle)
			assert(not row.Visible, "閉じると一覧の情報表示に戻る")
		end
	end
end
-- 11/14 Claude（B実機v169）：届くたびに作り直してスクロールが戻り、押そうとしたボタンがずれた
do
	local R = require("@lune/roblox")
	local me = { userId = player.UserId, name = "Viewer", role = "master", publicProfile = { online = true, lastSeenAt = 100, message = "" } }
	guild.myRole, guild.canPromote, guild.members, guild.memberCount = "master", false, { me }, 1
	ui.closePanels(screen)
	panel.open(screen)
	rt:run(0.1)
	local list = screen:FindFirstChild("LeaveButton", true).Parent
	list.CanvasPosition = R.Vector2.new(0, 640)
	local before = screen:FindFirstChild("LeaveButton", true)
	me.publicProfile = { online = true, lastSeenAt = 160, message = "" }
	state.refresh()
	rt:run(0.2)
	assert(screen:FindFirstChild("LeaveButton", true) == before, "オンラインの人の時刻が変わっただけでは作り直さない")
	guild.notice = "new notice"
	state.refresh()
	rt:run(0.2)
	local after = screen:FindFirstChild("LeaveButton", true)
	assert(after ~= before, "中身が変わったら作り直す")
	assert(after.Parent.CanvasPosition == R.Vector2.new(0, 640), "作り直してもスクロールの位置を保つ")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS guild UI: separate tabs, confirmation/cancel, celebration, discussion/recruitment, custom-image preset disabling")
