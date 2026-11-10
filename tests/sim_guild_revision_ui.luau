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
		return { ok = true }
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
local actions = screen:FindFirstChild("GuildMemberActions", true)
assert(actions, "member action row is rendered for other guild members")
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
assert(count == rt.requireInstance(rep.Shared.Config).Guild.MarkSymbols and count == 240, "全240紋章を表示し、独自画像の間は選択不可")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS guild UI: separate tabs, confirmation/cancel, celebration, discussion/recruitment, custom-image preset disabling")
