--!strict
local P = require("../src/shared/VoicePolicy")
local a = { userId = 1, mode = "team", team = "match:red", eligible = true }
local merc = { userId = 2, mode = "team", team = "match:red", eligible = true }
local enemy = { userId = 3, mode = "team", team = "match:blue", eligible = true }
local disabled = { userId = 4, mode = "team", team = "match:red", eligible = false }
local ids = P.recipients(a, { a, merc, enemy, disabled })
assert(#ids == 1 and ids[1] == 2, "only eligible allies including mercenaries, no self or enemy")
assert(P.valid("team") and not P.valid("near") and not P.valid("guild") and not P.valid("alliance") and not P.valid({}), "forced ally route")
a.team = nil
assert(#P.recipients(a, { merc }) == 0, "no team fails closed")
print("PASS fixed ally voice audience and fail-closed access")
