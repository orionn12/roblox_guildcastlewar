--!strict
-- 会社決定 4.3.3〜4.3.5。全判定・設置物の作動回数はサーバーで管理する。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Combat = require(Shared.Combat)
local Loadout = require(Shared.Loadout)
local Rules = require(Shared.SkillRules)
local B = {}
function B.new(h: any): any
	local states: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
	local clocks: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
	local serial = 0
	local function has(e: any, effect: string): boolean
		return Loadout.bonus(e.passives, nil, effect) > 0
	end
	local function live(e: any): boolean
		return e and e.alive and e.humanoid.Health > 0 and h.current(e) and h.canFight()
	end
	local function state(e: any): any
		if not states[e] then
			local key = e.contribution or e
			if not clocks[key] then
				clocks[key] =
					{ created = h.now(), ticks = {}, standAt = -math.huge, heartAt = -math.huge, stealthSeconds = 0, placeActivations = 0, evades = 0 }
			end
			states[e] = {
				clock = clocks[key],
				position = e.root.Position,
				stillAt = h.now(),
				tornado = 0,
				hits = {},
				use = nil,
				lastMove = -math.huge,
				stanceUntil = 0,
				immuneUntil = 0,
				cleanses = {},
			}
		end
		return states[e]
	end
	local function heal(e: any, fraction: number)
		if live(e) then
			h.heal(e, e.humanoid.MaxHealth * fraction, e)
		end
	end
	local function enemies(e: any, center: Vector3, radius: number): { any }
		local result = {}
		for _, a in h.entities() do
			if a ~= e and live(a) and h.enemy(e, a) and (a.root.Position - center).Magnitude <= radius and h.visible(center, a.root.Position) then
				table.insert(result, a)
			end
		end
		return result
	end
	local function controlled(e: any): boolean
		for _, k in { "slow", "root", "stun", "freeze" } do
			if Combat.hasStatus(e.statuses, k, h.now()) then
				return true
			end
		end
		return false
	end
	local function schedule(e: any, count: number, interval: number, fn: (number) -> ())
		local generation = h.generation()
		for i = 1, count do
			task.delay((i - 1) * interval, function()
				if live(e) and generation == h.generation() then
					fn(i)
				end
			end)
		end
	end
	local function status(e: any, a: any, kind: string, duration: number, bypass: boolean?)
		if live(a) then
			h.status(a, { kind = kind, duration = duration, bypassResistance = bypass }, e)
		end
	end
	local function interrupt(e: any, a: any): boolean
		if not a.casting then
			return false
		end
		h.interrupt(a)
		h.interruptCredit(e, a)
		h.note(a, e)
		return true
	end
	local function clearShadow(e: any)
		local s = state(e)
		if s.shadowTarget and states[s.shadowTarget] then
			local a = s.shadowTarget
			if a.controlSources.root and a.controlSources.root.owner == e then
				h.settle(a, h.now())
				a.statuses.root = nil
				a.controlSources.root = nil
				h.movement(a)
			end
		end
		s.shadowTarget = nil
		e.model:SetAttribute("ShadowActive", false)
	end
	local function hide(e: any)
		e.stealthUntil = math.huge
		e.model:SetAttribute("Stealthed", true)
		e.model:SetAttribute("LurkerProtected", has(e, "lurker"))
	end
	local api = {}
	function api.register(e: any)
		state(e)
		e.model:SetAttribute("TrueSight", has(e, "true_sight"))
		e.model:SetAttribute("RunningShot", has(e, "running_shot"))
	end
	function api.immune(attacker: any, target: any, weapon: any?): boolean
		return target.stealthUntil > h.now() and has(target, "lurker") and not has(attacker, "true_sight") and (not weapon or weapon.damageType ~= "magic")
	end
	function api.resistance(e: any, kind: string): number
		if (kind == "darkness" or kind == "blind") and has(e, "true_sight") then
			return 1
		end
		if (kind == "slow" or kind == "root" or kind == "stun") and has(e, "body_evasion") then
			return 0.3
		end
		return 0
	end
	function api.afterStatus(e: any, kind: string)
		local s = state(e)
		if has(e, "indomitable") and h.now() - s.clock.heartAt >= 10 and math.random() < 0.5 then
			s.clock.heartAt = h.now()
			h.settle(e, h.now())
			e.statuses[kind] = nil
			e.controlSources[kind] = nil
			if kind == "poison" then
				e.poison = nil
				e.model:SetAttribute("Poisoned", false)
			end
			heal(e, 0.03)
			h.movement(e)
		end
	end
	function api.before(attacker: any, target: any, w: any, prospective: number?): boolean
		if api.immune(attacker, target, w) then
			return false
		end
		if w.mechanic == "shadow_pin" and controlled(target) then
			return true
		end
		if not w.tickDamage and w.damageType ~= "magic" then
			local chance = math.max(Loadout.bonus(target.passives, nil, "evasion_master"), Loadout.bonus(target.passives, nil, "body_evasion"))
			if chance > 0 and math.random() < chance then
				state(target).clock.evades += 1
				if has(target, "evasion_master") then
					heal(target, 0.03)
				end
				target.contribution.support += math.min(math.max(0, prospective or 0), target.humanoid.Health)
				h.fx({ t = "basicEvade", model = target.model })
				return false
			end
		end
		return true
	end
	function api.modify(attacker: any, target: any, w: any, base: number): number
		if w.tickDamage then
			return base
		end
		if w.mechanic == "snipe" and controlled(target) then
			base *= 6
		end
		-- 11/20 ユーザー決定：暗殺剣は足止め中1.2倍・潜伏中1.2倍（両方なら1.44倍）。旧：足止め中25・潜伏1.5倍
		if w.mechanic == "assassinate" and controlled(target) then
			base *= 1.2
		end
		if w.mechanic == "impale" then
			if w.fromStealth then
				base = 120
			elseif h.now() - state(attacker).lastMove <= 3 then
				base *= 1.5
			end
		end
		if w.fromStealth then
			base *= if w.mechanic == "assassinate" then 1.2 else 1.5
		end
		if w.placement and has(attacker, "placement_quality") then
			base *= 1.2
		end
		return base
	end
	function api.reduce(e: any, amount: number): number
		local s = state(e)
		local before = math.min(amount, e.humanoid.Health)
		if h.now() < s.immuneUntil then
			e.contribution.support += before
			return 0
		end
		if has(e, "swordsman_guard") then
			amount *= 0.8
		end
		if has(e, "assault_stance") and h.now() < s.stanceUntil then
			amount *= 0.5
		end
		if has(e, "last_stand") and e.humanoid.Health >= e.humanoid.MaxHealth * 0.2 and amount >= e.humanoid.Health and h.now() - s.clock.standAt >= 180 then
			s.clock.standAt = h.now()
			s.immuneUntil = h.now() + 2
			h.fx({ t = "companyBuff", model = e.model, kind = "guard", duration = 2 })
			e.contribution.support += math.max(0, before - (e.humanoid.Health - 1))
			return e.humanoid.Health - 1
		end
		e.contribution.support += math.max(0, before - math.min(amount, e.humanoid.Health))
		return amount
	end
	function api.symbolHit(e: any, w: any)
		if not h.current(e) or w.tickDamage or w.damageType == "magic" or w.mechanic == "tornado" then
			return
		end
		-- 2026-10-22 会社：竜巻は1ヒットごとに1段（範囲攻撃で複数に当たればその数だけ）
		local bank = e.skillClock
		if bank and (e.cooldowns[table.find(e.actives, "sword_tornado") or 0] or bank.ready.sword_tornado or 0) <= h.now() then
			bank.tornado = math.min(9, (bank.tornado or 0) + 1)
			e.model:SetAttribute("TornadoCharge", bank.tornado)
		end
	end
	function api.begin(e: any, w: any)
		w.shadowTarget = state(e).shadowTarget
		if w.system == "bow" and not has(e, "running_shot") then
			e.model:SetAttribute("BowDrawUntil", h.now() + w.castTime + 0.5)
		end
		serial += 1
		w.useToken = serial
		w.fromStealth = e.stealthUntil > h.now()
		local combo = w.mechanic == "shadow_pin" or w.mechanic == "assassinate" or w.mechanic == "impale"
		if not combo then
			clearShadow(e)
		end
		if w.mechanic ~= "shadow_step" then
			if w.mechanic ~= "shadow_hide" and w.mechanic ~= "assassinate" and w.mechanic ~= "impale" then
				h.reveal(e)
			end
		end
		state(e).stillAt = h.now()
	end
	function api.received(e: any, w: any, amount: number)
		if amount > 0 and (not w.tickDamage or w.id == "raging_shadow") then
			clearShadow(e)
		end
	end
	function api.moved(e: any, w: any)
		local s = state(e)
		s.lastMove = h.now()
		s.stanceUntil = h.now() + 3
		if has(e, "assault_stance") then
			h.fx({ t = "companyBuff", model = e.model, kind = "guard", duration = 3 })
		end
		if w then
			w.placement = false
		end
	end
	local function shot(e: any, w: any, dir: Vector3)
		h.projectile(e, w, dir)
	end
	local function strike(e: any, w: any, dir: Vector3, range: number, angle: number)
		h.fx({ t = "melee", origin = e.root.Position, dir = dir, range = range, angle = angle, weapon = w.id, guild = e.guildId })
		h.area(e, function(pos: Vector3, r: number)
			return Combat.inArc({ x = e.root.Position.X, z = e.root.Position.Z }, { x = dir.X, z = dir.Z }, { x = pos.X, z = pos.Z }, range, angle, r)
		end, w, e.root.Position)
	end
	local activate: (any) -> ()
	activate = function(p: any)
		if p.removed or not p.basic or p.weapon.mechanic == "decoy" or p.remaining <= 0 or h.now() < (p.nextActivation or 0) or not live(p.owner) then
			return
		end
		p.nextActivation = h.now() + 3.1
		p.remaining -= 1
		state(p.owner).clock.placeActivations += 1
		local e, w, center = p.owner, p.weapon, p.part.Position
		h.fx({ t = "basicTrapReveal", part = p.part, pos = center, master = has(e, "placement_master") })
		if has(e, "placement_comfort") then
			heal(e, 0.01)
		end
		local hit: any = table.clone(w)
		hit.placement = true
		hit.trapRootUntil = h.now() + 3
		hit.kind = "ground"
		local function pulse()
			local radius = w.radius or 5
			h.area(e, function(pos: Vector3, r: number)
				return (pos - center).Magnitude <= radius + r
			end, hit, center)
			h.fx({ t = "burst", pos = center, radius = radius, weapon = w.id, guild = e.guildId })
		end
		if w.mechanic == "bear_trap" then
			schedule(e, 3, 1, function()
				pulse()
			end)
		else
			pulse()
		end
		p.part:SetAttribute("Activations", p.remaining)
		if p.remaining <= 0 then
			h.remove(p)
		end
	end
	function api.damagePlacement(attacker: any, p: any, amount: number): boolean
		if not p.basic or p.weapon.mechanic ~= "decoy" then
			return false
		end
		if attacker.guildId == p.guildId then
			return true
		end
		if p.removed then
			return true
		end
		local dealt = math.min(p.hp, amount)
		p.hp -= dealt
		p.part:SetAttribute("Hp", p.hp)
		attacker.contribution.structureDamage += dealt
		if p.hp <= 0 then
			-- 壊された瞬間だけ一度爆発。罠の作動回数・強化を使わない。
			local center, hit = p.part.Position, table.clone(p.weapon)
			h.remove(p)
			h.area(p.owner, function(pos: Vector3, r: number)
				return (pos - center).Magnitude <= (hit.radius or 5) + r
			end, hit, center)
			h.fx({ t = "burst", pos = center, radius = hit.radius or 5, weapon = hit.id, guild = p.guildId })
		end
		return true
	end
	function api.hit(e: any, a: any, w: any, amount: number)
		if not h.current(e) then
			return
		end
		if w.tickDamage then
			return
		end
		local s = state(e)
		local token = w.useToken or w
		if w.damageType ~= "magic" and w.mechanic ~= "tornado" then
			api.symbolHit(e, w)
		end
		if amount > 0 then
			local hits = s.hits[token]
			if not hits then
				hits = { targets = {}, at = h.now() }
				s.hits[token] = hits
			end
			hits.targets[a] = true
			local n = 0
			for _ in hits.targets do
				n += 1
			end
			if n >= 3 and not hits.healed and has(e, "trample") then
				hits.healed = true
				heal(e, 0.07)
			end
			if a.casting and has(e, "witch_hunt") and math.random() < 0.1 and interrupt(e, a) then
				heal(e, 0.1)
			end
			if has(e, "spreading_poison") and math.random() < 0.1 then
				h.poison(e, a, w)
			end
		end
		if has(e, "buff_thief") and math.random() < 0.3 then
			h.steal(e, a)
		end
		if not live(a) then
			if a.poison then
				for _, owner in h.entities() do
					if
						live(owner)
						and has(owner, "spreading_poison")
						and (owner.root.Position - a.root.Position).Magnitude <= 65
						and h.visible(owner.root.Position, a.root.Position)
					then
						for _, near in enemies(owner, a.root.Position, 5) do
							h.poison(owner, near, w)
						end
					end
				end
			end
			return
		end
		if amount > 0 and states[a] then
			states[a].stillAt = h.now()
		end
		local m = w.mechanic
		if m == "sweep" then
			status(e, a, "slow", 5)
		elseif m == "advance" then
			status(e, a, "root", 1)
		elseif m == "bash" then
			if math.random() < 0.5 then
				status(e, a, "stun", 3)
			end
		elseif m == "howl" then
			if math.random() < 0.6 then
				interrupt(e, a)
			end
			if math.random() < 0.3 then
				status(e, a, "stun", 3)
			end
		elseif m == "wind_cutter" then
			h.knock(a, e.root.Position, 45)
		elseif m == "slam" or m == "earth_split" then
			if math.random() < (if m == "slam" then 0.3 else 0.2) then
				status(e, a, "stun", 3)
			end
			if math.random() < (if m == "slam" then 0.6 else 0.5) then
				status(e, a, "root", 3)
			end
		elseif m == "pull_arrow" then
			local delta = a.root.Position - e.root.Position
			if delta.Magnitude > 0.01 then
				h.move(a, e.root.Position + delta.Unit * 4, false)
			end
			if math.random() < 0.4 then
				status(e, a, "stun", 3)
			end
		elseif m == "charge_arrow" then
			h.knock(a, e.root.Position, 75)
			if math.random() < 0.7 then
				status(e, a, "slow", 3)
			end
		elseif m == "bear_trap" then
			status(e, a, "root", math.max(0, (w.trapRootUntil or (h.now() + 3)) - h.now()))
			if math.random() < 0.1 then -- 2026-10-20 会社：スタンの確率を30%→10%
				status(e, a, "stun", 3)
			end
		elseif m == "ice_trap" then
			if math.random() < 0.5 then
				status(e, a, "freeze", 3)
			end
			status(e, a, "slow", 7)
		elseif m == "blast_trap" then
			local moving = a.humanoid.MoveDirection
			if moving.Magnitude < 0.1 then
				moving = a.root.CFrame.LookVector
			end
			h.knock(a, a.root.Position + moving, 70)
		elseif m == "throw_knife" then
			if math.random() < 0.6 then
				h.poison(e, a, w)
			end
		elseif m == "poison_knife" then
			h.poison(e, a, w)
		elseif m == "shadow_bind" then
			state(e).shadowKind = "shadow_bind"
			state(e).shadowUntil = math.huge
			state(e).shadowTarget = a
			state(e).shadowAt = h.now()
			state(e).shadowOrigin = e.root.Position
			e.model:SetAttribute("ShadowActive", true)
			h.fx({ t = "basicShadowLink", model = e.model, target = a.model })
			status(e, a, "root", 1, true)
		elseif m == "shadow_pin" then
			if controlled(a) then
				status(e, a, "stun", 3, true)
				state(e).pinTarget, state(e).pinUntil = a, h.now() + 3
			end
			h.fx({ t = "basicShadowPin", target = a.model })
		elseif m == "word_bind" then
			interrupt(e, a)
			status(e, a, "silence", 15)
		elseif m == "shadow_step" then
			if h.move(e, a.root.Position - a.root.CFrame.LookVector * 3, true) then
				status(e, a, "root", 3)
				api.moved(e, w)
			end
		end
	end
	function api.execute(e: any, w: any, dir: Vector3, target: Vector3?): boolean
		local m = w.mechanic
		if not m then
			return false
		end
		local s = state(e)
		if w.system == "bow" then
			e.model:SetAttribute("BowDrawUntil", if has(e, "running_shot") then 0 else h.now() + 0.5)
			if m == "barrage" or m == "rapid_shot" then
				local count = w.hitCount or 1
				schedule(e, count, 0.09, function(index)
					local d = dir
					if m == "barrage" then
						-- Each five-arrow volley covers the full fan, with random direction within each band.
						local a = math.rad(-25 + ((index - 1) % math.min(5, count) + math.random()) * (50 / math.min(5, count)))
						d = Vector3.new(dir.X * math.cos(a) - dir.Z * math.sin(a), 0, dir.X * math.sin(a) + dir.Z * math.cos(a))
					end
					shot(e, w, d)
				end)
				return true
			end
			return false
		elseif m == "decoy" then
			local p = h.place(e, w, target or e.root.Position + dir * 10, dir)
			p.basic = true
			p.hp = e.humanoid.MaxHealth * 0.5
			p.maxHp = p.hp
			p.expiresAt = h.now() + 60
			p.part:SetAttribute("Hp", p.hp)
			p.part:SetAttribute("MaxHp", p.hp)
			p.part:SetAttribute("Decoy", true)
			p.part:SetAttribute("WeaponId", w.id)
			h.decoy(p, e)
			return true
		elseif w.kind == "place" and w.system == "trap" then
			local p = h.place(e, w, target or e.root.Position + dir * 10, dir)
			p.basic = true
			p.remaining = if has(e, "placement_quality") then 4 else 2 -- 2026-10-20 会社：作動の回数を1つ減らす（3→2、質アップで5→4）
			p.expiresAt = h.now() + (if has(e, "placement_quality") then 180 else 60)
			p.part:SetAttribute("Activations", p.remaining)
			p.part:SetAttribute("WeaponId", w.id)
			return true
		elseif m == "detonate" then
			for _, p in table.clone(h.placements()) :: { any } do
				if p.owner == e and (p.part.Position - e.root.Position).Magnitude <= 65 then
					activate(p)
				end
			end
			return true
		elseif m == "flash" or m == "advance" or m == "bash" or m == "impale" or m == "assassinate" then
			local a = if w.targetLock
				then w.targetLock.entity
				elseif (m == "assassinate" or m == "impale") and w.shadowTarget and live(w.shadowTarget) and h.canSee(e, w.shadowTarget) and (
					w.shadowTarget.root.Position - e.root.Position
				).Magnitude <= w.range and h.meleeVisible(e.root.Position, w.shadowTarget.root.Position) then w.shadowTarget
				else h.target(e, dir, w.range, w)
			if not a then
				if w.targetLock and (w.targetLock.symbol or w.targetLock.placeable) and (m == "flash" or m == "advance") then
					local pos = w.targetLock.position
					local clearance = (h.symbolRadius or 5) + (if m == "flash" then 4 else 3)
					if not h.move(e, pos + dir * (if m == "flash" then clearance else -clearance), false) then
						return true
					end
					api.moved(e, w)
				end
				local hit: any = table.clone(w)
				if m == "flash" then
					hit.damage = w.damage
				end
				local count = if m == "assassinate" then w.hitCount or 1 else 1
				schedule(e, count, 0.07, function()
					h.directSymbol(e, hit, dir)
					if (m == "assassinate" or m == "impale") and s.shadowTarget == w.shadowTarget then
						clearShadow(e)
					end
				end)
				return true
			end
			if m == "flash" or m == "advance" then
				local delta = a.root.Position - e.root.Position
				local d = if delta.Magnitude > 0.01 then delta.Unit else dir
				local goal = a.root.Position + (if m == "flash" then d * 4 else -d * 3)
				if not h.move(e, goal, false) then
					return true
				end
				api.moved(e, w)
			end
			local hit: any = table.clone(w)
			if m == "flash" then
				hit.damage = w.damage
			end
			local count = if m == "assassinate" then w.hitCount or 1 else 1
			schedule(e, count, 0.07, function()
				if
					live(a)
					and not (w.targetLock and w.targetLock.invalid)
					and (a.root.Position - e.root.Position).Magnitude <= w.range
					and h.visible(e.root.Position, a.root.Position)
				then
					h.damage(e, a, hit, hit.damage)
					if (m == "assassinate" or m == "impale") and s.shadowTarget == w.shadowTarget then
						clearShadow(e)
					end
					h.fx({ t = "melee", origin = e.root.Position, dir = dir, range = 8, angle = 45, weapon = w.id, guild = e.guildId })
				end
			end)
			return true
		elseif m == "wind_cutter" then
			local origin = e.root.Position
			local stretch = w.range / 25
			h.area(e, function(pos: Vector3, r: number)
				local offset = Vector3.new(pos.X - origin.X, 0, pos.Z - origin.Z)
				local along = offset:Dot(dir)
				local compressed = offset - dir * along + dir * (along / stretch)
				return Combat.inArc({ x = 0, z = 0 }, { x = dir.X, z = dir.Z }, { x = compressed.X, z = compressed.Z }, 25, w.angle or 100, r)
			end, w, origin)
			h.fx({ t = "melee", origin = origin, dir = dir, range = w.range, angle = w.angle or 100, lateralRange = 25, weapon = w.id, guild = e.guildId })
			return true
		elseif m == "tornado" or m == "earth_split" then
			local count = if m == "tornado" then (w.hitCount or 1) else 1
			if m == "tornado" then
				s.tornado = 0
				if e.skillClock then
					e.skillClock.tornado = 0
				end
				e.model:SetAttribute("TornadoCharge", 0)
			end
			schedule(e, count, 0.025, function()
				local o = e.root.Position
				local ending = o + dir * w.range
				local ray = h.raycast(o, ending - o)
				if ray then
					ending = ray.Position
				end
				h.area(e, function(pos: Vector3, r: number)
					return Combat.segmentDistance({ x = o.X, z = o.Z }, { x = ending.X, z = ending.Z }, { x = pos.X, z = pos.Z }) <= r + 3
				end, w, o)
				h.fx({
					t = "basicLine",
					from = o,
					to = ending,
					kind = m,
				})
			end)
			return true
		elseif m == "slam" then
			strike(e, w, dir, w.range, 360)
			return true
		elseif m == "throw_knife" then
			local count = w.hitCount or 1
			for i = 1, count do
				local a = math.rad(if i == 1 then 0 elseif i % 2 == 0 then -12 * math.floor(i / 2) else 12 * math.floor(i / 2))
				shot(e, w, Vector3.new(dir.X * math.cos(a) - dir.Z * math.sin(a), 0, dir.X * math.sin(a) + dir.Z * math.cos(a)))
			end
			return true
		elseif m == "poison_impact" then
			for _, a in enemies(e, e.root.Position, 65) do
				if a.poison and h.canSee(e, a) then
					h.damage(e, a, w, w.damage)
					h.fx({ t = "burst", pos = a.root.Position, radius = 5, weapon = w.id, guild = e.guildId })
					h.fx({ t = "basicPoisonImpact", pos = a.root.Position })
					for _, near in enemies(e, a.root.Position, 5) do
						h.poison(e, near, w)
					end
				end
			end
			return true
		elseif m == "shadow_hide" then
			hide(e)
			s.position = e.root.Position
			return true
		elseif
			m == "shadow_step"
			and s.pinTarget
			and live(s.pinTarget)
			and h.canSee(e, s.pinTarget)
			and h.now() < (s.pinUntil or 0)
			and Combat.hasStatus(s.pinTarget.statuses, "stun", h.now())
			and (s.pinTarget.root.Position - e.root.Position).Magnitude <= w.range
			and h.visible(e.root.Position, s.pinTarget.root.Position)
		then
			local a = s.pinTarget
			if h.move(e, a.root.Position - a.root.CFrame.LookVector * 3, true) then
				status(e, a, "root", 3)
				api.moved(e, w)
			end
			return true
		elseif m == "shadow_world" then
			s.fieldUntil = h.now() + 5
			s.fieldOrigin = e.root.Position
			e.model:SetAttribute("DarkFieldUntil", s.fieldUntil)
			for _, a in h.entities() do
				if live(a) and Rules.inField(e.root.Position, a.root.Position) and h.visible(e.root.Position, a.root.Position) then
					if h.enemy(e, a) then
						a.model:SetAttribute("LightFieldUntil", 0)
						if not has(a, "true_sight") then
							status(e, a, "darkness", 5)
						end
					else
						h.settle(a, h.now())
						a.statuses.blind = nil
						a.controlSources.blind = nil
						a.model:SetAttribute("Blinded", false)
					end
				end
			end
			if has(e, "lurker") or table.find(e.actives, "stealth_hide") then
				hide(e)
			end
			h.fx({ t = "basicDarkField", model = e.model, pos = e.root.Position, radius = Rules.FieldRadius, duration = 5, guild = e.guildId })
			return true
		end
		return false
	end
	function api.tick(e: any)
		if not live(e) then
			clearShadow(e)
			return
		end
		local t, s = h.now(), state(e)
		local dt = math.clamp(t - (s.lastTick or t), 0, 1)
		if e.stealthUntil > t then
			s.clock.stealthSeconds += dt
		end
		local moving = (e.root.Position - s.position).Magnitude > 0.1
		if moving then
			s.stillAt = t
			if not has(e, "shadow_movement") then
				h.reveal(e)
				clearShadow(e)
			end
		end
		s.position = e.root.Position
		local function due(key: string, seconds: number): boolean
			local at = s.clock.ticks[key] or s.clock.created + seconds
			if t < at then
				return false
			end
			s.clock.ticks[key] = t + seconds
			return true
		end
		if e.casting then
			s.stillAt = t
		end
		if has(e, "lurker") and not e.casting and e.stealthUntil <= t and t - s.stillAt >= 10 then
			hide(e)
		end
		if has(e, "breathing") and due("breath", 10) then
			heal(e, 0.03)
		end
		-- 瞑想（2026-10-20 会社）：その場で止まり、攻撃を受けず、自分も技を使っていない状態が
		-- 5秒続いてから回復が始まる。stillAt は移動・技の使用・被弾のたびに更新される
		if has(e, "meditation") and not moving and t - s.stillAt >= 5 then
			if due("meditate", 1) then
				heal(e, 0.01)
			end
		end
		if has(e, "shadow_power") and e.stealthUntil > t and due("shadowRegen", 1) then
			heal(e, 0.01)
		end
		if has(e, "intimidation") and due("intimidate", 30) then
			local w = { id = "passive_intimidation", damage = 0, damageType = "physical_ranged", element = "none", mechanic = "intimidate" }
			for _, a in enemies(e, e.root.Position, 10) do
				if api.before(e, a, w) then
					if math.random() < 0.3 then
						status(e, a, "root", 3)
					end
					if math.random() < 0.3 then
						interrupt(e, a)
					end
				end
			end
			h.fx({ t = "basicIntimidate", pos = e.root.Position, radius = 10 })
		end
		if s.shadowTarget then
			local a = s.shadowTarget
			if
				not live(a)
				or t >= (s.shadowUntil or math.huge)
				or not h.visible(e.root.Position, a.root.Position)
				or (a.root.Position - e.root.Position).Magnitude > 60
				or (not has(e, "shadow_movement") and (e.root.Position - s.shadowOrigin).Magnitude > 0.2)
			then
				clearShadow(e)
			else
				if s.shadowKind == "shadow_bind" then
					status(e, a, "root", 1, true)
				end
				if s.shadowKind == "shadow_bind" and has(e, "raging_shadow") and t - (s.shadowAt or t) >= 3 then
					s.shadowAt = t
					h.damage(e, a, { id = "raging_shadow", damageType = "magic", element = "dark", damage = 10, tickDamage = true }, 10)
				end
			end
		end
		if e.model:GetAttribute("DarkFieldUntil") == 0 then
			s.fieldUntil = 0
		end
		if t < (s.fieldUntil or 0) then
			local origin = s.fieldOrigin or e.root.Position
			for _, a in enemies(e, origin, Rules.FieldRadius * 1.5) do
				if Rules.inField(origin, a.root.Position) and not has(a, "true_sight") then
					status(e, a, "darkness", math.max(0.01, s.fieldUntil - t))
				end
			end
		end
		if has(e, "poison_master") then
			for _, a in h.entities() do
				if live(a) and a.poison and not h.enemy(e, a) and (a.root.Position - e.root.Position).Magnitude <= 10 then
					s.cleanses[a] = s.cleanses[a] or t + 3
					if t >= s.cleanses[a] then
						a.poison = nil
						a.model:SetAttribute("Poisoned", false)
						s.cleanses[a] = nil
						e.contribution.support += 3
						h.note(a, e)
					end
				else
					s.cleanses[a] = nil
				end
			end
		end
		local count = 0
		for _, p in table.clone(h.placements()) :: { any } do
			if p.owner == e and p.basic and not p.removed and p.weapon.mechanic ~= "decoy" then
				if has(e, "raging_placements") and t - (p.ragedAt or s.clock.created) >= 20 then
					p.ragedAt = t
					activate(p)
				else
					for _, a in enemies(e, p.part.Position, p.weapon.radius or 5) do
						if not a.protected then
							activate(p)
							break
						end
					end
				end
				if not p.removed then
					count += 1
				end
			end
		end
		if has(e, "placement_comfort") and due("comfort", 10) then
			heal(e, 0.01 * count)
		end
		for token, record in s.hits do
			if t - record.at > 15 then
				s.hits[token] = nil
			end
		end
		s.lastTick = t
	end
	function api.checkLinkDistance(e: any)
		local s = states[e]
		if s and s.shadowTarget and (not live(s.shadowTarget) or (s.shadowTarget.root.Position - e.root.Position).Magnitude > 60) then
			clearShadow(e)
		end
	end
	function api.poisonInterval(e: any): number
		for _, owner in h.entities() do
			if
				live(owner)
				and h.enemy(owner, e)
				and has(owner, "poison_master")
				and (owner.root.Position - e.root.Position).Magnitude <= 65
				and h.visible(owner.root.Position, e.root.Position)
			then
				return 1
			end
		end
		return 10
	end
	function api.metrics(contribution: any): any
		local c = clocks[contribution]
		return { stealthSeconds = if c then c.stealthSeconds else 0, placeActivations = if c then c.placeActivations else 0, evades = if c then c.evades else 0 }
	end
	function api.clear()
		table.clear(states)
		table.clear(clocks)
	end
	return api
end
return B
