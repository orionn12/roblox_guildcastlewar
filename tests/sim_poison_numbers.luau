--!strict
-- 小数の毒ダメージを実際の演出へ渡し、表示だけを整数にする。
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local p = rt:addPlayer("PoisonNumbers")
p:LoadCharacterAsync()
local ctx = rt:createClient(p)
rt:require(ctx, rep.ClientCommon.Fx).start()
for _, amount in { 0, 0.2, 1.0000000002, 1.3, 1.6, 2.75, 13, 130.0000000002 } do
	local folder = rt.workspace.LocalFx
	for _, item in folder:GetChildren() do
		item:Destroy()
	end
	net.event("Fx"):FireClient(p, { t = "hit", pos = R.Vector3.new(0, 4, 0), amount = amount, tick = true })
	local text = nil
	for _, item in folder:GetDescendants() do
		if item:IsA("TextLabel") then
			text = item.Text
		end
	end
	print("毒表示", amount, text)
	assert(text == tostring(if amount > 0 then math.max(1, math.floor(amount + 0.5)) else 0), "小数誤差を出さず、1未満も0にしない")
end
-- 実際の毒ナイフ→毒の達人の1秒刻み→ポイズンインパクトでも、数値は保持する。
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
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
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local caster = combat.register(p.Character, { player = p, guildId = "A", actives = {}, passives = { "dagger_p2" }, noProtection = true })
local victimPlayer = rt:addPlayer("PoisonTarget")
victimPlayer:LoadCharacterAsync()
local target = combat.register(victimPlayer.Character, { player = victimPlayer, guildId = "B", actives = {}, passives = {}, noProtection = true })
local direction = R.Vector3.new(0, 0, -1)
caster.root.CFrame = R.CFrame.new(0, 4, -100)
target.root.CFrame = R.CFrame.new(0, 4, -106)
for _, maxHP in { 101, 130, 275, 1300 } do
	combat.clearAll()
	target.humanoid.MaxHealth, target.humanoid.Health = maxHP, maxHP
	caster.actives, caster.cooldowns, caster.gcdUntil = { "dagger_poison" }, {}, 0
	assert(combat.useSkill(caster, 1, direction), "毒ナイフを使う")
	rt:run(0.8)
	assert(target.poison and target.poison.damage == maxHP * 0.01, "毒の最大HP1%計算は不変")
	local oldHP = target.humanoid.Health
	rt:run(0.7)
	local decrease = oldHP - target.humanoid.Health
	assert(math.abs(decrease - maxHP * 0.01) < 0.001, "毒の達人の1秒刻みで実HPは元の小数のまま減る")
	local tick = nil
	for _, event in rt:remoteFired("Fx") do
		if event.args[1].t == "hit" and event.args[1].tick then
			tick = event.args[1]
		end
	end
	assert(tick, "実際の毒ダメージが演出へ届く")
	print("毒の実経路", maxHP, tick.amount, decrease)
	caster.actives, caster.cooldowns, caster.gcdUntil = { "dagger_impact" }, {}, 0
	assert(combat.useSkill(caster, 1, direction), "ポイズンインパクトを使う")
	rt:run(0.8)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 毒の小数表示を整数にする")
