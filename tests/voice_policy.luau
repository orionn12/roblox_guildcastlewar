--!strict
local Policy = require("../src/shared/VoicePolicy")
local function member(id, guild, alliance, team, mode, eligible)
	return { userId = id, guild = guild, alliance = alliance, team = team, mode = mode or "near", eligible = eligible ~= false }
end
local a = member(1, "a", "pact", "blue")
local b = member(2, "a", "pact", "blue")
local c = member(3, "b", "pact", "blue")
local enemy = member(4, "c", "other", "orange")
local disabled = member(5, "a", "pact", "blue", "near", false)
local roster = { a, b, c, enemy, disabled }
assert(#Policy.recipients(a, roster) == 3, "通常は資格のある相手、自己音声なし")
for _, mode in { "guild", "alliance", "team" } do
	for _, person in roster do
		person.mode = mode
	end
	local listeners = Policy.recipients(a, roster)
	assert(#listeners == (if mode == "guild" then 1 else 2), "主ギルド/同盟/野良含む味方の区別")
	assert(not table.find(listeners, 1) and not table.find(listeners, 4) and not table.find(listeners, 5), "自分/敵/利用不可へ送らない")
end
b.team = "orange"
assert(#Policy.recipients(a, roster) == 1, "所属変更で直ちに対象を外す")
c.mode = "near"
assert(#Policy.recipients(a, roster) == 0, "受け手も同じ声のチャンネルを選ぶ")
a.team = nil
assert(#Policy.recipients(a, roster) == 0, "所属を失った話し手の声を公開しない")
assert(not Policy.valid({}) and not Policy.valid("everyone") and Policy.valid("near"), "不正形式/未知チャンネルを拒否")
print("✓ ボイスの資格・主ギルド/同盟/味方・送受信チャンネル・自己音声/所属変更 OK")
