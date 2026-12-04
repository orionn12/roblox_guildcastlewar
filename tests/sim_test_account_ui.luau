--!strict
local Runtime = require("./sim/Runtime")
-- Owner UI: visible beside the portal, explicit confirmation, cancellation.
local ui = Runtime.new({ live = true, jobId = "owner-account-ui" })
ui:mountProject("lobby.project.json")
local user = ui:addPlayer("Owner", function(p)
	p.UserId = 9704392268
end)
local ctx = ui:createClient(user)
local uiStore = ui.requireInstance(ui.game.ServerScriptService.Common.PlayerStore)
assert(uiStore.load(user), "UI profile loads")
ui.requireInstance(ui.game.ReplicatedStorage.Shared.Net).setup()
ui.requireInstance(ui.game.ServerScriptService.Lobby.PrivateDebug).start()
ui:require(ctx, ui.game.StarterPlayer.StarterPlayerScripts.LobbyClient.PrivateDebug).start()
ui:run(0.2)
local stand = ui.workspace:FindFirstChild("OwnerTestAccount")
assert(stand and (stand.CFrame.Position - ui.workspace.PrivateDebugEntrance.CFrame.Position).Magnitude < 15, "Control stands beside test entrance")
local prompt = stand:FindFirstChildOfClass("ProximityPrompt")
assert(prompt.GamepadKeyCode == require("@lune/roblox").Enum.KeyCode.ButtonA, "11/20: A opens facilities")
prompt.Triggered:Fire(user)
ui:run(0.2)
local function button(text)
	for _, node in ctx.playerGui:GetDescendants() do
		if node:IsA("TextButton") and node.Text == text then
			return node
		end
	end
	error("Missing button: " .. text)
end
ui:click(button("初期状態へリセット"))
ui:run(0.2)
assert(uiStore.get(user) and user.Parent, "Selecting reset does not execute it")
ui:click(button("キャンセル"))
ui:run(0.2)
assert(user.Parent and next(uiStore.get(user).items) == nil, "Cancel leaves account untouched")
user:SetAttribute("StudioBattle", true)
ui:run(0.2)
assert(not ui.workspace:FindFirstChild("OwnerTestAccount"), "Stand removed during test battle")
user:SetAttribute("StudioBattle", false)
ui:run(0.2)
assert(ui.workspace:FindFirstChild("OwnerTestAccount"), "Stand restored on return")
user:LoadCharacterAsync()
user.Character.HumanoidRootPart.CFrame =
	require("@lune/roblox").CFrame.new(ui.requireInstance(ui.game.ReplicatedStorage.Shared.AdminLayout).Account + require("@lune/roblox").Vector3.new(0, 2, 0))
ui:run(0.2)
ui.workspace.OwnerTestAccount:FindFirstChildOfClass("ProximityPrompt").Triggered:Fire(user)
ui:run(0.2)
ui:click(button("全アイテム・実装済み機能を解放"))
ui:run(0.2)
assert(next(uiStore.get(user).items) == nil, "Grant selection also requires confirmation")
ui:click(button("選んだ操作を実行"))
ui:run(0.2)
assert(uiStore.get(user).items.sword_flash and uiStore.get(user).items.stealth_world, "UI confirmation reaches authoritative grant")
ui:run(2)
assert(user.Parent ~= nil, "全解放後もその場で継続できる")
-- 12/4ユーザー：管理者3名はすべての管理者機能を共有する。テストB・Cの管理者にも箱が出て、一般の人には出ない
local function stands(): number
	local n = 0
	for _, d in ui.workspace:GetChildren() do
		if d.Name == "OwnerTestAccount" then
			n += 1
		end
	end
	return n
end
for _, case in { { 3898935579, 1 }, { 3844597244, 1 }, { 12345, 0 } } do
	local before = stands()
	local viewer = ui:addPlayer("Viewer" .. case[1], function(p)
		p.UserId = case[1]
	end)
	local viewerCtx = ui:createClient(viewer)
	ui:require(viewerCtx, ui.game.StarterPlayer.StarterPlayerScripts.LobbyClient.PrivateDebug).start()
	ui:run(0.2)
	assert(stands() - before == case[2], `管理者には箱が出て、一般の人には出ない（{case[1]}）`)
end
assert(#ui.errors == 0, table.concat(ui.errors, "\n"))
print("PASS owner test account UI: nearby stand, gamepad prompt, confirmation/cancel, battle roundtrip")
