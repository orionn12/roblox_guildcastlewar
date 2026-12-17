--!strict
-- 11/24：旧「最大陣営と同じ守備兵」から、陣営ごと5人までの補充へ変更。
local R = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local mode = require("@lune/process").args[1] or "fortress"
local rt = Runtime.new({ live = true, privateServerId = "corps-case", jobId = "corps-case" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds = 0.1
config.Symbol.SiegePerSecond = 0
local corps = rt.requireInstance(shared.CorpsRules)
for humans = 0, 21 do
	assert(corps.missing(humans) == math.max(0, 5 - humans), "各陣営を5人まで補う")
end
local locale = rt.requireInstance(shared.Locale)
assert(locale.flagName("A", true, "ja", "tmp_A") == "遠征兵団", "遠征兵団の日本語")
assert(locale.flagName("B", true, "en", "tmp_B") == "Fortress Garrison", "城塞兵団の英語")
assert(corps.mark("tmp_A").symbol ~= corps.mark("tmp_B").symbol, "馬と盾を区別する")
local bridge = rt.requireInstance(common.MatchBridge)
local first = rt:addPlayer("First")
bridge.setMatch("corps-case", {
	matchId = "corps",
	accessCode = "code",
	seed = 42,
	createdAt = rt.baseTime,
	initialOwner = "tmp_B",
	flags = {
		tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
		tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
	},
	members = { [tostring(first.UserId)] = "tmp_A" },
	mercenaries = { [tostring(first.UserId)] = true },
})
rt:runServerScript("Battle")
rt:run(2)
local match = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService)
local combat = rt.requireInstance(common.CombatService)
local function soldiers(id)
	local found = {}
	for _, e in combat.allEntities() do
		if not e.player and e.guildId == id then
			table.insert(found, e)
		end
	end
	return found
end
assert(match.getOwner() == "tmp_B" and #soldiers("tmp_A") == 4 and #soldiers("tmp_B") == 5, "1人＋4兵対城塞5兵")
assert(first:GetAttribute("GuildId") == "tmp_A", "最初の人の所属")
for _, e in soldiers("tmp_A") do
	assert(e.strength == 0.7 and e.model.SoldierCape1.Material == R.Enum.Material.Fabric, "70%と布のマント（#441）")
	assert(
		e.model:GetAttribute("CatalogArmor") and not e.model:FindFirstChild("GuardHelmet") and not e.model:FindFirstChild("SoldierChestBadge"),
		"選定鎧のみ・旧鎧なし（#438）"
	)
end
local function join(name, id, automatic, open)
	local uid = 1001 + #rt.players
	bridge.setTicket(uid, {
		privateServerId = "corps-case",
		guildId = id,
		guildName = name,
		color = { 60, 170, 90 },
		mercenary = not automatic,
		chosen = not automatic,
		automatic = automatic,
		open = open,
	})
	local player = rt:addPlayer(name)
	assert(player.UserId == uid, "参加券の利用者")
	rt:run(1.5) -- 12/2（#457）兵士は1回の調整（0.3秒ごと）で4体まで出すので、そろうまで少し待つ
	return player
end
local merc = join("FortressMerc", "tmp_B", false, true)
assert(merc:GetAttribute("GuildId") == "tmp_B" and #soldiers("tmp_B") == 4, "城主の兵団にも傭兵が入り、兵が減る")
if mode == "expedition" then
	config.Symbol.SiegePerSecond = 100000
	local _, built = match.getMap()
	first.Character:PivotTo(R.CFrame.new(built.symbolPosition + R.Vector3.new(0, 0, 2)))
	combat.graceMovement(first.Character, 20)
	rt:run(1.3)
	config.Symbol.SiegePerSecond = 0
	assert(match.getOwner() == "tmp_A", "遠征兵団が城を取る")
end
local closed = join("Closed", "CLOSED", true, false)
assert(closed:GetAttribute("GuildId") == "CLOSED" and #soldiers("CLOSED") == 4, "非受け入れギルドも補充する")
local open1 = join("OpenOne", "OPEN1", true, true)
assert(open1:GetAttribute("GuildId") == "OPEN1" and first:GetAttribute("GuildId") == "OPEN1", "1つ目は遠征兵団と統合")
assert(#soldiers("tmp_A") == 0 and #soldiers("OPEN1") == 3, "旧兵団の兵は退場し、移籍先を5人まで補充")
if mode == "expedition" then
	assert(match.getOwner() == "OPEN1", "遠征兵団の城主を引き継ぐ")
end
join("OpenTwo", "OPEN2", true, true)
assert(merc:GetAttribute("GuildId") == "OPEN2" and #soldiers("tmp_B") == 0, "城塞兵団を統合する")
assert(match.getOwner() == (if mode == "expedition" then "OPEN1" else "OPEN2"), "城塞兵団の現在の立場を引き継ぐ")
assert(not table.find(match.guildIds(), "tmp_A") and not table.find(match.guildIds(), "tmp_B"), "統合後に元の兵団を残さない")
local third = join("OpenThree", "OPEN3", true, true)
assert(third:GetAttribute("GuildId") == "OPEN3" and #soldiers("OPEN3") == 4, "3つ目は新陣営")
local extras = {}
for index = 1, 4 do
	if index == 4 then
		for _, entity in soldiers("OPEN3") do
			entity.lastAttackedAt = rt.workspace:GetServerTimeNow()
		end
	end
	table.insert(extras, join("Member" .. index, "OPEN3", true, true))
end
-- 交戦中の余剰兵は即消去せず、死亡した時点で補充を止める。
assert(#soldiers("OPEN3") > 0, "被弾直後の兵士は人が増えても即座に消さない")
for _, entity in soldiers("OPEN3") do
	entity.alive = false
	entity.humanoid.Health = 0
end
rt:run(0.8)
assert(#soldiers("OPEN3") == 0, "人5人には兵なし")
rt:removePlayer(extras[4])
rt:removePlayer(extras[3])
rt:run(0.8)
assert(#soldiers("OPEN3") == 2, "人が抜けた分を補う")
local counts = match.humanTeams()
assert(counts.OPEN3 == 3 and counts.OPEN1 == 2 and counts.OPEN2 == 2, "割り振り人数は人だけ")
local keeper = soldiers("OPEN1")[1]
assert(keeper and keeper.model:GetAttribute("Soldier") == true, "補充兵は兵士として識別する")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 兵団/補充/3ギルド/傭兵/人だけの枠/装備/城主継承 " .. mode)
