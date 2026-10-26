local MapGen = require("../src/shared/MapGen")
local process = require("@lune/process")
local seed = tonumber(process.args[1]) or 1
local m = MapGen.generate(seed)
print(MapGen.toAscii(m))
print(
	`seed={m.seed} attempt={m.attempt} dist={m.stats.distance} routes={m.stats.routes} gates={m.stats.gates} high={m.stats.highGrounds} branches={m.stats.branches}`
)
