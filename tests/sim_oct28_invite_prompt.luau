--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local capability = require("@lune/process").args[1] ~= "unsupported"
local rt = Runtime.new({ live = true, jobId = "invite-prompt" })
rt:mountProject("lobby.project.json")
local rep = rt.game.ReplicatedStorage
rt.requireInstance(rep.Shared.Net).setup()
local common = rt.game.ServerScriptService.Common
rt.requireInstance(common.PlayerStore).start()
local player = rt:addPlayer("InvitePrompt")
rt:run(0.2)
local calls, launch = 0, nil
rt.services.SocialService = {
	CanSendGameInviteAsync = function()
		return capability
	end,
	PromptGameInvite = function(_, recipient, options)
		assert(recipient == player, "Only the local user can open the prompt")
		calls += 1
		launch = options.LaunchData
	end,
}
rt.requireInstance(common.FriendService).start()
local ctx = rt:createClient(player)
local client = rt:require(ctx, rep.ClientCommon.FriendInviteClient)
client.start()
rt:run(0.2)
local gui = ctx.playerGui.FriendInviteUi
assert(gui.ScreenInsets == R.Enum.ScreenInsets.CoreUISafeInsets, "Console safe area")
-- 10/31：ロビーの窓（LobbyUi＝5）の暗幕より下。職業選びなどの窓に重ならない
assert(gui.DisplayOrder < 5, "招待ボタンはロビーの窓より下に描く")
assert(gui.InviteFriends.Visible == capability and calls == 0, "Prompt requires an explicit press and supported platform")
if capability then
	rt:click(gui.InviteFriends)
	rt:run(0.2)
	assert(calls == 1 and launch and #launch <= 200, "Official prompt receives bounded launch data")
	assert(rt.requireInstance(common.MatchBridge).inviteLaunchOwner(launch) == player.UserId, "Launch data references a server-issued inviter")
	local stats = rt.requireInstance(common.Statistics).snapshot()
	assert(stats.counts["invite.PromptOpened"] == 1 and stats.counts["invite.InviteSent"] == nil, "Prompt telemetry never invents sent-recipient counts")
else
	client.open()
	assert(calls == 0, "Unsupported devices never receive a prompt")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS official invite prompt, server launch reference, capability gating, safe area and honest prompt telemetry")
