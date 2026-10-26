-- すべての武器（技）を 1 つずつ実際に使う：実行時エラーが出ない・待ち時間（クールタイム）が入る・
-- 当たる技は敵の体力を減らす／回復の技は味方の体力を戻す。新しい武器を足したときの取りこぼしを見つける
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local V3 = roblox.Vector3
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
rt.requireInstance(shared:FindFirstChild("Net")).setup()
local Weapons = rt.requireInstance(shared:FindFirstChild("Data"):FindFirstChild("Weapons"))
local combat = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("CombatService"))
combat.start({
	canFight = function()
		return true
	end,
	symbolAttackable = function()
		return false
	end,
	symbolPosition = function()
		return nil
	end,
	onSymbolHit = function() end,
	onDeath = function() end,
	guildIndex = function(gid)
		return if gid == "red" then 1 else 2
	end,
})

local failures = {}
local used, hurt, healed = 0, 0, 0
for i, w in Weapons.list do
	-- 使う人・味方・敵を毎回作り直す（前の技の状態異常や設置物の影響を受けないように）
	local user = rt:addPlayer("User" .. i)
	user:LoadCharacterAsync()
	combat.register(user.Character, { player = user, name = "U", guildId = "red", actives = { w.id }, passives = {} })
	local ally = rt:addPlayer("Ally" .. i)
	ally:LoadCharacterAsync()
	combat.register(ally.Character, { player = ally, name = "A", guildId = "red", actives = {}, passives = {} })
	local foe = rt:addPlayer("Foe" .. i)
	foe:LoadCharacterAsync()
	combat.register(foe.Character, { player = foe, name = "F", guildId = "blue", actives = {}, passives = {} })
	local u, a, f = combat.entityOf(user), combat.entityOf(ally), combat.entityOf(foe)
	local base = V3.new(i * 200, 3, -300) -- 武器ごとに離れた場所で（ほかの技の当たりが混ざらない）
	for _, e in { u, a, f } do
		e.protected = false
	end
	u.root.CFrame = roblox.CFrame.new(base)
	local distance = if w.aim == "ground" then w.range else math.min(4, (w.range or 6) * 0.5)
	a.root.CFrame = roblox.CFrame.new(base + V3.new(2, 0, if w.kind == "ground" or w.mechanic == "quick" or w.mechanic == "link" then -distance else -3))
	if w.mechanic == "bless" or w.mechanic == "guard" or w.mechanic == "fast" then
		a.root.CFrame = roblox.CFrame.new(base + V3.new(0, 0, -8))
	end
	f.root.CFrame = roblox.CFrame.new(base + V3.new(0, 0, -distance))
	if w.kind == "place" then
		-- 2026-10-20 会社：罠はキャラの近くに置けない。敵と味方を置き場所から離す
		f.root.CFrame = roblox.CFrame.new(base + V3.new(14, 0, -distance))
		a.root.CFrame = roblox.CFrame.new(base + V3.new(-14, 0, -distance))
	end
	-- 味方は少し減らしておく（回復の技が効いたか分かるように）
	local ah = a.humanoid
	ah.Health = ah.MaxHealth * 0.5
	if w.mechanic == "tornado" then
		combat.damageEntity(u, f, Weapons.byId.sword_slash, 1)
	end
	if w.mechanic == "shadow_pin" then
		f.statuses.root = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 }
	elseif w.mechanic == "word_bind" then
		f.casting = { token = 999, slot = 1, endsAt = rt.workspace:GetServerTimeNow() + 10 }
	end
	local allyBefore, foeBefore = ah.Health, f.humanoid.Health
	rt:run(0.6)
	if w.meteorCount then
		-- 再現可能な散布で、雨の最後の着弾まで確認する。
		math.randomseed(42)
	end
	local ok, why = combat.useSkill(u, 1, V3.new(0, 0, -1), if w.kind == "place" then nil else f.root.CFrame.Position)
	if not ok then
		table.insert(failures, `{w.id}: 使えない（{tostring(why)}）`)
	else
		used += 1
		if (u.cooldowns[1] or 0) <= 0 then
			table.insert(failures, `{w.id}: 待ち時間が入らない`)
		end
	end
	rt:run(math.max(1.5, (w.castTime or 0) + (w.meteorDuration or 0) + (w.meteorFallSeconds or 0) + 1.5))
	if f.humanoid.Health < foeBefore then
		hurt += 1
	elseif (w.damage or 0) > 0 and (w.kind == "melee" or w.kind == "projectile" or w.kind == "ground" or w.kind == "dash") then
		-- 威力のある攻撃の技なのに、正面の近くの敵に当たらなかった
		table.insert(failures, `{w.id}（{w.kind}）: 正面の敵に当たらない`)
	end
	if ah.Health > allyBefore then
		healed += 1
	end
	rt:removePlayer(user)
	rt:removePlayer(ally)
	rt:removePlayer(foe)
	rt:run(0.2)
end
print(`武器 {#Weapons.list} 種：使えた {used}・敵の体力が減った {hurt}・味方が回復した {healed}`)
for _, f in failures do
	print("✗", f)
end
assert(#failures == 0, `{#failures} 種の武器に問題`)
assert(healed >= 1, "at least one healing weapon heals an ally")
assert(hurt >= #Weapons.list / 2, "most attacking weapons hurt an enemy in front")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ すべての武器を使うテスト OK")
