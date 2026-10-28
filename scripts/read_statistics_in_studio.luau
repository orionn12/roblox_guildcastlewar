--!strict
-- 本鯖の実集計の読み出し専用。Studioの一時集計を足さず、書き込みもしない。
assert(game:GetService("RunService"):IsStudio() and game:GetService("RunService"):IsServer(), "Studio PlayのServerで実行")
local Statistics = require(game.ServerScriptService.Common.Statistics)
return Statistics.snapshot(os.date("!%Y%m%d", os.time() + 9 * 3600), true)
