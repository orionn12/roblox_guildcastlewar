--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local process = require("@lune/process")
local device = process.args[1] or "pc"
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local player = rt:addPlayer("Archer")
player:LoadCharacterAsync()
player.Character:PivotTo(R.CFrame.new(0, 4, -100))
player.Character.Humanoid:MoveTo(player.Character.HumanoidRootPart.CFrame.Position)
player:SetAttribute("GuildId", "A")
local foe = rt:addPlayer("CastleOwner")
foe:LoadCharacterAsync()
foe.Character:PivotTo(R.CFrame.new(8, 4, -130))
foe.Character:SetAttribute("GuildId", "B")
foe.Character:SetAttribute("Combatant", true)
rt.workspace:SetAttribute("CastleOwnerGuildId", "B")
local ctx = rt:createClient(player, { touch = device == "phone" })
ctx.uis.GamepadEnabled = device == "pad"
ctx.uis.KeyboardEnabled, ctx.uis.MouseEnabled = device == "pc", device == "pc"
local ui = rt:require(ctx, rep.ClientCommon.Ui)
ui.screenToGround = function()
	return R.Vector3.new(0, 1.5, -140)
end
local controls = rt:require(ctx, rep.ClientCommon.Controls)
local calls = {}
net.event("UseSkill").OnServerEvent:Connect(function(_, _, payload)
	table.insert(calls, payload)
end)
controls.start()
net.event("SkillResult"):FireClient(player, { t = "loadout", actives = { "bow_quick" } })
rt:run(0.6)
if device == "phone" then
	player.Character.HumanoidRootPart.CFrame = R.CFrame.new(0, 4, -100)
	local button = player.PlayerGui.SkillBar:FindFirstChild("Skill1", true)
	local finger = { UserInputType = R.Enum.UserInputType.Touch, Position = R.Vector3.new(600, 300, 0) }
	button.InputBegan:Fire(finger)
	ctx.uis.InputEnded:Fire(finger)
else
	if device == "pad" then
		ctx.uis.InputBegan:Fire({ KeyCode = R.Enum.KeyCode.ButtonL1, UserInputType = R.Enum.UserInputType.Gamepad1 }, false)
	else
		rt:pressKey(R.Enum.KeyCode.One)
	end
end
rt:run(0.1)
assert(#calls > 0 and math.abs(calls[1].dir.X) < 0.001 and calls[1].dir.Z < -0.99, "barrage preserves selected direction with an off-axis castle owner nearby")
-- Touch uses the character's current facing; keep a competing target in that facing's cone.
local expected = if device == "phone" then player.Character.HumanoidRootPart.CFrame.LookVector else R.Vector3.new(0, 0, -1)
foe.Character:PivotTo(R.CFrame.new(player.Character.HumanoidRootPart.CFrame.Position + expected * 30 + R.Vector3.new(8, 0, 0)))
net.event("SkillResult")
	:FireClient(player, { t = "cooldown", slot = 1, readyAt = rt.workspace:GetServerTimeNow() + 5, castUntil = rt.workspace:GetServerTimeNow() + 2 })
rt:run(0.3)
local updates = 0
for _, payload in calls do
	if payload.updateAim then
		updates += 1
		assert(payload.dir:Dot(expected) > 0.999, "barrage cast updates do not snap to enemies: " .. tostring(payload.dir))
	end
end
assert(updates > 0, "casting updates exercised")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS barrage selected direction and cast updates without castle-owner aim correction: " .. device)
