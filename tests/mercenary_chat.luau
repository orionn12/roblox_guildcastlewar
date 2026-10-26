--!strict
-- Simulated participants represent guild members, allies, mercenaries and enemies.
local Chat = require("../src/shared/ChatPolicy")
local Voice = require("../src/shared/VoicePolicy")
local source = { guild = "guild-a", alliance = "pact", team = "blue" }
local bots = {
	{ guild = "guild-a", alliance = "pact", team = "blue" },
	{ guild = "guild-b", alliance = "pact", team = "blue" },
	{ team = "blue" }, -- allied mercenary without any guild
	{ guild = "enemy", alliance = "other", team = "red" },
	{}, -- spectator
}
for index, bot in bots do
	assert(Chat.canDeliver("team", source, bot) == (index <= 3), "team text delivery " .. index)
end
assert(not Chat.canDeliver("guild", source, bots[3]), "guild channel does not include mercenaries")
local roster = { { userId = 1, mode = "team", eligible = true, guild = "guild-a", alliance = "pact", team = "blue" } }
for index, bot in bots do
	table.insert(roster, { userId = index + 1, mode = "team", eligible = true, guild = bot.guild, alliance = bot.alliance, team = bot.team })
end
local recipients = Voice.recipients(roster[1], roster)
assert(#recipients == 3 and table.find(recipients, 4), "eligible mercenary receives team voice")
roster[4].eligible = false
assert(not table.find(Voice.recipients(roster[1], roster), 4), "voice-ineligible mercenary is excluded")
roster[4].eligible, roster[4].mode = true, "near"
assert(not table.find(Voice.recipients(roster[1], roster), 4), "voice requires the same selected channel")
print(
	"PASS simulated bot roster: allied mercenary receives team text and eligible live voice; enemies and spectators excluded. No microphone audio or recorded voice messages tested."
)
