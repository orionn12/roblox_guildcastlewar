--!strict
local Runtime = require("./sim/Runtime")
local r = require("@lune/roblox")
local process = require("@lune/process")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local net = rt.requireInstance(shared.Net)
net.setup()
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
match.start()
local attacker = rt:addPlayer("KillerAccount", function(p)
	p.DisplayName = "KnightDisplay"
end)
local victim = rt:addPlayer("Victim")
rt:run(14)
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local a, v = combat.entityOf(attacker), combat.entityOf(victim)
match.ensureGuild("DETAIL_ATTACKER", "Dawn Knights", r.Color3.fromRGB(200, 100, 50))
match.ensureGuild("DETAIL_VICTIM", "Moon Guard", r.Color3.fromRGB(50, 100, 200))
a.guildId, v.guildId = "DETAIL_ATTACKER", "DETAIL_VICTIM"
attacker:SetAttribute("GuildId", a.guildId)
victim:SetAttribute("GuildId", v.guildId)
a.root.CFrame, v.root.CFrame = r.CFrame.new(0, 3, -100), r.CFrame.new(0, 3, -103)
combat.graceMovement(a.model, 10)
combat.graceMovement(v.model, 10)
local weapons = rt.requireInstance(shared.Data.Weapons)
local ctx = rt:createClient(victim, { touch = process.args[1] == "phone" })
if process.args[1] == "pad" then
	ctx.uis.GamepadEnabled = true
	ctx.uis.KeyboardEnabled = false
	ctx.uis.MouseEnabled = false
end
local locale = rt:require(ctx, shared.Locale)
locale.setLanguage(if process.args[2] == "en" then "en" else "ja")
rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.Hud).start()
attacker:SetAttribute("Job", "mage")
a.protected, v.protected = false, false
v.humanoid.Health = 1
combat.damageEntity(a, v, weapons.byId.gstaff_meteor, 50)
rt:run(0.3)
local message
for _, event in rt:remoteFired("Feed") do
	if event.args[1].t == "kill" and event.args[1].victimId == victim.UserId then
		message = event.args[1]
	end
end
assert(message and message.killerUsername == "KillerAccount", "server identifies the actual player account")
assert(message.killerGuildName and message.killerGuildName ~= "", "server sends the killer's guild name")
assert(message.killerJob == "mage" and message.killerSkill == "gstaff_meteor", "lethal skill and attacker class are captured by the server")
local label = assert(ctx.playerGui.Hud:FindFirstChild("RespawnLabel", true))
assert(label.Visible, "defeat details remain visible while awaiting respawn")
for _, value in { message.killerGuildName, "KnightDisplay", "KillerAccount", locale.jobName("mage"), locale.itemName("gstaff_meteor") } do
	assert(string.find(label.Text, value, 1, true), "defeat summary includes " .. value)
end
-- A player's later class change must not rewrite the lethal hit's snapshot.
attacker:SetAttribute("Job", "warrior")
assert(v.lastAttackJob == "mage", "defeat metadata is a hit-time snapshot")
-- Environment/unattributed death must never invent an attacker or retain a previous skill.
net.event("Feed"):FireClient(victim, { t = "kill", victim = victim.Name, victimId = victim.UserId, assists = 0 })
rt:run(0.1)
assert(not string.find(label.Text, "KillerAccount", 1, true), "unattributed deaths do not reuse stale killer details")
local botVictim = rt:addPlayer("BotVictim")
rt:run(0.5)
local bv = combat.entityOf(botVictim)
bv.root.CFrame = r.CFrame.new(2, 3, -100)
bv.protected = false
bv.humanoid.Health = 1
local model = attacker.Character:Clone()
model.Parent = rt.workspace
local bot =
	combat.register(model, { player = nil, name = "Trap Scout", guildId = "DETAIL_ATTACKER", job = "scout", actives = {}, passives = {}, noProtection = true })
bot.guardNumber = 7
bot.humanoid.Health = 0
model:Destroy()
local poison = table.clone(weapons.byId.dagger_poison)
poison.tickDamage, poison.poison, poison.mechanic = true, nil, nil
combat.damageEntity(bot, bv, poison, 50)
rt:run(0.1)
local botMessage
for _, event in rt:remoteFired("Feed") do
	if event.args[1].t == "kill" and event.args[1].victimId == botVictim.UserId then
		botMessage = event.args[1]
	end
end
assert(
	botMessage and botMessage.killerJob == "scout" and botMessage.killerSkill == "dagger_poison",
	"a dead bot's lingering damage retains its class and original skill"
)
assert(botMessage.killerGuardNumber == 7 and botMessage.killerGuardJob == "scout", "dead guard keeps localization metadata after its model is destroyed")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS defeat details: guild, display/account name, class, lethal skill, snapshot and unattributed fallback")
