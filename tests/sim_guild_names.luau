--!strict
-- 改名の途中でサーバーが落ちて残った、存在するギルドの不要な名前予約を引き取る（設計書 13.8・14.2 #38）。
-- いま使っている名前の予約や、できて間もない予約（改名の途中かもしれない）は奪わない。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "guild-names-test" })
rt:mountProject("lobby.project.json")
local common = rt.game:GetService("ServerScriptService"):FindFirstChild("Common")
local guilds = rt.requireInstance(common:FindFirstChild("GuildStore"))
local a = rt:addPlayer("Alice")
local b = rt:addPlayer("Bob")
rt:run(1)

local ok, g = guilds.create(a.UserId, a.Name, "Castle Keepers", 1)
assert(ok and type(g) == "table", "guild created")
local id = (g :: any).id
local names = rt.stores.data.GuildNames_v1
local now = rt.baseTime + rt.now

-- 改名の途中で落ちて残った予約（ギルドの名前は "Castle Keepers" のまま）：1時間前
names["half renamed"] = { id = id, at = now - 3600, token = "lost-op" }
-- 同じギルドの、いま使っている名前の予約が古くても奪わない（大文字小文字は区別しない）
names["castle keepers"].at = now - 3600
-- できたばかりの予約（改名の途中かもしれない）
names["renaming now"] = { id = id, at = now - 5, token = "in-flight" }

local ok1 = guilds.create(b.UserId, b.Name, "Half Renamed", 2)
assert(ok1, "an orphaned reservation of an existing guild is reclaimed")
local ok2, why2 = guilds.create(b.UserId, b.Name, "CASTLE KEEPERS", 2)
assert(not ok2 and why2 == "guild.nameTaken", "the name a guild currently uses is never taken")
local ok3, why3 = guilds.create(b.UserId, b.Name, "Renaming Now", 2)
assert(not ok3 and why3 == "guild.nameTaken", "a fresh reservation (rename in progress) is respected")
assert(rt.stores.data.Guilds_v1["g_" .. id].name == "Castle Keepers", "the original guild keeps its name")
local duplicate, duplicateReason = guilds.create(b.UserId, b.Name, "  cAsTlE kEePeRs  ", 2)
assert(not duplicate and duplicateReason == "guild.nameTaken", "case and surrounding whitespace cannot bypass name uniqueness")
assert(guilds.dissolve(id, a.UserId), "master can dissolve a one-person guild")
assert(guilds.create(b.UserId, b.Name, "Castle Keepers", 2), "a dissolved guild releases its normalized name for reuse")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 不要な名前予約の回収のテスト OK")
