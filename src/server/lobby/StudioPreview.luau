--!strict
-- Studioはプレイス間テレポートできないため、同じPlay内で本物の戦場コードを起動する。
local StudioPreview = {}
local started = false
function StudioPreview.start()
	if not game:GetService("RunService"):IsStudio() then
		return
	end
	if started then
		require(game:GetService("ServerScriptService").BattlePreview.MatchService).restartFromLobby()
		return
	end
	started = true
	require(script.Parent.LobbyPractice).stop()
	local common = game:GetService("ServerScriptService"):WaitForChild("Common")
	require(common.CombatService).clearAll()
	workspace:SetAttribute("StudioBattle", true)
	for _, p in game:GetService("Players"):GetPlayers() do
		p:SetAttribute("StudioBattle", true)
	end
	local lobby = workspace:FindFirstChild("Lobby")
	if lobby then
		lobby:Destroy()
	end
	task.wait(0.5) -- クライアントが戦場の購読を開始してから生成・配信する
	local battle = game:GetService("ServerScriptService"):WaitForChild("BattlePreview")
	require(battle.PinService).start()
	require(battle.MatchService).start()
	require(battle.BotService).start()
	require(battle.DebugCommands).start()
end
return StudioPreview
