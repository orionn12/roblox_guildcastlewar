-- ギルドの記録への書き込み回数（DataStore は同じキーへの書き込みに回数の上限がある）。
-- マスターがロビーで何度も画面を開いても、ギルドの記録を毎回書き換えないこと。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, jobId = "guild-budget-test" })
rt:mountProject("lobby.project.json")
local writes = 0
local original = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = original(service, name)
	if name == "Guilds_v1" then
		local update = handle.UpdateAsync
		handle.UpdateAsync = function(store, key, fn)
			writes += 1
			return update(store, key, fn)
		end
	end
	return handle
end
rt:runServerScript("Lobby")
local p = rt:addPlayer("Master")
rt:run(2)
local function req(action, payload)
	rt:run(0.3)
	return rt:invokeServer("LobbyRequest", p, action, payload)
end
assert(req("chooseStarter", "warrior").ok, "starter")
assert(req("createGuild", { name = "書込み確認団", color = 1 }).ok, "guild created")
rt:run(5)
local before = writes
for _ = 1, 40 do
	req("getState")
end
rt:run(5)
local during = writes - before
assert(during <= 1, `master's repeated screens must not rewrite the guild record every time ({during} writes)`)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ ギルドの記録への書き込み回数のテスト OK")
