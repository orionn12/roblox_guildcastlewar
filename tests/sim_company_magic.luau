--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local weapons = rt.requireInstance(shared.Data.Weapons)
local C = rt.requireInstance(shared.Config).CompanyCombat
local V = roblox.Vector3
local dir = V.new(0, 0, -1)
local origin = V.new(0, 4, -100)
local symbolEnabled, symbolDamage = false, 0
local symbolPosition = origin + V.new(10, 0, -20)
combat.start({
	canFight = function()
		return true
	end,
	symbolAttackable = function()
		return symbolEnabled
	end,
	symbolPosition = function()
		return if symbolEnabled then symbolPosition else nil
	end,
	onSymbolHit = function(_, damage)
		symbolDamage += damage
	end,
	onDeath = function() end,
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local function entity(name, guild, pos)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	p.Character:PivotTo(roblox.CFrame.new(pos))
	local e = combat.register(p.Character, { player = p, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true })
	e.humanoid.MaxHealth = 2000
	e.humanoid.Health = 2000
	return e
end
local caster = entity("Mage", "A", origin)
local inner = entity("Inner", "B", origin + dir * 40)
local outer = entity("Outer", "B", origin + dir * 52)
local function prepare(id)
	combat.clearAll()
	caster.actives = { id }
	caster.cooldowns = {}
	caster.gcdUntil = 0
	for _, e in combat.allEntities() do
		e.humanoid.Health = e.humanoid.MaxHealth
	end
end
local function countFx(kind, offset)
	local count = 0
	for i, event in rt:remoteFired("Fx") do
		if i > (offset or 0) and event.args[1].t == kind then
			count += 1
		end
	end
	return count
end
prepare("staff_missile")
caster.cooldowns[1] = rt.workspace:GetServerTimeNow() - 7
local offset = #rt:remoteFired("Fx")
assert(combat.useSkill(caster, 1, dir))
rt:run(1.2)
assert(countFx("proj", offset) == 7, "MCT満杯は7発、クライアント申告で増やせない")
prepare("gstaff_meteor")
caster.cooldowns[1] = rt.workspace:GetServerTimeNow() - weapons.byId.gstaff_meteor.mct
offset = #rt:remoteFired("Fx")
assert(combat.useSkill(caster, 1, dir))
rt:run(15.2)
assert(countFx("meteor", offset) == 6 and inner.humanoid.Health == 1640, "隕石6個、それぞれ20ダメージ×3回")
prepare("gstaff_quake")
assert(combat.useSkill(caster, 1, dir))
rt:run(15.2)
assert(math.abs(inner.humanoid.Health - 1800) < 0.01, "中心は低20×10回")
assert(math.abs(outer.humanoid.Health - 1900) < 0.01, "外側は最低10×10回")
prepare("gstaff_thunder")
local extra1 = entity("Extra1", "B", origin + V.new(8, 0, -20))
local extra2 = entity("Extra2", "B", origin + V.new(-8, 0, -20))
offset = #rt:remoteFired("Fx")
assert(combat.useSkill(caster, 1, dir))
-- 2026-10-20 会社：10連打はとても速く、1体につき1本の雷として見せる。選んだら画面の外へ逃げても全部当たる
rt:run(weapons.byId.gstaff_thunder.castTime + 0.15)
local homes = {}
for _, e in { inner, outer, extra1, extra2 } do
	homes[e] = e.root.CFrame
	combat.graceMovement(e.model, 5)
	e.root.CFrame = roblox.CFrame.new(e.root.CFrame.Position + V.new(0, 0, 400))
end
rt:run(1.5)
assert(countFx("companyLightning", offset) == 3, "3体に1本ずつの雷")
local damaged, damage = 0, 0
for _, e in { inner, outer, extra1, extra2 } do
	if e.humanoid.Health < 2000 then
		damaged += 1
		assert(e.humanoid.Health == 1850, "1体あたり15×10回")
	end
	damage += 2000 - e.humanoid.Health
end
assert(damaged == 3 and damage == 450, "ランダムな3体だけ")
for e, home in homes do
	combat.graceMovement(e.model, 5)
	e.root.CFrame = home
end
extra1.root.CFrame = roblox.CFrame.new(extra1.root.CFrame.Position + V.new(0, 0, 400))
extra2.root.CFrame = roblox.CFrame.new(extra2.root.CFrame.Position + V.new(0, 0, 400))
prepare("gstaff_water")
assert(combat.useSkill(caster, 1, dir))
rt:run(4.2)
local hp = inner.humanoid.Health
assert(hp == 1910 and outer.humanoid.Health == 1910, "水流は貫通して各対象へ90（12/4ユーザー）")
inner.root.CFrame = roblox.CFrame.new(origin + dir * 28)
rt:run(1)
assert(inner.humanoid.Health == hp, "水流内で動いても多重命中しない")
prepare("gstaff_explosion")
local oldChance = C.ExecuteChance
C.ExecuteChance = 1
offset = #rt:remoteFired("Fx")
local before = caster.contribution.damage
assert(combat.useSkill(caster, 1, dir))
rt:run(4.2)
assert(caster.contribution.damage - before == 2000, "即死の貢献も実際に減ったHPだけ")
for i, event in rt:remoteFired("Fx") do
	local d = event.args[1]
	if i > offset and d.t == "cast" then
		-- 12/4ユーザー：大魔法の魔法陣は自分が使っても見える。魔法陣は使う人の足元に出し、狙われた敵の所には出さない
		assert(
			typeof(d.pos) == "Vector3" and (d.pos - caster.root.CFrame.Position).Magnitude < 1 and d.radius == nil,
			"狙われた敵への予告印なし（魔法陣は使う人の足元）"
		)
	end
end
C.ExecuteChance = oldChance
prepare("staff_fireball")
local chance = C.BurnChance
C.BurnChance = 1
local burnTarget = entity("BurnTarget", "B", origin + V.new(15, 0, -15))
burnTarget.humanoid.MaxHealth = 240
burnTarget.humanoid.Health = 240
combat.damageEntity(caster, burnTarget, weapons.byId.staff_fireball, 1)
rt:run(30.6)
assert(math.abs(burnTarget.humanoid.Health - (239 - 24)) < 0.01, "火傷は30秒・3秒ごと1%、端数も捨てない")
C.BurnChance = chance
combat.clearAll()
for _, e in combat.allEntities() do
	if e ~= caster then
		combat.graceMovement(e.model, 60)
		e.root.CFrame = roblox.CFrame.new(origin + V.new(200, 0, 0))
	end
end
local offAxis = entity("OffAxis", "B", origin + V.new(7, 0, -20))
caster.actives = { "gstaff_explosion" }
caster.cooldowns = {}
caster.gcdUntil = 0
caster.statuses = { blind = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 } }
assert(not combat.useSkill(caster, 1, dir), "blind selection angle is halved")
assert(offAxis.humanoid.Health == 2000, "視界制限中の15度より外は指定しない")
caster.statuses = {}
caster.cooldowns = {}
caster.gcdUntil = 0
local oldExecute = C.ExecuteChance
C.ExecuteChance = 0
assert(combat.useSkill(caster, 1, dir))
rt:run(4.2)
assert(offAxis.humanoid.Health == 1900, "視界が戻れば通常の方向補助（エクスプロージョンは100。12/4ユーザー）")
C.ExecuteChance = oldExecute
combat.graceMovement(offAxis.model, 60)
offAxis.root.CFrame = roblox.CFrame.new(origin + V.new(200, 0, 0))
symbolEnabled = true
caster.statuses = { blind = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 } }
caster.cooldowns, caster.gcdUntil = {}, 0
assert(not combat.useSkill(caster, 1, dir), "blind symbol selection angle is halved")
assert(symbolDamage == 0, "象徴も15度より外は指定しない")
caster.statuses = {}
caster.cooldowns, caster.gcdUntil = {}, 0
C.ExecuteChance = 1
assert(combat.useSkill(caster, 1, dir))
rt:run(4.2)
assert(symbolDamage == 100, "象徴には即死が効かず通常の威力だけ（100）")
C.ExecuteChance = oldExecute
combat.clearAll()
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("新魔法：6発・地震10波/内外威力・雷3体×10回・水流貫通/単発・即死/実貢献・火傷30秒 OK")
