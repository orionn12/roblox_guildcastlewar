--!strict
-- Studio近道を使わず、パッドUI→1人予約→保存→本番相当の移動要求まで。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "console-sortie" })
rt:mountProject("lobby.project.json")
local guildStore = rt.requireInstance(rt.game.ServerScriptService.Common.GuildStore)
guildStore.topRanking = function()
	rt.server.values.task.wait(30)
	return {}
end
rt:runServerScript("Lobby")
rt:run(1)
local ctx
local player = rt:addPlayer("Console", function(p)
	ctx = rt:createClient(p)
	ctx.uis.GamepadEnabled, ctx.uis.KeyboardEnabled, ctx.uis.MouseEnabled = true, false, false
end)
rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
rt:run(2)
assert(rt:invokeServer("LobbyRequest", player, "chooseStarter", "warrior").ok, "初期職業を選択")
rt:run(2)
rt:invokeServer("LobbyRequest", player, "tutorialDone", nil)
local ui = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Ui)
local screen = ctx.playerGui.LobbyUi
ui.closePanels(screen)
local button = screen:FindFirstChild("Bar_board", true)
assert(button and button.Selectable, "下部の出撃ボタンをパッドで選べる")
rt:click(button)
rt:run(12)
assert(#rt.teleports == 1, "1人でも予約戦場への移動要求が1回成功: " .. #rt.teleports .. "\n" .. table.concat(rt.errors, "\n"))
local bridge = rt.requireInstance(rt.game.ServerScriptService.Common.MatchBridge)
local match = bridge.getMatch("psid-1")
assert(match and match.members[tostring(player.UserId)], "サーバー管理の名簿へ登録済み")
local E = require("@lune/roblox").Enum
local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
rt.services.TeleportService.TeleportInitFailed:Fire(player, E.TeleportResult.Unauthorized, "test failure", config.BattlePlaceId, nil)
rt:run(1)
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
assert(store.get(player) and player:GetAttribute("Flag") == nil, "移動の最終失敗でプロフィールと出撃操作を復旧")
assert(rt:invokeServer("LobbyRequest", player, "sortie", nil).ok, "60秒待たずに再出撃できる")
rt:run(8)
assert(#rt.teleports == 2, "失敗後の再出撃が別の予約戦場へ進む")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 本番相当のパッド出撃: 1人・予約・名簿・保存・移動要求")
