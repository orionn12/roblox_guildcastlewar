-- Dispersed meteor rain: delayed impacts, independent positions, cast cancellation and round cleanup.
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")

local rt = Runtime.new()
rt:mountProject("battle.project.json")
local running, started = true, false
local fxOffset = 0

local function setup()
	math.randomseed(42)
	local shared = rt.game:GetService("ReplicatedStorage").Shared
	rt.requireInstance(shared.Net).setup()
	local weapons = rt.requireInstance(shared.Data.Weapons)
	local combat = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.CombatService)
	running = true
	combat.clearAll()
	for _, old in combat.allEntities() do
		combat.unregister(old.model)
		old.model:Destroy()
	end
	fxOffset = #rt:remoteFired("Fx")
	if not started then
		started = true
		combat.start({
			canFight = function()
				return running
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
	end
	local function entity(name, guild, position, kit)
		local player = rt:addPlayer(name)
		player:LoadCharacterAsync()
		player.Character:PivotTo(roblox.CFrame.new(position))
		local e = combat.register(player.Character, { player = player, name = name, guildId = guild, actives = kit or {}, passives = {}, noProtection = true })
		e.humanoid.MaxHealth = 2000
		e.humanoid.Health = 2000
		return e
	end
	local center = roblox.Vector3.new(0, 3, -weapons.byId.gstaff_meteor.range)
	local caster = entity("Caster", "red", roblox.Vector3.new(0, 3, 0), { "gstaff_meteor" })
	local foe = entity("Foe", "blue", center)
	local ally = entity("Ally", "red", center)
	local far = entity("Far", "blue", center + roblox.Vector3.new(40, 0, 0))
	return rt, combat, weapons, caster, foe, ally, far, center, function(value)
		running = value
	end
end

local function meteors(rt)
	local out = {}
	for i, event in rt:remoteFired("Fx") do
		if i > fxOffset and event.args[1].t == "meteor" then
			table.insert(out, event.args[1])
		end
	end
	return out
end

do
	local rt, combat, weapons, caster, foe, ally, far, center = setup()
	local w = weapons.byId.gstaff_meteor
	assert(w.castTime == 9 and w.cooldown == 10 and w.mct == 50, "詠唱9（12/4ユーザー）・CT10・MCT50")
	caster.cooldowns[1] = rt.workspace:GetServerTimeNow() - w.mct
	assert(combat.useSkill(caster, 1, nil, center), "meteor starts casting")
	rt:run(w.castTime - 0.1)
	assert(#meteors(rt) == 0 and foe.humanoid.Health == 2000, "no meteors or damage before the cast finishes")
	rt:run(0.2)
	assert(#meteors(rt) == 1 and foe.humanoid.Health == 2000, "first meteor falls before dealing impact damage")
	local config = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Config)
	rt:run(w.meteorDuration + w.meteorFallSeconds + 2 * config.CompanyCombat.MeteorHitInterval + 0.2)
	local impacts = meteors(rt)
	assert(#impacts == 6, "MCT満杯で隕石6個")
	local distinct = false
	for _, impact in impacts do
		assert((impact.pos - center).Magnitude <= w.radius - w.meteorImpactRadius + 0.01, "impact area stays inside the advertised radius")
		assert(impact.radius == w.meteorImpactRadius, "each meteor uses its small impact area")
		if (impact.pos - impacts[1].pos).Magnitude > 0.1 then
			distinct = true
		end
	end
	assert(distinct, "meteors scatter rather than hitting the same point")
	assert(foe.humanoid.Health < 2000, "nearby enemy can be hit")
	assert(ally.humanoid.Health == 2000 and far.humanoid.Health == 2000, "allies and out-of-range enemies are safe")
	assert(caster.contribution.damage == 2000 - foe.humanoid.Health, "contribution counts actual impact damage only")
	local pulses = 0
	for i, event in rt:remoteFired("Fx") do
		local hit = event.args[1]
		if i > fxOffset and hit.t == "hit" and hit.weapon == "gstaff_meteor" then
			assert(hit.amount == 20, "隕石1個は20ダメージの3連続攻撃")
			pulses += 1
		end
	end
	assert(pulses > 0 and pulses % 3 == 0, "each landed meteor applies three separate damage pulses")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end

do
	local rt, combat, weapons, caster, foe, _, _, center = setup()
	assert(combat.useSkill(caster, 1, nil, center), "interruptible meteor starts")
	combat.damageEntity(foe, caster, weapons.byId.sword_slash, 1)
	rt:run(14)
	assert(#meteors(rt) == 0 and foe.humanoid.Health == 2000, "interrupted cast never schedules meteor rain")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end

do
	local rt, combat, weapons, caster, foe, _, _, center, setRunning = setup()
	assert(combat.useSkill(caster, 1, nil, center), "meteor starts before round end")
	rt:run(weapons.byId.gstaff_meteor.castTime + 0.1)
	assert(#meteors(rt) == 1, "first meteor is in flight")
	setRunning(false)
	combat.clearAll()
	setRunning(true) -- Even if a new round starts immediately, old timers must stay cancelled.
	rt:run(6)
	assert(#meteors(rt) == 1 and foe.humanoid.Health == 2000, "cleared rain cannot damage or resume in a new round")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end

print("PASS meteor rain: cast timing, scattered impacts, actual damage, interruption and round cleanup")
