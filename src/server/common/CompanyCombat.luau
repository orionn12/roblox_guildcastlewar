--!strict
-- 会社決定の魔法・祈り・聖書。判定と時間管理はすべてサーバー側。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Combat = require(Shared.Combat)
local Loadout = require(Shared.Loadout)
local Weapons = require(Shared.Data.Weapons)
local Rules = require(Shared.SkillRules)
local C = Config.CompanyCombat
local Company = {}
function Company.new(h: any): any
	local states: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
	local clocks: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
	local function state(e: any): any
		if not states[e] then
			local identity = e.contribution or e
			if not clocks[identity] then
				clocks[identity] = { created = h.now(), ticks = {}, shieldAt = -math.huge, mirrorAt = 0, crisisAt = 0 }
			end
			states[e] = { created = h.now(), clock = clocks[identity], shieldUntil = 0, links = {}, linkId = 0, buffs = {}, fast = false, resets = {} }
		end
		return states[e]
	end
	local function has(e: any, effect: string): boolean
		return Loadout.bonus(e.passives, nil, effect) > 0
	end
	local function valid(e: any): boolean
		return e.alive and h.current(e) and h.canFight()
	end
	local function allies(e: any, center: Vector3, radius: number): { any }
		local result = {}
		for _, a in h.entities() do
			if valid(a) and not h.enemy(e, a) and (a.root.Position - center).Magnitude <= radius and h.visible(center, a.root.Position) then
				table.insert(result, a)
			end
		end
		return result
	end
	local function selectTarget(e: any, dir: Vector3, friendly: boolean, range: number, w: any?): any
		if w and w.targetLock then
			return w.targetLock.entity
		end
		local best, angle = nil, math.huge
		for _, a in h.entities() do
			if a ~= e and valid(a) and h.enemy(e, a) ~= friendly and (friendly or h.canSee(e, a)) then
				local delta = a.root.Position - e.root.Position
				local distance = delta.Magnitude
				local turn = Combat.angleBetween({ x = dir.X, z = dir.Z }, { x = delta.X, z = delta.Z })
				local impaired = Combat.hasStatus(e.statuses, "blind", h.now()) or Combat.hasStatus(e.statuses, "darkness", h.now())
				local limit = Rules.angle(range, impaired)
				if distance <= range and turn <= limit and turn < angle and h.visible(e.root.Position, a.root.Position) then
					best, angle = a, turn
				end
			end
		end
		return best
	end
	local function reset(e: any, slot: number)
		e.cooldowns[slot] = h.now()
		state(e).resets[slot] = h.now()
		h.cooldown(e, slot)
	end
	local function heal(e: any, target: any, amount: number)
		if not valid(e) or not valid(target) then
			return
		end
		local bonus = if h.now() < e.damageBuffUntil then e.damageBuff else 0
		local missing = math.max(0, target.humanoid.MaxHealth - target.humanoid.Health)
		local extra = math.max(0, math.min(missing, amount * (1 + bonus)) - math.min(missing, amount))
		h.heal(target, amount * (1 + bonus), e)
		if extra > 0 and e.damageBuffOwner then
			e.damageBuffOwner.contribution.support += extra
			h.note(e, e.damageBuffOwner)
		end
	end
	local function schedule(e: any, count: number, interval: number, callback: (number) -> ())
		local generation = h.generation()
		for i = 1, count do
			task.delay((i - 1) * interval, function()
				if valid(e) and generation == h.generation() then
					callback(i)
				end
			end)
		end
	end
	-- 2026-10-21 会社：強化の恩恵・強化の副産物は「支援（回復・強化）を与えたら」。1回の技につき1回。
	local function supported(e: any, targets: { any })
		if #targets == 0 then
			return
		end
		if has(e, "buff_grace") then
			heal(e, e, e.humanoid.MaxHealth * C.BuffGrace)
		end
		if has(e, "buff_gift") then
			for _, target in targets do
				heal(e, target, target.humanoid.MaxHealth * C.BuffGift)
			end
		end
	end
	local function buff(e: any, target: any, kind: string, mirror: boolean?)
		local t, s = h.now(), state(target)
		if kind == "bless" then
			target.damageBuffLayers[e] = { value = C.BlessBonus, endsAt = t + C.BlessSeconds }
			target.damageBuff, target.damageBuffUntil, target.damageBuffOwner = C.BlessBonus, t + C.BlessSeconds, e
		elseif kind == "guard" then
			s.buffs[e] = { endsAt = t + C.GuardSeconds, value = C.PhysicalGuard }
		elseif kind == "fast" then
			s.fast, s.fastOwner = true, e
			target.model:SetAttribute("FastCastReady", true)
		end
		h.fx({
			t = "companyBuff",
			model = target.model,
			kind = kind,
			duration = if kind == "bless" then C.BlessSeconds elseif kind == "guard" then C.GuardSeconds else 30,
		})
		if not mirror then
			supported(e, { target })
			local own = state(e)
			if target ~= e and has(e, "physical_link") and t >= (own.clock.mirrorAt or 0) then
				own.clock.mirrorAt = t + C.PhysicalLinkCooldown
				buff(e, e, kind, true)
			end
		end
	end
	local api = {}
	-- 見た目の予告にも本番と同じ選択規則を使う。
	-- 12/4ユーザー：大魔法などの魔法陣は、自分が使っても見える。狙う地面のない大魔法（エクスプロージョン・召雷・
	-- ウォーターキャノン）は使う人の足元に出す（エクスプロージョンは「相手への予告印なし」なので、狙った相手には出さない）。
	function api.previewTarget(e: any, w: any, dir: Vector3): Vector3?
		local m = w.mechanic
		local friendly = m == "link" or m == "quick" or m == "bless" or m == "guard" or m == "fast"
		if not friendly then
			if m == "explosion" or m == "thunder" or m == "water" then
				return e.root.Position
			end
			return nil
		end
		local range = if m == "link" then C.LinkRange else w.range
		local selected = selectTarget(e, dir, friendly, range, w)
		return if selected then selected.root.Position else nil
	end
	function api.register(e: any)
		state(e)
	end
	function api.castTime(e: any, w: any): number
		local duration = w.castTime
		if has(e, "cast") then
			duration *= 1 - C.RapidCast
		end
		local s = state(e)
		if duration > 0 and s.fast then
			duration *= 1 - C.FastCast
			s.fast = false
			e.model:SetAttribute("FastCastReady", false)
			if s.fastOwner then
				s.fastOwner.contribution.support += w.castTime - duration
				h.note(e, s.fastOwner)
			end
		end
		return duration
	end
	function api.onUse(e: any, slot: number, w: any)
		if w.damageType == "magic" and has(e, "magic_grace") then
			heal(e, e, e.humanoid.MaxHealth * C.MagicGrace)
		end
		if has(e, "double_cast") and math.random() < C.DoubleCast then
			reset(e, slot)
		end
	end
	function api.resistInterrupt(e: any): boolean
		if not e.casting or not has(e, "concentration") then
			return false
		end
		local s = state(e)
		local total = s.castDuration or 0
		return (total > 0 and (e.casting.endsAt - h.now()) / total < C.ConcentrationThreshold) or math.random() < C.Concentration
	end
	function api.castStarted(e: any, duration: number)
		state(e).castDuration = duration
		state(e).castRegenAt = h.now() + C.CastRegenInterval
	end
	function api.interrupted(e: any)
		if has(e, "interrupted_heal") then
			heal(e, e, e.humanoid.MaxHealth * C.InterruptedHeal)
		end
	end
	function api.reduce(_attacker: any, target: any, w: any, amount: number, unmitigated: number): number
		local t, s = h.now(), state(target)
		local frozen = Combat.hasStatus(target.statuses, "freeze", t)

		-- 氷結中の風の追加分は軽減の外側で加える。
		local extra = if frozen and w.element == "wind" then unmitigated * C.FrozenWindBonus else 0
		-- マジックシールド（2026-10-20 会社決定で変更）：1分に1回、魔法の攻撃を1回だけ無効にして、その値だけ回復
		if w.damageType == "magic" and has(target, "magic_shield") and t - s.clock.shieldAt >= C.ShieldCooldown then
			s.clock.shieldAt = t
			h.fx({ t = "companyBuff", model = target.model, kind = "shield", duration = 0.8 })
			target.contribution.support += math.min(amount + extra, target.humanoid.Health)
			heal(target, target, amount + extra)
			return 0
		end
		for owner, barrier in states do
			if
				valid(owner)
				and t < (barrier.barrierUntil or 0)
				and not h.enemy(owner, target)
				and (owner.root.Position - target.root.Position).Magnitude <= C.MediumRadius
				and h.visible(owner.root.Position, target.root.Position)
			then
				owner.contribution.support += math.min(amount + extra, target.humanoid.Health)
				h.note(target, owner)
				return 0
			end
		end
		local physical = w.damageType ~= "magic"
		if physical and has(target, "monk") and target.humanoid.Health <= target.humanoid.MaxHealth * C.LowHp then
			amount *= 1 - C.MonkReduction
		end
		local best, supporter = 0, nil
		if physical then
			for owner, b in s.buffs do
				if t >= b.endsAt then
					s.buffs[owner] = nil
				elseif b.value > best then
					best, supporter = b.value, owner
				end
			end
		end
		if supporter then
			local saved = math.max(0, math.min(amount, target.humanoid.Health) - math.min(amount * (1 - best), target.humanoid.Health))
			supporter.contribution.support += saved
			h.note(target, supporter)
			amount *= 1 - best
		end
		if has(target, "self_enhancement") and (w.element == "fire" or w.element == "water" or w.element == "wind" or w.element == "earth") then
			amount *= 1 - C.SelfElementReduction
		end

		return amount + extra
	end
	function api.resolved(target: any, amount: number)
		if amount > 0 and Combat.hasStatus(target.statuses, "freeze", h.now()) then
			target.statuses.freeze = nil
			target.model:SetAttribute("Frozen", false)
			h.movement(target)
		end
	end
	function api.afterDamage(attacker: any, target: any, w: any, amount: number)
		if amount <= 0 or w.tickDamage then
			return
		end
		if w.mechanic == "drain" then
			heal(attacker, attacker, amount)
			if valid(attacker) then
				h.fx({ t = "companyBolt", from = target.root.Position, model = attacker.model, kind = "drain" })
			end
		end
		local t, s = h.now(), state(target)
		s.damagedAt = t
		if target.alive and target.humanoid.Health > 0 then
			if w.mechanic == "fireball" and math.random() < C.BurnChance then
				s.burn = { owner = attacker, weapon = w, endsAt = t + C.BurnSeconds, nextTick = if s.burn then s.burn.nextTick else t + C.BurnInterval }
				h.status(target, { kind = "burn", duration = C.BurnSeconds }, attacker, w)
			elseif w.mechanic == "freeze" and math.random() < C.FreezeChance then
				h.status(target, { kind = "freeze", duration = C.FreezeSeconds }, attacker, w)
			end
		end
	end
	function api.execute(e: any, w: any, dir: Vector3, target: Vector3?): boolean
		local m, t, origin = w.mechanic, h.now(), e.root.Position
		if not m then
			return false
		end
		if m == "fireball" or m == "freeze" or m == "drain" or m == "wind" or m == "meteor" then
			return false
		end
		if m == "missile" then
			schedule(e, w.hitCount or 1, 0.12, function()
				h.projectile(e, w, dir)
			end)
		elseif m == "healing" or m == "purify" then
			local radius = if m == "purify" then C.PurifyRadius else (w.radius or 0)
			local healed = {}
			for _, a in allies(e, origin, radius) do
				if m == "healing" then
					heal(e, a, C.Heal.healing)
					table.insert(healed, a)
				else
					for _, kind in { "freeze", "stun", "root", "silence", "burn", "slow", "darkness", "blind" } do
						if Combat.hasStatus(a.statuses, kind, t) then
							h.settle(a, t)
							a.statuses[kind] = nil
							a.controlSources[kind] = nil
							if kind == "burn" then
								state(a).burn = nil
							end
							h.movement(a)
							break
						end
					end
				end
			end
			supported(e, healed)
			h.fx({ t = "companyArea", pos = origin, radius = radius, duration = 0.7, kind = m })
		elseif m == "sanctuary" then
			local center = target or origin + dir * C.MediumRadius
			h.fx({ t = "companyArea", pos = center, radius = C.MediumRadius, duration = C.HealTicks, kind = m })
			schedule(e, C.HealTicks, C.HealInterval, function(i)
				local healed = allies(e, center, C.MediumRadius)
				for _, a in healed do
					heal(e, a, C.Heal.sanctuary)
				end
				if i == 1 then
					supported(e, healed)
				end
			end)
		elseif m == "link" or m == "quick" or m == "bless" or m == "guard" or m == "fast" then
			local a = selectTarget(e, dir, true, w.range, w)
			if not a then
				return true
			end
			h.fx({ t = "companyBolt", from = origin, model = a.model, kind = m })
			if m == "quick" then
				heal(e, a, C.Heal.quick)
				supported(e, { a })
			elseif m == "link" then
				-- 2026-10-21 会社：線は2本まで。同じ相手はつなぎ直し、3本目は一番古い線を切る。
				local s = state(e)
				local generation = h.generation()
				for i = #s.links, 1, -1 do
					if s.links[i].target == a or s.links[i].generation ~= generation then
						table.remove(s.links, i)
					end
				end
				while #s.links >= C.LinkMax do
					table.remove(s.links, 1)
				end
				s.linkId += 1
				local link = { id = s.linkId, target = a, generation = generation }
				table.insert(s.links, link)
				local function alive(): boolean
					return table.find(s.links, link) ~= nil
				end
				local function cut()
					local index = table.find(s.links, link)
					if index then
						table.remove(s.links, index)
					end
					h.fx({ t = "companyLinkCut", model = e.model, target = a.model, id = link.id })
				end
				h.fx({ t = "companyLink", model = e.model, target = a.model, duration = C.LinkSeconds, range = C.LinkRange, id = link.id })
				local ticks = math.floor(C.LinkSeconds / C.HealInterval)
				schedule(e, ticks, C.HealInterval, function(i)
					if not alive() then
						return
					end
					if not valid(a) or (a.root.Position - e.root.Position).Magnitude > C.LinkRange or not h.visible(e.root.Position, a.root.Position) then
						cut()
						return
					end
					heal(e, e, C.Heal.link)
					heal(e, a, C.Heal.link)
					if i == 1 then
						supported(e, { a })
					end
					if i == ticks then
						local index = table.find(s.links, link)
						if index then
							table.remove(s.links, index)
						end
					end
				end)
			else
				buff(e, a, m)
			end
		elseif m == "barrier" then
			state(e).barrierUntil = t + C.BarrierSeconds
			e.statuses.barrier = { endsAt = t + C.BarrierSeconds, immuneUntil = t + C.BarrierSeconds }
			h.movement(e)
			h.fx({ t = "companyArea", model = e.model, pos = origin, radius = C.MediumRadius, duration = C.BarrierSeconds, kind = m })
		elseif m == "light" then
			e.model:SetAttribute("LightFieldUntil", t + C.LightSeconds)
			for _, a in h.entities() do
				if valid(a) and Rules.inField(origin, a.root.Position) and h.visible(origin, a.root.Position) then
					if h.enemy(e, a) then
						a.model:SetAttribute("DarkFieldUntil", 0)
						h.reveal(a)
						h.damage(e, a, w, 5)
						h.status(a, { kind = "blind", duration = C.LightSeconds }, e, w)
					else
						h.settle(a, t)
						a.statuses.darkness = nil
						a.controlSources.darkness = nil
						a.model:SetAttribute("Darkened", false)
					end
				end
			end
			h.area(e, function(pos: Vector3, r: number, identity: Instance?)
				return (not identity or not identity:IsA("Model")) and Rules.inField(origin, pos, Rules.FieldRadius + r)
			end, w, origin)
			h.fx({ t = "companyLightOrb", model = e.model, pos = origin, radius = Rules.FieldRadius, duration = C.LightSeconds, guild = e.guildId })
		elseif m == "explosion" then
			local a = selectTarget(e, dir, false, w.range, w)
			if a then
				h.fx({ t = "companyArea", pos = a.root.Position, radius = 4, duration = 0.6, kind = m })
				h.damage(e, a, w, if math.random() < C.ExecuteChance then a.humanoid.MaxHealth * 100 else w.damage)
			else
				local symbol = h.symbol()
				local impaired = Combat.hasStatus(e.statuses, "blind", t) or Combat.hasStatus(e.statuses, "darkness", t)
				local limit = Rules.angle(w.range, impaired)
				if
					symbol
					and h.symbolAttackable(e)
					and (symbol - origin).Magnitude <= w.range
					and ((w.targetLock and w.targetLock.symbol) or Combat.angleBetween(
						{ x = dir.X, z = dir.Z },
						{ x = symbol.X - origin.X, z = symbol.Z - origin.Z }
					) <= limit)
					and h.visible(origin, symbol)
				then
					h.hitSymbol(e, w)
				end
			end
		elseif m == "thunder" then
			local enemies = {}
			for _, a in h.entities() do
				if valid(a) and h.enemy(e, a) and h.canSee(e, a) and (a.root.Position - origin).Magnitude <= w.range and h.visible(origin, a.root.Position) then
					table.insert(enemies, a)
				end
			end
			-- 召雷（2026-10-20 会社決定で作り直し）：象徴も的にできる。選んだ3つの的それぞれに、とても速い10連打を
			-- 1本の雷として落とす。一度選んだら、相手が画面の外へ逃げても連打は途切れず全部当たる
			local symbol = h.symbol()
			local symbolTarget = symbol ~= nil and h.symbolAttackable(e) and (symbol - origin).Magnitude <= w.range and h.visible(origin, symbol)
			local slots = #enemies + (if symbolTarget then 1 else 0)
			local picked = {}
			local hitSymbol = false
			for _ = 1, math.min(C.ThunderTargets, slots) do
				local index = math.random(1, #enemies + (if symbolTarget and not hitSymbol then 1 else 0))
				if index > #enemies then
					hitSymbol = true
				else
					table.insert(picked, table.remove(enemies, index))
				end
			end
			for _, a in picked do
				h.fx({ t = "companyLightning", model = a.model, pos = a.root.Position, hits = C.ThunderTicks, duration = C.ThunderTicks * C.ThunderInterval })
			end
			if hitSymbol and symbol then
				h.fx({ t = "companyLightning", pos = symbol, hits = C.ThunderTicks, duration = C.ThunderTicks * C.ThunderInterval })
			end
			schedule(e, C.ThunderTicks, C.ThunderInterval, function()
				for _, a in picked do
					if valid(a) then
						h.damage(e, a, w, w.damage)
					end
				end
				if hitSymbol then
					h.hitSymbol(e, w)
				end
			end)
		elseif m == "quake" then
			local center = target or origin + dir * w.range * 0.6
			h.fx({ t = "companyArea", pos = center, radius = C.LargeRadius, duration = C.QuakePulses * C.QuakeInterval, kind = m })
			schedule(e, C.QuakePulses, C.QuakeInterval, function()
				local pulse = table.clone(w)
				pulse.mechanic = nil
				h.area(e, function(pos: Vector3, radius: number, identity: Instance?)
					return (not identity or not identity:IsA("Model")) and (pos - center).Magnitude <= C.LargeRadius + radius
				end, pulse, center)
				for _, a in h.entities() do
					if valid(a) and h.enemy(e, a) and (a.root.Position - center).Magnitude <= C.LargeRadius and h.visible(center, a.root.Position) then
						local inner = (a.root.Position - center).Magnitude <= C.MediumRadius
						h.damage(e, a, pulse, if inner then C.Power.low else C.Power.minimum)
						if math.random() < (if inner then C.QuakeInnerRoot else C.QuakeOuterRoot) then
							h.status(a, { kind = "root", duration = C.QuakeRootSeconds }, e, w)
						end
						if inner and math.random() < C.QuakeStun then
							h.status(a, { kind = "stun", duration = C.QuakeRootSeconds }, e, w)
						end
					end
				end
			end)
		elseif m == "water" then
			local hit: { [any]: boolean } = {}
			local obstacle = h.raycast(origin, dir * w.range)
			h.fx({ t = "companyWater", pos = origin, dir = dir, range = if obstacle then (obstacle.Position - origin).Magnitude else w.range, duration = 1 })
			schedule(e, 10, 0.1, function()
				local ending = origin + dir * w.range
				local ray = h.raycast(origin, ending - origin)
				if ray then
					ending = ray.Position
				end
				h.area(e, function(pos: Vector3, radius: number, identity: Instance?)
					local key = identity or pos
					if hit[key] then
						return false
					end
					local inside = Combat.segmentDistance({ x = origin.X, z = origin.Z }, { x = ending.X, z = ending.Z }, { x = pos.X, z = pos.Z })
						<= radius + 1.5
					if inside then
						hit[key] = true
					end
					return inside
				end, w, origin)
			end)
		else
			return false
		end
		return true
	end
	function api.tick(e: any)
		if not valid(e) then
			return
		end
		local t, s = h.now(), state(e)
		for i = #s.links, 1, -1 do
			local link = s.links[i]
			if
				not valid(link.target)
				or (link.target.root.Position - e.root.Position).Magnitude > Rules.LinkBreakRange
				or not h.visible(e.root.Position, link.target.root.Position)
			then
				table.remove(s.links, i)
				h.fx({ t = "companyLinkCut", model = e.model, target = link.target.model, id = link.id })
			end
		end
		local function due(key: string, interval: number): boolean
			local at = s.clock.ticks[key] or s.clock.created + interval
			if t < at then
				return false
			end
			s.clock.ticks[key] = t + interval
			return true
		end
		if has(e, "magic_source") and due("source", C.SourceSeconds) then
			local slots = {}
			for slot, id in e.actives do
				if Weapons.byId[id] then
					table.insert(slots, slot)
				end
			end
			if #slots > 0 then
				reset(e, slots[math.random(1, #slots)])
			end
		end
		if has(e, "cast_regen") and e.casting and t >= (s.castRegenAt or math.huge) then
			s.castRegenAt = t + C.CastRegenInterval
			heal(e, e, e.humanoid.MaxHealth * C.CastRegen)
		end
		s.lastTick = t
		if has(e, "alms") and due("alms", C.AlmsSeconds) then
			local candidates = allies(e, e.root.Position, Rules.ScreenRange)
			for i = #candidates, 1, -1 do
				if candidates[i] == e then
					table.remove(candidates, i)
				end
			end
			if #candidates > 0 then
				heal(e, candidates[math.random(1, #candidates)], C.Power.low)
			end
		end
		if has(e, "monk") and due("monk", C.MonkRegenSeconds) and e.humanoid.Health <= e.humanoid.MaxHealth * C.LowHp then
			heal(e, e, e.humanoid.MaxHealth * C.DotFraction)
		end
		if has(e, "crisis") and t >= (s.clock.crisisAt or 0) then
			local count = 0
			for _, a in h.entities() do
				if a ~= e and valid(a) and not h.enemy(e, a) and t - (state(a).damagedAt or -math.huge) <= C.CrisisWindow then
					count += 1
				end
			end
			if count >= C.CrisisAllies then
				local slot, longest = nil, t
				for i, ready in e.cooldowns do
					if ready > longest then
						slot, longest = i, ready
					end
				end
				if slot then
					reset(e, slot)
					s.clock.crisisAt = t + C.CrisisCooldown
				end
			end
		end
		if s.burn then
			local b = s.burn
			while b.nextTick <= t and b.nextTick <= b.endsAt do
				b.nextTick += C.BurnInterval
				local w = table.clone(b.weapon)
				w.tickDamage, w.mechanic, w.status = true, nil, nil
				h.damage(b.owner, e, w, e.humanoid.MaxHealth * C.DotFraction)
			end
			if t >= b.endsAt then
				s.burn = nil
			end
		end
	end
	function api.steal(e: any, a: any)
		local t = h.now()
		for owner, layer in a.damageBuffLayers do
			if layer.endsAt > t then
				a.damageBuffLayers[owner] = nil
				e.damageBuffLayers[e] = { value = layer.value, endsAt = layer.endsAt }
				e.damageBuff, e.damageBuffUntil, e.damageBuffOwner = layer.value, layer.endsAt, e
				a.damageBuff, a.damageBuffUntil, a.damageBuffOwner = 0, 0, nil
				h.fx({ t = "companyBuff", model = e.model, kind = "bless", duration = layer.endsAt - t })
				return
			end
		end
		local source, dest = state(a), state(e)
		for owner, layer in source.buffs do
			if layer.endsAt > t then
				source.buffs[owner] = nil
				dest.buffs[e] = layer
				h.fx({ t = "companyBuff", model = e.model, kind = "guard", duration = layer.endsAt - t })
				return
			end
		end
		if source.fast then
			source.fast = false
			a.model:SetAttribute("FastCastReady", false)
			dest.fast = true
			dest.fastOwner = e
			e.model:SetAttribute("FastCastReady", true)
		end
	end
	function api.checkLinkDistance(e: any)
		local s = states[e]
		if not s then
			return
		end
		for i = #s.links, 1, -1 do
			local link = s.links[i]
			if not valid(link.target) or (link.target.root.Position - e.root.Position).Magnitude > Rules.LinkBreakRange then
				table.remove(s.links, i)
				h.fx({ t = "companyLinkCut", model = e.model, target = link.target.model, id = link.id })
			end
		end
	end
	function api.clear()
		table.clear(states)
		table.clear(clocks)
		h.fx({ t = "companyClear" })
	end
	return api
end
return Company
