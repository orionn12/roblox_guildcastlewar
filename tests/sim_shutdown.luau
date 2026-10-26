-- 試合中に戦場のサーバーが閉じるとき（設計書 11.10 O-4 の仮決定）：
-- 知らせてロビーへ戻し、それまでのお金・戦績は保存する。試合数・勝敗は数えない。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local process = require("@lune/process")

local base = 1_790_000_000
local snapshot = {
	data = {},
	memory = {
		MatchInfo_v1 = {
			["psid-9"] = {
				expires = base + 3600,
				value = {
					accessCode = "code",
					createdAt = base,
					matchId = "shutdown-test",
					seed = 4242,
					flags = {
						RED001 = { name = "赤", color = { 200, 60, 60 }, open = true, temporary = false },
						BLU001 = { name = "青", color = { 60, 110, 210 }, open = true, temporary = false },
					},
					members = { ["1001"] = "RED001", ["1002"] = "BLU001" },
					mercenaries = {},
				},
			},
		},
	},
}
math.randomseed(9)
local rt = Runtime.new({ live = true, jobId = "battle-9", privateServerId = "psid-9", storeSnapshot = snapshot })
rt:mountProject("battle.project.json")
local closing = false
local closeWrites = {}
local getStore = rt.services.DataStoreService.GetDataStore
rt.services.DataStoreService.GetDataStore = function(service, name)
	local handle = getStore(service, name)
	if name == "PlayerData_v1" then
		local update = handle.UpdateAsync
		handle.UpdateAsync = function(store, key, fn)
			if closing then
				rt.task.wait(0.5) -- 終了保存と移動前保存を実際に重ねる。
				closeWrites[key] = (closeWrites[key] or 0) + 1
			end
			return update(store, key, fn)
		end
	end
	return handle
end
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
local config = rt.requireInstance(shared:FindFirstChild("Config"))
config.LobbyPlaceId = 111
config.BattlePlaceId = 222
rt:runServerScript("Battle")
rt:run(1)
local alice, bob = rt:addPlayer("Alice"), rt:addPlayer("Bob")
rt:run(45)

-- 少し戦う（スタート無敵エリアの外の城内でお金と戦績を作る）
local combat = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("CombatService"))
for _, p in { alice, bob } do
	combat.graceMovement(p.Character, 20)
	p.Character:PivotTo(roblox.CFrame.new(if p == alice then -10 else 10, 3, -20))
end
local V3 = roblox.Vector3
for _ = 1, 200 do
	for _, p in { alice, bob } do
		local other = if p == alice then bob else alice
		local r1 = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		local r2 = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
		if r1 and r2 then
			local d = V3.new(r2.CFrame.Position.X - r1.CFrame.Position.X, 0, r2.CFrame.Position.Z - r1.CFrame.Position.Z)
			if d.Magnitude > 6 then
				r1.CFrame = roblox.CFrame.new(r1.CFrame.Position + d.Unit * math.min(4, d.Magnitude - 5))
			end
			rt:fireServer("UseSkill", p, math.random(1, 6), { dir = if d.Magnitude > 0.1 then d.Unit else V3.new(0, 0, -1), target = r2.CFrame.Position })
		end
	end
	rt:run(0.3, 0.1)
end

-- BindToClose は並行実行される。登録順・逆順の両方で重複保存を検査する。
closing = true
local pending = #rt.bindToClose
for index = 1, #rt.bindToClose do
	local i = if process.args[1] == "reverse" then #rt.bindToClose - index + 1 else index
	local fn = rt.bindToClose[i]
	rt:spawn(function()
		fn()
		pending -= 1
	end)
end
rt:run(30)
assert(pending == 0, "終了処理が制限時間内に完了する")

local notified = false
for _, f in rt:remoteFired("Notify") do
	if type(f.args[1]) == "table" and f.args[1].key == "notify.serverClosing" then
		notified = true
	end
end
assert(notified, "players are told the server is closing")
local sent = {}
for _, t in rt.teleports do
	if t.placeId == 111 then
		for _, n in t.players do
			sent[n] = true
		end
	end
end
assert(sent.Alice and sent.Bob, "players are sent back to the lobby")
for _, p in { alice, bob } do
	local rec = rt.stores.data.PlayerData_v1["u_" .. p.UserId]
	assert(rec and rec.lock == nil, p.Name .. " profile released")
	assert(closeWrites["u_" .. p.UserId] == 1, "並行した終了処理でも保存は一度だけ")
	assert(rec.gold.free > config.Gacha.StarterGold, p.Name .. " keeps gold earned so far (" .. rec.gold.free .. ")")
	assert(rec.stats.matches == 0, p.Name .. " unfinished match is not counted")
end
local dmg = rt.stores.data.PlayerData_v1["u_" .. alice.UserId].stats.damage + rt.stores.data.PlayerData_v1["u_" .. bob.UserId].stats.damage
assert(dmg > 0, "combat stats so far are saved")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 試合中のサーバー終了の統合テスト OK")
