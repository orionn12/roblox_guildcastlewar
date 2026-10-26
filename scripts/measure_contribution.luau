--!strict
-- 承認済み係数を生成済みの城で測る。固定距離・継続被弾の上限比較で、実戦の順位ではない。
local Runtime = require("../tests/sim/Runtime")
local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game:GetService("ReplicatedStorage").Shared
rt.requireInstance(shared.Net).setup()
local Jobs = rt.requireInstance(shared.Data.Jobs)
local Weapons = rt.requireInstance(shared.Data.Weapons)
local Armors = rt.requireInstance(shared.Data.Armors)
local Loadout = rt.requireInstance(shared.Loadout)
local Progression = rt.requireInstance(shared.Progression)
local combat = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.CombatService)
local mapGen = rt.requireInstance(shared.MapGen)
local geometry = rt.requireInstance(shared.MapGeometry)
local map = mapGen.generate(42)
local built = rt.requireInstance(rt.game:GetService("ServerScriptService").Battle.MapBuilder).build(map)
local benchCell = nil
for _, cell in map.cells do
	if cell.feature == "hall" then
		benchCell = cell
		break
	end
end
assert(benchCell, "城内の大部屋で測定")
local centerX, centerZ = geometry.cellCenter(built.dims, benchCell.x, benchCell.y)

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
local owned = {}
for _, w in Weapons.list do
	owned[w.id] = true
end
for _, a in Armors.list do
	owned[a.id] = true
end
local rows = {}
for _, job in Jobs.list do
	local kit = Jobs.starterKits[job.id] or Loadout.autoFill(job.id, nil, owned)
	for _, count in { 1, 5 } do
		math.randomseed(42)
		combat.clearAll()
		local players = {}
		local function spawn(name, guild, pos, weapons, armors)
			local player = rt:addPlayer(name)
			table.insert(players, player)
			player:LoadCharacterAsync()
			player.Character:PivotTo(roblox.CFrame.new(pos))
			local e = combat.register(player.Character, {
				player = player,
				name = name,
				guildId = guild,
				weapons = weapons or {},
				armors = armors or {},
				noProtection = true,
			})
			e.root.Anchored = true
			e.humanoid.MaxHealth = 1000000
			e.humanoid.Health = 1000000
			return e
		end
		local origin = roblox.Vector3.new(centerX, 3, centerZ)
		local target = origin + roblox.Vector3.new(0, 0, -4)
		local caster = spawn("Bench_" .. job.id, "red", origin, kit.weapons, kit.armors)
		local allies = {}
		for i = 1, count do
			local offset = roblox.Vector3.new((i - 1) % 3 - 1, 0, math.floor((i - 1) / 3))
			spawn("Enemy_" .. i, "blue", target + offset)
			local ally = spawn("Ally_" .. i, "red", target + offset)
			ally.humanoid.MaxHealth = ally.stats.maxHp
			ally.humanoid.Health = ally.stats.maxHp
			table.insert(allies, ally)
		end
		local casts = 0
		for _ = 1, 1200 do
			-- 射程と移動の差を除いた上限比較。味方は外部被弾を受け続ける前提で回復余地を作る。
			combat.graceMovement(caster.model, 1)
			caster.root.CFrame = roblox.CFrame.new(origin)
			for _, ally in allies do
				ally.humanoid.Health = ally.humanoid.MaxHealth / 2
			end
			for slot = 1, #kit.weapons do
				if combat.useSkill(caster, slot, roblox.Vector3.new(0, 0, -1), target) then
					casts += 1
					break
				end
			end
			rt:run(0.1, 0.1)
		end
		local c = caster.contribution
		local row = {
			job = job.id,
			name = job.name,
			targets = count,
			seconds = 120,
			castleSeed = 42,
			cell = { benchCell.x, benchCell.y },
			healScenario = "each ally stays at half of normal max HP",
			kit = kit.weapons,
			starter = table.find(Jobs.starterChoices, job.id) ~= nil,
			casts = casts,
			damage = math.floor(c.damage),
			support = math.floor(c.support),
			score = Progression.contribution(c),
		}
		table.insert(rows, row)
		print(serde.encode("json", row))
		for _, p in players do
			combat.unregister(p.Character)
			rt:removePlayer(p)
		end
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
fs.writeDir("build")
fs.writeFile("build/contribution_20261010.json", serde.encode("json", rows, true))
fs.writeFile("build/weapon_metrics_20261010.json", serde.encode("json", Weapons.list, true))
