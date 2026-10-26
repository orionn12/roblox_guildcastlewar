-- ポイント交換所：カタログの全品について、表示どおりのポイントが引かれて品物（特殊職）が手に入る・
-- 持っている物は二重に交換できない・ポイントが足りなければ減らない
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:run(1)
local p = rt:addPlayer("Trader")
rt:run(2)
local store = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
local function req(action, payload)
	rt:run(0.3)
	return rt:invokeServer("LobbyRequest", p, action, payload)
end
assert(req("chooseStarter", "warrior").ok, "starter")
local catalog = req("exchangeInfo").catalog
assert(type(catalog) == "table" and #catalog > 0, "catalog")
local total = 0
for _, e in catalog do
	total += e.cost
end

-- ポイントが足りない：減らない
store.update(p, function(d)
	d.points = 0
end)
local first = nil
for _, e in catalog do
	if not e.owned then
		first = e
		break
	end
end
assert(first, "something to buy")
local r0 = req("exchange", first.id)
assert(not r0.ok and r0.message.key == "exchange.notEnough", "not enough points")
assert(store.get(p).points == 0, "points unchanged")

-- 全品を順に交換する
store.update(p, function(d)
	d.points = total
end)
local bought = 0
for _, e in catalog do
	if not e.owned then
		local before = store.get(p).points
		local r = req("exchange", e.id)
		assert(r.ok, e.id .. " can be exchanged")
		assert(store.get(p).points == before - e.cost, e.id .. " costs exactly the shown points")
		local d = store.get(p)
		if e.kind == "job" then
			assert(d.specialJobs[string.sub(e.id, 5)] == true, e.id .. " unlocks the class")
		else
			assert(d.items[e.id] == true, e.id .. " is added to the items")
		end
		-- 二度目は断る（ポイントも減らない）
		local again = req("exchange", e.id)
		assert(not again.ok and again.message.key == "exchange.owned", e.id .. " cannot be bought twice")
		assert(store.get(p).points == before - e.cost, e.id .. " second attempt costs nothing")
		bought += 1
	end
end
local after = req("exchangeInfo").catalog
for _, e in after do
	assert(e.owned, e.id .. " shows as owned")
end
assert(store.get(p).points >= 0, "points never negative")
print(`交換所 {#catalog} 品のうち {bought} 品を交換`)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ ポイント交換所のテスト OK")
