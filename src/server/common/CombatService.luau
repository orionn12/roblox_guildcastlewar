--!strict
-- 戦闘の処理（設計書 4.1〜4.4）。判定はすべてサーバーで行う。
-- クライアントから受け取るのは「どのスロットか」「向き」「地面の位置」だけ。
-- プレイヤーと bot を同じ「戦闘員（Entity）」として扱う。

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local PhysicsService = game:GetService("PhysicsService")
local CollectionService = game:GetService("CollectionService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GuardLog = require(script.Parent.GuardLog)
local Config = require(Shared.Config)
local AdminLayout = require(Shared.AdminLayout)
local Combat = require(Shared.Combat)
local Net = require(Shared.Net)
local Weapons = require(Shared.Data.Weapons)
local SpellAim = require(Shared.SpellAim)
local SkillRules = require(Shared.SkillRules)
local SkillTiming = require(Shared.SkillTiming)
local Loadout = require(Shared.Loadout)
local Release = require(Shared.ContentRelease)
local ContentAccess = require(script.Parent.ContentAccess)
local MatchRules = require(Shared.MatchRules)
local Types = require(Shared.Data.Types)
local CompanyCombat = require(script.Parent.CompanyCombat)
local company: any = nil
local BasicCombat = require(script.Parent.BasicCombat)
local basic: any = nil

type Weapon = Types.Weapon

export type Contribution = {
	damage: number,
	symbolDamage: number,
	structureDamage: number,
	damageTaken: number,
	kills: number,
	assists: number,
	deaths: number,
	support: number,
	moved: number,
	captures: number,
}

local function newContribution(): Contribution
	return {
		damage = 0,
		symbolDamage = 0,
		structureDamage = 0,
		damageTaken = 0,
		kills = 0,
		assists = 0,
		deaths = 0,
		support = 0,
		moved = 0,
		captures = 0,
	}
end

export type Entity = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	player: Player?,
	name: string,
	guardNumber: number?, -- 自動生成の名前を各クライアントで翻訳するための番号。
	guildId: string,
	job: string?,
	strength: number?,
	actives: { string },
	passives: { string },
	poison: { owner: Entity, weapon: Weapon, damage: number, nextTick: number, endsAt: number }?,
	poisonImmuneUntil: number,
	stealthUntil: number,
	passiveSpeed: number,
	passiveSpeedUntil: number,
	passiveGuard: number,
	passiveGuardUntil: number,
	regenStarted: number,
	regenUntil: number,
	regenNext: number,
	damageBuffLayers: { [Entity]: { value: number, endsAt: number } },
	revealSources: { [Entity]: { endsAt: number, points: number, windowAt: number } },
	stats: Loadout.Stats,
	cooldowns: { [number]: number },
	skillClock: any?,
	casting: { token: number, slot: number, endsAt: number, weapon: Weapon? }?,
	statuses: Combat.StatusState,
	controlSources: { [string]: { owner: Entity, startsAt: number, endsAt: number, rate: number } },
	controlHistory: { { at: number, points: number } },
	controlAt: number,
	guard: number,
	guardUntil: number,
	guardOwner: Entity?,
	guardLayers: { [Entity]: { value: number, endsAt: number } },
	damageBuff: number,
	damageBuffUntil: number,
	damageBuffOwner: Entity?,
	speedBuff: number,
	speedBuffUntil: number,
	-- 復活直後の無敵（設計書 4.5：動くか技を使うまで）。無敵中は他のキャラとぶつからない（G-17 の仮決定）
	protected: boolean,
	spawnPos: Vector3,
	forceField: ForceField?,
	gcdUntil: number,
	-- 移動の見張り（速度改造・瞬間移動の対策）
	lastPos: Vector3, -- 最後に正常だった位置
	lastPosAt: number,
	moveGraceUntil: number,
	moveViolations: number,
	lastDamagedAt: number,
	hitStopUntil: number,
	lastAttacker: Entity?,
	lastAttackSkill: string?,
	lastAttackJob: string?,
	lastAttackedAt: number,
	-- アシスト（設計書 4.4）：直前にダメージを与えた人と、支援をしてくれた人
	recentDamagers: { [Entity]: number },
	recentSupporters: { [Entity]: number },
	alive: boolean,
	contribution: Contribution,
}

type Placeable = {
	id: number,
	kind: Types.PlaceKind,
	owner: Entity,
	guildId: string,
	part: BasePart,
	hp: number,
	maxHp: number,
	expiresAt: number,
	weapon: Weapon,
	removed: boolean,
	enemyDamage: number,
}

type Projectile = {
	id: number,
	owner: Entity,
	weapon: Weapon,
	position: Vector3,
	direction: Vector3,
	remaining: number,
	hit: { [any]: boolean },
}

export type Hooks = {
	canFight: () -> boolean,
	symbolAttackable: (attacker: Entity) -> boolean,
	symbolPosition: () -> Vector3?,
	symbolHealth: (() -> number)?,
	onSymbolHit: (attacker: Entity, amount: number) -> (),
	onDeath: (victim: Entity, killer: Entity?, assisters: { Entity }) -> (),
	guildIndex: (guildId: string) -> number,
	isStartArea: ((pos: Vector3) -> boolean)?,
	isOwnerGuild: ((guildId: string) -> boolean)?,
}

local CombatService = {}

local ASSIST_SECONDS = 10

-- 支援を記録する（回復・強化・守りなど）。支援した人は、支援された人が関わった撃破のアシストになる
local function noteSupport(target: any, supporter: any)
	if target ~= supporter and supporter and target.recentSupporters then
		target.recentSupporters[supporter] = workspace:GetServerTimeNow()
	end
end

local entities: { [Model]: Entity } = {}
local skillResultEvent: RemoteEvent
local skillClocks: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
local function bindSkillClock(e: Entity)
	local key = e.contribution
	if e.player then
		for previous, bank in skillClocks do
			if previous ~= key and bank.entity and bank.entity.player == e.player then
				skillClocks[previous] = nil -- 別試合の時計だけ片付け、同じ試合の復活は保持。
			end
		end
	end
	local bank = skillClocks[key]
	if not bank then
		bank = { ready = {}, durations = {}, tornado = 0, last = workspace:GetServerTimeNow(), position = e.root.Position }
		skillClocks[key] = bank
	end
	SkillTiming.bind(e, bank, workspace:GetServerTimeNow())
	e.model:SetAttribute("TornadoCharge", bank.tornado)
end
local function skillCooldownData(e: Entity, slot: number, syncOnly: boolean?): any
	local id = e.actives[slot]
	local bank = e.skillClock
	return {
		t = "cooldown",
		slot = slot,
		weapon = id,
		readyAt = e.cooldowns[slot],
		duration = if bank then bank.durations[id] else nil,
		castUntil = if e.casting then e.casting.endsAt else 0,
		syncOnly = syncOnly,
	}
end
local function sendSkillLoadout(e: Entity)
	if e.player then
		skillResultEvent:FireClient(e.player, {
			t = "loadout",
			actives = e.actives,
			maxHp = e.stats.maxHp,
			readyById = if e.skillClock then e.skillClock.ready else {},
			durations = if e.skillClock then e.skillClock.durations else {},
		})
	end
end
local entityConnections: { [Model]: { RBXScriptConnection } } = {}
local function disconnectEntity(model: Model)
	local connections = entityConnections[model]
	if connections then
		for _, connection in connections do
			connection:Disconnect()
		end
		entityConnections[model] = nil
	end
end
local placeables: { Placeable } = {}
local projectiles: { Projectile } = {}
local nextId = 0
local castToken = 0
local weaponDamage: { [string]: number } = {}
local hooks: Hooks

local fxEvent: RemoteEvent
local placeFolder: Folder

local BODY_RADIUS = 1.8
local SYMBOL_RADIUS = 4
local PROJECTILE_RADIUS = 1.2
local KILL_CREDIT_SECONDS = 10
local PROTECTION_MOVE_STUDS = 2 -- これだけ動いたら無敵が解ける

local function now(): number
	return workspace:GetServerTimeNow()
end

-- 実際に続いた制限だけを評価し、同時に掛かった効果は最大値一つにする。
local function settleControl(target: Entity, t: number)
	local from = target.controlAt
	target.controlAt = t
	if not target.alive or not hooks.canFight() or t <= from or next(target.controlSources) == nil then
		return
	end
	local boundaries = { from, t }
	for _, effect in target.controlSources do
		if effect.startsAt > from and effect.startsAt < t then
			table.insert(boundaries, effect.startsAt)
		end
		if effect.endsAt > from and effect.endsAt < t then
			table.insert(boundaries, effect.endsAt)
		end
	end
	table.sort(boundaries)
	for i = 1, #boundaries - 1 do
		local a, b = boundaries[i], boundaries[i + 1]
		local best = nil
		for _, effect in target.controlSources do
			if effect.startsAt <= a and effect.endsAt >= b and (not best or effect.rate > best.rate) then
				best = effect
			end
		end
		if best and b > a then
			local used = 0
			for j = #target.controlHistory, 1, -1 do
				local entry = target.controlHistory[j]
				if b - entry.at >= 10 then
					table.remove(target.controlHistory, j)
				else
					used += entry.points
				end
			end
			local points = math.min((b - a) * best.rate, math.max(0, 10 - used))
			if points > 0 then
				best.owner.contribution.support += points * 10
				table.insert(target.controlHistory, { at = b, points = points })
			end
		end
	end
	for kind, effect in target.controlSources do
		if effect.endsAt <= t then
			target.controlSources[kind] = nil
		end
	end
end

local function finiteVector(value: any): boolean
	return typeof(value) == "Vector3"
		and value.X == value.X
		and math.abs(value.X) < math.huge
		and value.Y == value.Y
		and math.abs(value.Y) < math.huge
		and value.Z == value.Z
		and math.abs(value.Z) < math.huge
end

local function newId(): number
	nextId += 1
	return nextId
end

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude < 1e-4 then
		return Vector3.new(0, 0, -1)
	end
	return f.Unit
end

local function toVec(v: Vector3): Combat.Vec
	return { x = v.X, z = v.Z }
end

local function fx(data: { [string]: any })
	fxEvent:FireAllClients(data)
end

-- 衝突グループ：自分のギルドのバリケードと、味方同士・敵同士とも通り抜けられる（設計書 11.1b B-10 決定。
-- 通路をふさげるのはバリケードだけ） -------------------

local registeredGroups: { [number]: boolean } = {}

-- Roblox の衝突グループは 1 つの場所で 32 個まで（Default を含む）。ギルドごとに 2 つ（体・バリケード）と
-- 無敵中用の 1 つを使うので、ギルド 15 個分まで（余裕を残して 14）。1 試合のギルド数に上限はない（設計書 11.1b）ので、
-- 最後の枠を追加ギルド共用にし、味方の柵だけ個別のNoCollisionConstraintで通す。
local MAX_GROUP_GUILDS = 14 -- 15 まで入るが、将来ほかの用途で 2 つ足せるよう余裕を残す

local function groupIndexOf(guildId: string): number
	local index = hooks.guildIndex(guildId)
	return math.min(index, MAX_GROUP_GUILDS)
end

local function ensureGroups(index: number)
	if registeredGroups[index] then
		return
	end
	registeredGroups[index] = true
	local g, b = "Guild" .. index, "Barricade" .. index
	pcall(function()
		if not registeredGroups[-1] then
			registeredGroups[-1] = true
			PhysicsService:RegisterCollisionGroup("Protected")
			PhysicsService:CollisionGroupSetCollidable("Protected", "Protected", false)
		end
		PhysicsService:RegisterCollisionGroup(g)
		PhysicsService:RegisterCollisionGroup(b)
		PhysicsService:CollisionGroupSetCollidable(g, b, index == MAX_GROUP_GUILDS)
		PhysicsService:CollisionGroupSetCollidable(g, g, false)
		PhysicsService:CollisionGroupSetCollidable("Protected", g, false)
		-- 設計書 11.1b B-10: 味方も敵もすり抜ける（バリケードだけがふさぐ）
		for otherIdx in registeredGroups do
			if otherIdx ~= -1 and otherIdx ~= index then
				local otherG = "Guild" .. otherIdx
				PhysicsService:CollisionGroupSetCollidable(g, otherG, false)
				PhysicsService:CollisionGroupSetCollidable(otherG, g, false)
			end
		end
	end)
end

local function allowOverflowAlly(barrier: BasePart, body: BasePart)
	local constraint = Instance.new("NoCollisionConstraint")
	constraint.Name = "AllyBarricadePass"
	constraint.Part0, constraint.Part1 = barrier, body
	constraint.Parent = barrier
end

local function allowOverflowModel(barrier: BasePart, model: Model)
	for _, body in model:GetDescendants() do
		if body:IsA("BasePart") then
			allowOverflowAlly(barrier, body)
		end
	end
end

local function setModelGroup(model: Model, group: string)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = group
		end
	end
end

-- 戦闘員 ---------------------------------------------------------------

CombatService.newContribution = newContribution

function CombatService.getEntity(model: Instance?): Entity?
	if model and model:IsA("Model") then
		return entities[model]
	end
	return nil
end

function CombatService.entityOf(player: Player): Entity?
	local c = player.Character
	return if c then entities[c] else nil
end

function CombatService.allEntities(): { Entity }
	local list = {}
	for _, e in entities do
		table.insert(list, e)
	end
	return list
end

local function isEnemy(a: Entity, b: Entity): boolean
	return a.guildId ~= b.guildId
end

local function reveal(e: Entity)
	e.stealthUntil = 0
	e.model:SetAttribute("Stealthed", false)
	e.model:SetAttribute("LurkerProtected", false)
end
local function scope(e: Entity, weapon: Weapon, effect: string): number
	return Loadout.bonus(e.passives, weapon.system, effect)
end
local function radiusOf(e: Entity, weapon: Weapon): number
	return (weapon.radius or 6) * (1 + scope(e, weapon, "radius"))
end

function CombatService.canSee(observer: Entity, target: Entity): boolean
	return Loadout.bonus(observer.passives, nil, "true_sight") > 0 or observer.guildId == target.guildId or target.stealthUntil <= now()
end

local function updateMovement(e: Entity)
	if not e.alive then
		return
	end
	if e.model:GetAttribute("MatchFinished") then
		e.humanoid.WalkSpeed = 0
		return
	end
	local t = now()
	local adminFast = e.player ~= nil
		and table.find(Config.AdminUserIds, e.player.UserId) ~= nil
		and e.model:GetAttribute("AdminFast") ~= nil
		and not e.player:GetAttribute("StudioBattle")
		and AdminLayout.contains(e.root.Position)
	local speed = (if adminFast then AdminLayout.FastWalkSpeed else Config.Character.BaseWalkSpeed) * e.stats.speedMultiplier
	if t < e.speedBuffUntil then
		speed *= 1 + e.speedBuff
	end
	if t < e.passiveSpeedUntil then
		speed *= 1 + e.passiveSpeed
	end
	speed *= Combat.speedFactor(e.statuses, t)
	if Combat.hasStatus(e.statuses, "barrier", t) then
		speed = 0
	end
	if (e.model:GetAttribute("BowDrawUntil") or 0) > t and Loadout.bonus(e.passives, nil, "running_shot") == 0 then
		speed = 0
	end
	if e.casting then
		speed *= Config.Character.CastSpeedMultiplier
	end
	if t < e.hitStopUntil then
		speed = 0
	end
	e.humanoid.WalkSpeed = speed
end

-- 無敵を解く（動いた・技を使った）。設計書4.5の決定どおり時間上限は設けない。
local function endProtection(e: Entity)
	if not e.protected then
		return
	end
	e.protected = false
	e.model:SetAttribute("Protected", nil)
	if e.forceField then
		e.forceField:Destroy()
		e.forceField = nil
	end
	setModelGroup(e.model, "Guild" .. groupIndexOf(e.guildId))
end

local function checkProtection(e: Entity)
	if not e.protected or not e.alive then
		return
	end
	local p = e.root.Position
	local moved = Vector2.new(p.X - e.spawnPos.X, p.Z - e.spawnPos.Z).Magnitude
	if moved > PROTECTION_MOVE_STUDS then
		endProtection(e)
	end
end

export type RegisterOptions = {
	player: Player?,
	name: string,
	guildId: string,
	job: string?,
	actives: { string },
	passives: { string },
	contribution: Contribution?, -- 復活しても引き継ぐため、呼び出し側で持つ
	noProtection: boolean?, -- 復活直後の無敵を付けない（ロビーのかかしなど）
}

function CombatService.register(model: Model, opts: RegisterOptions): Entity
	opts = table.clone(opts)
	local testing = ContentAccess.test(opts.player)
	opts.actives = Release.ids(opts.actives, testing)
	opts.passives = Release.ids(opts.passives, testing)
	if entities[model] then
		CombatService.unregister(model)
	end
	disconnectEntity(model)
	local connections: { RBXScriptConnection } = {}
	entityConnections[model] = connections
	local humanoid = model:WaitForChild("Humanoid") :: Humanoid
	local root = model:WaitForChild("HumanoidRootPart") :: BasePart
	local stats = Loadout.computeStats(opts.passives)
	local strength = model:GetAttribute("CombatStrength")
	local powerScale = if typeof(strength) == "number" then math.clamp(strength, 0.1, 1) else 1
	if typeof(strength) == "number" then
		stats.maxHp = math.max(1, math.floor(stats.maxHp * math.clamp(strength, 0.1, 1)))
	end
	local t = now()
	local e: Entity = {
		model = model,
		job = opts.job,
		humanoid = humanoid,
		root = root,
		player = opts.player,
		name = opts.name,
		guildId = opts.guildId,
		actives = opts.actives,
		passives = table.clone(opts.passives),
		poison = nil,
		poisonImmuneUntil = 0,
		stealthUntil = 0,
		passiveSpeed = 0,
		passiveSpeedUntil = 0,
		passiveGuard = 0,
		passiveGuardUntil = 0,
		regenStarted = 0,
		regenUntil = 0,
		regenNext = 0,
		damageBuffLayers = {},
		revealSources = {},
		stats = stats,
		strength = powerScale,
		cooldowns = {},
		casting = nil,
		statuses = Combat.newStatusState(),
		controlSources = {},
		controlHistory = {},
		controlAt = t,
		guard = 0,
		guardLayers = {},
		guardUntil = 0,
		damageBuff = 0,
		damageBuffUntil = 0,
		speedBuff = 0,
		speedBuffUntil = 0,
		protected = opts.noProtection ~= true,
		spawnPos = root.Position,
		forceField = nil,
		lastPos = root.Position,
		lastPosAt = t,
		moveGraceUntil = t + 2,
		moveViolations = 0,
		gcdUntil = 0,
		lastDamagedAt = 0,
		hitStopUntil = 0,
		lastAttacker = nil,
		lastAttackSkill = nil,
		lastAttackJob = nil,
		lastAttackedAt = 0,
		alive = true,
		contribution = opts.contribution or newContribution(),
		recentDamagers = {},
		recentSupporters = {},
	}
	bindSkillClock(e)
	humanoid.MaxHealth = stats.maxHp
	humanoid.Health = stats.maxHp
	humanoid.UseJumpPower = true
	humanoid.JumpPower = 0
	humanoid.BreakJointsOnDeath = false
	model:SetAttribute("Downed", false)
	model:SetAttribute("GuildId", opts.guildId)
	model:SetAttribute("Combatant", true)
	CollectionService:AddTag(model, "Combatant")
	for _, attribute in { "Poisoned", "Frozen", "Burning", "Blinded", "Darkened", "FastCastReady", "StatusStun", "StatusRoot", "StatusSlow", "StatusSilence" } do
		model:SetAttribute(attribute, false)
	end
	local index = groupIndexOf(opts.guildId)
	ensureGroups(index)
	setModelGroup(model, if e.protected then "Protected" else "Guild" .. index)
	table.insert(
		connections,
		model.DescendantAdded:Connect(function(d)
			if entities[model] ~= e then
				return
			end
			if d:IsA("BasePart") then
				d.CollisionGroup = if e.protected then "Protected" else "Guild" .. index
				if index == MAX_GROUP_GUILDS then
					for _, p in placeables do
						if p.kind == "barricade" and p.guildId == e.guildId then
							allowOverflowAlly(p.part, d)
						end
					end
				end
			end
		end)
	)
	if e.protected then
		local ff = Instance.new("ForceField")
		ff.Visible = true
		ff.Parent = model
		e.forceField = ff
		model:SetAttribute("Protected", true)
	end
	entities[model] = e
	if company then
		company.register(e)
		if basic then
			basic.register(e)
		end
	end
	if index == MAX_GROUP_GUILDS then
		for _, p in placeables do
			if p.kind == "barricade" and p.guildId == e.guildId then
				allowOverflowModel(p.part, model)
			end
		end
	end
	table.insert(
		connections,
		humanoid.Died:Connect(function()
			if not e.alive or entities[model] ~= e then
				return
			end
			for _, caster in entities do
				local w = caster.casting and caster.casting.weapon
				if w and w.targetLock and w.targetLock.entity == e then
					w.targetLock.position = e.root.Position
				end
			end
			e.alive = false
			e.model:SetAttribute("Downed", true)
			e.humanoid.WalkSpeed = 0
			e.humanoid.AutoRotate = false
			e.root.AssemblyLinearVelocity = Vector3.zero
			e.root.AssemblyAngularVelocity = Vector3.zero
			e.root.Anchored = true
			-- 新R15はAnimationConstraint、旧R6/R15はMotor6D。関節を消さず静止した全身を倒す。
			-- サーバーからAnimationConstraint.C0を書かない（読み取り専用）。
			local origin = e.root.CFrame
			local fallen = origin * CFrame.new(0, -2, 0) * CFrame.Angles(math.rad(85), 0, 0)
			for _, joint in e.model:GetDescendants() do
				if joint:IsA("Constraint") then
					local constraint = joint :: Constraint
					constraint.Enabled = false
				elseif joint:IsA("Motor6D") then
					joint.Enabled = false
				end
			end
			for _, body in e.model:GetDescendants() do
				if body:IsA("BasePart") and body ~= e.root then
					body.Anchored = true
					body.CanCollide = false
					body.CFrame = fallen * origin:ToObjectSpace(body.CFrame)
				end
			end
			e.casting = nil
			e.contribution.deaths += 1
			local killer = e.lastAttacker
			if killer and now() - e.lastAttackedAt > KILL_CREDIT_SECONDS then
				killer = nil
			end
			if killer then
				killer.contribution.kills += 1
			end
			-- アシスト：10 秒以内にダメージを与えた人（倒した人以外）と、その人たち・倒した人を支援した人
			local t = now()
			local assist: { [Entity]: boolean } = {}
			local involved: { Entity } = {}
			if killer then
				table.insert(involved, killer)
			end
			for d, at in e.recentDamagers do
				if t - at <= ASSIST_SECONDS and d ~= killer and d.guildId ~= e.guildId then
					assist[d] = true
					table.insert(involved, d)
				end
			end
			for _, who in involved do
				for sup, at in who.recentSupporters do
					if t - at <= ASSIST_SECONDS and sup ~= killer and sup.guildId ~= e.guildId then
						assist[sup] = true
					end
				end
			end
			local assisters: { Entity } = {}
			for a in assist do
				a.contribution.assists += 1
				table.insert(assisters, a)
			end
			hooks.onDeath(e, killer, assisters)
			task.delay(2, function()
				if entities[model] == e then
					entities[model] = nil
					disconnectEntity(model)
				end
			end)
		end)
	)
	table.insert(
		connections,
		model.Destroying:Connect(function()
			if entities[model] ~= e then
				return
			end
			for _, caster in entities do
				local w = caster.casting and caster.casting.weapon
				if w and w.targetLock and w.targetLock.entity == e then
					w.targetLock.position = e.root.Position
				end
			end
			e.alive = false
			entities[model] = nil
			disconnectEntity(model)
		end)
	)
	updateMovement(e)
	sendSkillLoadout(e)
	return e
end

-- 回復 -----------------------------------------------------------------

local function heal(target: Entity, amount: number, source: Entity?)
	if not target.alive or amount <= 0 then
		return
	end
	local h = target.humanoid
	if h.Health <= 0 then
		return -- 体力 0 は倒れている（Died の処理より先に回復して生き返らせない）
	end
	local before = h.Health
	h.Health = math.min(h.MaxHealth, h.Health + amount)
	local healed = h.Health - before
	if source and healed > 0 and not (hooks.isStartArea and hooks.isStartArea(target.root.Position)) then
		-- 会社承認13.2：実際に回復した味方のHPだけを評価。
		source.contribution.support += healed
		noteSupport(target, source)
	end
	if healed >= 1 or (source and source ~= target) then
		fx({ t = "heal", pos = target.root.Position, amount = math.max(0, math.floor(healed)) })
	end
end

-- ダメージ -------------------------------------------------------------

-- 状態異常を見た目に出すための属性（#175。クライアントの StatusVisuals がこれを見て、泡・炎・星・鎖などを出す）
local STATUS_ATTRS: { [string]: string } = {
	freeze = "Frozen",
	burn = "Burning",
	stun = "StatusStun",
	root = "StatusRoot",
	slow = "StatusSlow",
	silence = "StatusSilence",
}
local function syncStatusAttributes(e: Entity, t: number)
	for kind, attr in STATUS_ATTRS do
		local on = Combat.hasStatus(e.statuses, kind, t)
		if e.model:GetAttribute(attr) ~= on then
			e.model:SetAttribute(attr, on)
		end
	end
end

local function interruptCast(target: Entity)
	if not target.casting then
		return
	end
	target.casting = nil
	updateMovement(target)
	if target.player then
		skillResultEvent:FireClient(target.player, { t = "castInterrupted" })
	end
	fx({ t = "castInterrupted", model = target.model })
end

local function applyStatus(target: Entity, status: Types.StatusEffect, attacker: Entity, weapon: Weapon?)
	local t = now()
	if not target.alive or target.protected or not isEnemy(attacker, target) or not hooks.canFight() then
		return
	end
	if hooks.isStartArea and hooks.isStartArea(target.root.Position) and not (hooks.isOwnerGuild and hooks.isOwnerGuild(target.guildId)) then
		return
	end
	if basic and basic.immune(attacker, target, weapon) then
		return
	end
	settleControl(target, t)
	local specialResist = if status.kind == "stun"
			or status.kind == "freeze"
			or status.kind == "silence"
		then Loadout.bonus(target.passives, nil, "self_enhancement") * 0.5
		else 0
	local extra = if basic then basic.resistance(target, status.kind) else 0
	if extra >= 1 then
		return
	end
	local endsAt = Combat.applyStatus(
		target.statuses,
		status.kind,
		status.duration,
		if status.bypassResistance then 0 else target.stats.statusResist + specialResist + extra,
		t
	)
	if endsAt then
		local rate = if status.kind == "stun"
				or status.kind == "freeze"
				or status.kind == "silence"
			then 2
			elseif status.kind == "root" or status.kind == "darkness" then 1
			elseif status.kind == "slow" or status.kind == "blind" then 0.5
			else 0
		target.controlSources[status.kind] = { owner = attacker, startsAt = t, endsAt = endsAt, rate = rate }
		if status.kind == "stun" or status.kind == "silence" or status.kind == "freeze" then
			interruptCast(target)
		end
		syncStatusAttributes(target, t)
		if basic then
			basic.afterStatus(target, status.kind)
		end
		fx({ t = "status", model = target.model, kind = status.kind, duration = endsAt - t })
		updateMovement(target)
		task.delay(endsAt - t + 0.05, function()
			updateMovement(target)
		end)
	end
end

local function knockback(target: Entity, from: Vector3, power: number)
	local dir = flat(target.root.Position - from)
	local velocity = dir * power + Vector3.new(0, 10, 0)
	if target.player then
		target.moveGraceUntil = math.max(target.moveGraceUntil, now() + 1.5)
		fxEvent:FireClient(target.player, { t = "knock", velocity = velocity })
	else
		target.root.AssemblyLinearVelocity = velocity
	end
end

local function poisonTarget(attacker: Entity, target: Entity, weapon: Weapon)
	if not hooks.canFight() or not target.alive or target.protected or not isEnemy(attacker, target) then
		return
	end
	if hooks.isStartArea and hooks.isStartArea(target.root.Position) and not (hooks.isOwnerGuild and hooks.isOwnerGuild(target.guildId)) then
		return
	end
	if basic and basic.immune(attacker, target, weapon) then
		return
	end
	local t = now()
	local damage = target.humanoid.MaxHealth * Config.CompanyCombat.DotFraction * (1 + scope(attacker, weapon, "poison"))
	local old = target.poison

	if old and old.damage > damage and t < old.endsAt then
		old.endsAt = math.huge
	else
		target.poison = {
			owner = attacker,
			weapon = weapon,
			damage = damage,
			nextTick = if old then old.nextTick else t + Config.CompanyCombat.PoisonInterval,
			endsAt = math.huge,
		}
	end
	target.model:SetAttribute("Poisoned", true)
	if basic then
		basic.afterStatus(target, "poison")
	end
end

function CombatService.damageEntity(attacker: Entity, target: Entity, weapon: Weapon, base: number)
	base *= attacker.strength or 1
	if not hooks.canFight() then
		return
	end
	if base <= 0 and not weapon.poison and not weapon.status and not weapon.knockback and not weapon.mechanic then
		return
	end
	if not target.alive or not isEnemy(attacker, target) then
		return
	end
	local t = now()
	if target.protected then
		return
	end
	if
		target.player
		and (game:GetService("RunService"):IsStudio() or tonumber(workspace:GetAttribute("PrivateDebugOwner")) == target.player.UserId)
		and target.player:GetAttribute("StudioInvincible")
	then
		return
	end
	-- 設計書 11.1b G-11: スタート地点（無敵エリア）の中では、守りギルド以外はダメージを受けない
	if hooks.isStartArea and hooks.isStartArea(target.root.Position) then
		if not (hooks.isOwnerGuild and hooks.isOwnerGuild(target.guildId)) then
			return
		end
	end
	-- 条件で威力が上がったか（2026-10-20 会社：狙撃の足止め中・暗殺剣・串刺し・潜伏中・氷結中の風など）
	local boosted = false
	if basic then
		local before = base
		base = basic.modify(attacker, target, weapon, base)
		boosted = base > before + 0.01
	end
	if not weapon.tickDamage and weapon.element == "wind" and Combat.hasStatus(target.statuses, "freeze", t) then
		boosted = true
	end
	local bonus = if t < attacker.damageBuffUntil then attacker.damageBuff else 0
	if not weapon.tickDamage then
		base *= 1 + scope(attacker, weapon, "damage")
		local back = scope(attacker, weapon, "backstab")
		-- 罠/残った弾の所有者はすでに復活・破棄されていることがある。
		-- 背後補正が必要な現存する短剣使いだけ位置を読む。
		if back > 0 and attacker.alive and entities[attacker.model] == attacker then
			local delta = attacker.root.Position - target.root.Position
			if delta.Magnitude > 0.01 and target.root.CFrame.LookVector:Dot(delta.Unit) < -0.5 then
				base *= 1 + back
			end
		end
	end
	local passiveReduction = if t < target.passiveGuardUntil then target.passiveGuard else 0
	for source, layer in target.guardLayers do
		if t >= layer.endsAt then
			target.guardLayers[source] = nil
		end
	end
	if target.guardOwner then
		target.guard, target.guardUntil, target.guardOwner = 0, 0, nil
		for source, layer in target.guardLayers do
			if layer.value > target.guard then
				target.guard, target.guardUntil, target.guardOwner = layer.value, layer.endsAt, source
			end
		end
	end
	local guard = if t < target.guardUntil then target.guard else 0
	local reduction = math.min(Loadout.Caps.damageReduction, target.stats.damageReduction + passiveReduction)
	local amount = if weapon.tickDamage then base * (1 + bonus) * (1 - reduction) * (1 - guard) else Combat.damage(base, bonus, reduction, guard)
	if base <= 0 then
		amount = 0
	end

	local prospective = amount
	if weapon.element == "wind" and Combat.hasStatus(target.statuses, "freeze", t) then
		prospective += base * (1 + bonus) * Config.CompanyCombat.FrozenWindBonus
	end
	if basic and not basic.before(attacker, target, weapon, prospective) then
		return
	end
	amount = company.reduce(attacker, target, weapon, amount, base * (1 + bonus))
	if basic then
		amount = basic.reduce(target, amount)
	end
	if amount <= 0 then
		if base <= 0 and basic then
			basic.hit(attacker, target, weapon, 0)
		end
		return
	end
	company.resolved(target, amount)
	local h = target.humanoid
	settleControl(target, t)
	amount = math.min(amount, h.Health)
	-- 防御・攻撃強化は、HPの実減少量との差分だけを支援へ記録。
	local guardOwner = target.guardOwner
	if guard > 0 and guardOwner then
		local unguarded = math.min(h.Health, Combat.damage(base, bonus, target.stats.damageReduction, 0))
		local saved = math.max(0, unguarded - amount)
		guardOwner.contribution.support += saved
		if saved > 0 then
			noteSupport(target, guardOwner)
		end
	end
	local buffOwner = attacker.damageBuffOwner
	if bonus > 0 and buffOwner then
		local unbuffed = math.min(h.Health, Combat.damage(base, 0, target.stats.damageReduction, guard))
		local extra = math.max(0, amount - unbuffed)
		buffOwner.contribution.support += extra
		if extra > 0 then
			noteSupport(attacker, buffOwner)
		end
	end
	reveal(target)
	if weapon.poison and not weapon.tickDamage then
		poisonTarget(attacker, target, weapon)
	end
	if not weapon.tickDamage then
		local speed = scope(attacker, weapon, "hit_speed")
		if speed > 0 then
			attacker.passiveSpeed = speed
			attacker.passiveSpeedUntil = t + Config.SystemTuning.SkillWindow
			updateMovement(attacker)
		end
	end
	for source, layer in target.revealSources do
		if t < layer.endsAt and source.guildId == attacker.guildId and source ~= attacker then
			if t - layer.windowAt >= Config.SystemTuning.RevealCreditWindow then
				layer.windowAt = t
				layer.points = 0
			end
			local credit = math.min(Config.SystemTuning.RevealCreditCap - layer.points, amount * Config.SystemTuning.RevealCreditFactor)
			if credit > 0 then
				layer.points += credit
				source.contribution.support += credit * 10
				noteSupport(attacker, source)
			end
		end
	end
	target.lastDamagedAt = t
	target.lastAttacker = attacker
	target.lastAttackSkill = weapon.id
	local tag = if not attacker.player and not attacker.job and attacker.alive then attacker.model:FindFirstChild("GuildTag", true) else nil
	local job = if attacker.player then attacker.player:GetAttribute("Job") else attacker.job or (tag and tag:GetAttribute("Job"))
	target.lastAttackJob = if typeof(job) == "string" then job else nil
	target.lastAttackedAt = t
	target.recentDamagers[attacker] = t
	target.contribution.damageTaken += amount
	if basic then
		basic.received(target, weapon, amount)
	end
	attacker.contribution.damage += amount
	weaponDamage[weapon.id] = (weaponDamage[weapon.id] or 0) + amount
	h.Health = math.max(0, h.Health - amount)
	company.afterDamage(attacker, target, weapon, amount)
	if basic then
		basic.hit(attacker, target, weapon, amount)
	end
	if amount > 0 and h.Health > 0 then
		target.hitStopUntil = t + Config.Combat.HitStopSeconds
		updateMovement(target)
		task.delay(Config.Combat.HitStopSeconds, function()
			if entities[target.model] == target then
				updateMovement(target)
			end
		end)
	end
	fx({
		t = "hit",
		pos = target.root.Position,
		amount = amount,
		victim = target.model,
		attacker = attacker.model,
		-- どの技で当てたか（#177・#178：技ごとの当たった演出と音）
		weapon = weapon.id,
		damageType = weapon.damageType,
		element = weapon.element,
		tick = weapon.tickDamage == true,
		boosted = boosted and amount > 0,
	})
	if attacker.stats.lifesteal > 0 then
		heal(attacker, amount * attacker.stats.lifesteal, nil)
	end
	if h.Health > 0 then
		-- 2026-10-21 会社：毒・火傷などの継続ダメージでは詠唱は止まらない
		if amount > 0 and target.casting and not weapon.tickDamage then
			local castWeapon = target.casting and Weapons.byId[target.actives[target.casting.slot]]
			local resist =
				math.clamp(target.stats.castResist + (if castWeapon then scope(target, castWeapon, "cast_resist") else 0), 0, Loadout.Caps.castResist)
			if (weapon.interruptCast or math.random() >= resist) and not company.resistInterrupt(target) then
				interruptCast(target)
				company.interrupted(target)
			end
		end
		if weapon.status then
			applyStatus(target, weapon.status, attacker, weapon)
		end
		if weapon.knockback then
			knockback(target, attacker.root.Position, weapon.knockback)
		end
	end
end

local function damagePlaceable(attacker: Entity, p: Placeable, amount: number, weapon: Weapon)
	amount *= attacker.strength or 1
	if basic and basic.damagePlacement(attacker, p, amount) then
		return
	end
	if p.guildId == attacker.guildId or p.kind == "trap" then
		return
	end
	-- 攻城向きの武器（大筒・投げ爆弾）は設置物によく効く
	local mult = weapon.siege or 1
	local dealt = math.min(p.hp, amount * mult)
	p.hp -= dealt
	p.enemyDamage += dealt
	if p.kind == "barricade" then
		p.owner.contribution.support += dealt
	end
	attacker.contribution.structureDamage += dealt
	p.part:SetAttribute("Hp", p.hp)
	fx({ t = "hit", pos = p.part.Position, amount = math.floor(dealt), structure = true })
	if p.hp <= 0 then
		CombatService.removePlaceable(p)
	end
end

function CombatService.removePlaceable(p: Placeable)
	if p.removed then
		return
	end
	p.removed = true
	local i = table.find(placeables, p)
	if i then
		table.remove(placeables, i)
	end
	fx({ t = "break", pos = p.part.Position, kind = p.kind })
	p.part:Destroy()
end

-- エンティティが所有する設置物をすべて撤去する（退場時、職業変更時など）
function CombatService.removePlaceablesOf(e: Entity)
	for _, p in table.clone(placeables) do
		if p.owner == e then
			CombatService.removePlaceable(p)
		end
	end
end

-- ギルドに所属する設置物をすべて撤去する（ギルド敗退・終了時など）
function CombatService.removePlaceablesOfGuild(guildId: string)
	for _, p in table.clone(placeables) do
		if p.guildId == guildId then
			CombatService.removePlaceable(p)
		end
	end
end

-- プレイヤーが所有する設置物をすべて撤去する（退出時など）
function CombatService.removePlaceablesOfPlayer(player: Player)
	for _, p in table.clone(placeables) do
		if p.owner.player == player then
			CombatService.removePlaceable(p)
		end
	end
end

-- 現在場に出ている設置物の総数を返す（テスト・監視用）
function CombatService.basicMetrics(contribution: Contribution): any
	return if basic then basic.metrics(contribution) else { stealthSeconds = 0, placeActivations = 0, evades = 0 }
end
function CombatService.getPlaceablesCount(): number
	return #placeables
end

-- 象徴を殴っている人（人数による効きの低下に使う）
local symbolHitters: { [Entity]: number } = {}

local function hitSymbol(attacker: Entity, weapon: Weapon)
	if not hooks.symbolAttackable(attacker) then
		return
	end
	local t = now()
	symbolHitters[attacker] = t
	local n = 0
	for e, at in symbolHitters do
		if t - at <= Config.Symbol.CrowdWindowSeconds and e.alive then
			n += 1
		else
			symbolHitters[e] = nil
		end
	end
	local buff = if t < attacker.damageBuffUntil then attacker.damageBuff else 0
	local amount = weapon.damage * (1 + scope(attacker, weapon, "damage")) * (1 + buff) * (weapon.siege or 1) * MatchRules.symbolCrowdFactor(n)
	amount *= attacker.strength or 1
	if hooks.symbolHealth then
		amount = math.min(amount, math.max(0, hooks.symbolHealth()))
	end
	if buff > 0 and attacker.damageBuffOwner then
		local extra = amount - amount / (1 + buff)
		attacker.damageBuffOwner.contribution.support += extra
		noteSupport(attacker, attacker.damageBuffOwner)
	end
	attacker.contribution.symbolDamage += amount
	hooks.onSymbolHit(attacker, amount)
	if basic and amount > 0 then
		basic.symbolHit(attacker, weapon)
	end
end

-- 弾を止めるもの（壁・飾り）。高台は弾が越えるので入れない（設計書 4.4）
local wallParams = RaycastParams.new()
-- 体・近接・突進を止めるもの（壁・飾り・高台）
local solidParams = RaycastParams.new()
solidParams.FilterType = Enum.RaycastFilterType.Include
local lowBarrierParams = RaycastParams.new()
lowBarrierParams.FilterType = Enum.RaycastFilterType.Include
-- 攻撃を止めるもの（壁・飾り・高台）。柵と水路の縁は攻撃が通り抜ける（2026-10-20 会社決定）
local attackParams = RaycastParams.new()

local function refreshWallParams()
	local castle = workspace:FindFirstChild("Castle")
	local walls: { Instance } = {}
	local solids: { Instance } = {}
	local lowBarriers: { Instance } = {}
	local attackBlockers: { Instance } = {}
	if castle then
		for _, n in { "Walls", "Props", "HighGrounds", "Railings", "WaterBarriers" } do
			local f = castle:FindFirstChild(n)
			if f then
				table.insert(solids, f)
				if n == "Railings" or n == "WaterBarriers" then
					table.insert(lowBarriers, f)
				end
				if n == "Walls" or n == "Props" then
					table.insert(walls, f)
				end
				if n == "Walls" or n == "Props" or n == "HighGrounds" then
					table.insert(attackBlockers, f)
				end
			end
		end
	end
	local queryExcluded = CollectionService:GetTagged("Keepheart")
	for _, fountain in CollectionService:GetTagged("FlowingFountain") do
		table.insert(queryExcluded, fountain)
	end
	wallParams.IncludeInstances = walls
	wallParams.ExcludeInstances = queryExcluded
	solidParams.FilterDescendantsInstances = solids
	lowBarrierParams.FilterDescendantsInstances = lowBarriers
	-- A collidable core is queryable even with CanQuery=false. Exclude it
	-- explicitly while retaining live inclusion of ordinary obstacle folders.
	attackParams.IncludeInstances = attackBlockers
	attackParams.ExcludeInstances = queryExcluded
end

-- 壁越しには当たらない（近接・突進）。高さは腰の位置で見る
local function spellVisible(from: Vector3, to: Vector3): boolean
	return workspace:Raycast(from, to - from, wallParams) == nil
end

-- 攻撃が届くか（近接・範囲・照準）。柵は通り抜ける。高台の上下は届かない（遠距離は弾の判定で別）
local function visible(from: Vector3, to: Vector3): boolean
	if math.abs(from.Y - to.Y) > 2.8 then
		return false
	end
	return workspace:Raycast(from, to - from, attackParams) == nil
end

-- 体が通れるか（突進・踏み込み・押し飛ばし）。柵と水路の縁で止まる
local function passable(from: Vector3, to: Vector3): boolean
	if math.abs(from.Y - to.Y) > 2.8 then
		return false
	end
	if workspace:Raycast(from, to - from, solidParams) then
		return false
	end
	-- 実際の手すりは高さ2.2。腰の線だけでは上を通るため低い線でも確認。
	return workspace:Raycast(from - Vector3.new(0, 2, 0), to - from, lowBarrierParams) == nil
end

-- 範囲内の対象へ処理する（敵・設置物・象徴）。sightFrom があれば壁越しの対象を除く
type Shape = (pos: Vector3, radius: number, identity: Instance?) -> boolean

local function forTargets(attacker: Entity, shape: Shape, weapon: Weapon, sightFrom: Vector3?)
	local base = weapon.damage
	for _, target in entities do
		if target ~= attacker and target.alive and isEnemy(attacker, target) and shape(target.root.Position, BODY_RADIUS, target.model) then
			if
				not sightFrom
				or (
					if weapon.kind == "ground"
							or weapon.damageType == "physical_ranged"
							or weapon.damageType == "magic"
						then spellVisible(sightFrom, target.root.Position)
						else visible(sightFrom, target.root.Position)
				)
			then
				CombatService.damageEntity(attacker, target, weapon, base)
			end
		end
	end
	for _, p in table.clone(placeables) do
		if
			not p.removed
			and shape(p.part.Position, math.max(p.part.Size.X, p.part.Size.Z) / 2, p.part)
			and (
				not sightFrom
				or (
					if weapon.kind == "ground"
							or weapon.damageType == "physical_ranged"
							or weapon.damageType == "magic"
						then spellVisible(sightFrom, p.part.Position)
						else visible(sightFrom, p.part.Position)
				)
			)
		then
			if p.guildId == attacker.guildId then
				if weapon.repair and p.kind == "barricade" then
					local before = p.hp
					p.hp = math.min(p.maxHp, p.hp + weapon.repair)
					p.part:SetAttribute("Hp", p.hp)
					local restored = math.min(p.hp - before, p.enemyDamage)
					p.enemyDamage -= restored
					if attacker ~= p.owner then
						attacker.contribution.support += restored
					end
				end
			elseif base > 0 then
				damagePlaceable(attacker, p, base, weapon)
			end
		end
	end
	local sp = hooks.symbolPosition()
	if
		sp
		and base > 0
		and not (weapon.targetLock and weapon.targetLock.entity)
		and shape(sp, SYMBOL_RADIUS, workspace)
		and (
			not sightFrom
			or (
				if weapon.kind == "ground"
						or weapon.damageType == "physical_ranged"
						or weapon.damageType == "magic"
					then spellVisible(sightFrom, sp)
					else visible(sightFrom, sp)
			)
		)
	then
		hitSymbol(attacker, weapon)
	end
end

-- 技の実行 -------------------------------------------------------------

local function targetPosition(lock: any): Vector3
	if lock.entity and lock.entity.alive and entities[lock.entity.model] == lock.entity then
		lock.position = lock.entity.root.Position
	elseif lock.placeable and not lock.placeable.removed then
		lock.position = lock.placeable.part.Position
	end
	return lock.position
end
local function targetValid(e: Entity, w: Weapon): boolean
	local lock = w.targetLock
	if not lock then
		return true
	end
	local mode = SkillRules.mode(w)
	if mode == "projectile" or mode == "area" then
		targetPosition(lock)
		return true
	end
	if lock.invalid then
		return false
	end
	local a = lock.entity
	if a and (not a.alive or entities[a.model] ~= a or (mode ~= "ally" and not CombatService.canSee(e, a))) then
		return false
	end
	if lock.symbol and not hooks.symbolAttackable(e) then
		return false
	end
	if lock.placeable and (lock.placeable.removed or lock.placeable.hp <= 0) then
		return false
	end
	local pos = targetPosition(lock)
	return (pos - e.root.Position).Magnitude <= w.range and spellVisible(e.root.Position, pos)
end
local function selectSkillTarget(e: Entity, w: Weapon, dir: Vector3): any
	local friendly = SkillRules.mode(w) == "ally"
	local limit = math.min(w.range, SkillRules.SelectionLimit)
	local impaired = Combat.hasStatus(e.statuses, "blind", now()) or Combat.hasStatus(e.statuses, "darkness", now())
	local angleLimit = SkillRules.angle(w.range, impaired)
	local best: any = nil
	local bestAngle, bestDistance = math.huge, math.huge
	local function consider(pos: Vector3, a: Entity?, symbol: boolean, placed: Placeable?)
		local delta = pos - e.root.Position
		local distance, angle = delta.Magnitude, Combat.angleBetween(toVec(dir), toVec(delta))
		if
			distance <= limit
			and angle <= angleLimit
			and spellVisible(e.root.Position, pos)
			and (
				(placed ~= nil and (not best or not best.placeable))
				or (
					(placed ~= nil) == (best ~= nil and best.placeable ~= nil)
					and (angle < bestAngle - 0.001 or (math.abs(angle - bestAngle) <= 0.001 and distance < bestDistance))
				)
			)
		then
			bestAngle, bestDistance = angle, distance
			best = { entity = a, symbol = symbol, placeable = placed, position = pos, invalid = false }
		end
	end
	for _, a in entities do
		if a ~= e and a.alive and isEnemy(e, a) ~= friendly and (friendly or CombatService.canSee(e, a)) then
			-- 影縫いは足止めの条件がなくても指定できる（条件は発動の時点で見る。2026-10-28 会社 #349）
			local eligible = true
			if w.mechanic == "word_bind" then
				eligible = a.casting ~= nil
			end
			if eligible then
				consider(a.root.Position, a, false)
			end
		end
	end
	if not friendly and w.damage > 0 then
		for _, p in placeables do
			if not p.removed and p.guildId ~= e.guildId and p.part:GetAttribute("Decoy") == true then
				consider(p.part.Position, nil, false, p)
			end
		end
	end
	local symbol = hooks.symbolPosition()
	if not best and not friendly and symbol and hooks.symbolAttackable(e) and w.mechanic ~= "shadow_pin" and w.mechanic ~= "word_bind" then
		consider(symbol, nil, true)
	end
	return best
end

local function spawnProjectile(e: Entity, weapon: Weapon, dir: Vector3)
	local d = dir
	if weapon.targetLock then
		local delta = (weapon.targetLock.releasePosition or targetPosition(weapon.targetLock)) - e.root.Position
		local chosen = if delta.Magnitude > 0.01 then flat(delta) else dir
		-- Preserve the fan offset of throwing knives around the locked centre.
		if weapon.mechanic == "throw_knife" then
			local base = weapon.targetLock.direction or chosen
			local angle = math.atan2(dir.X, -dir.Z) - math.atan2(base.X, -base.Z)
			chosen = Vector3.new(chosen.X * math.cos(angle) - chosen.Z * math.sin(angle), 0, chosen.X * math.sin(angle) + chosen.Z * math.cos(angle))
		end
		d = chosen
	elseif weapon.aim == "assist" and not Combat.hasStatus(e.statuses, "blind", now()) and not Combat.hasStatus(e.statuses, "darkness", now()) then
		local targets: { Combat.Vec } = {}
		local priority: { Combat.Vec } = {}
		for _, t in entities do
			if t.alive and isEnemy(e, t) and CombatService.canSee(e, t) and spellVisible(e.root.Position, t.root.Position) then
				table.insert(targets, toVec(t.root.Position))
				if hooks.isOwnerGuild and hooks.isOwnerGuild(t.guildId) and not hooks.isOwnerGuild(e.guildId) then
					table.insert(priority, toVec(t.root.Position))
				end
			end
		end
		local sp = hooks.symbolPosition()
		if sp and hooks.symbolAttackable(e) and spellVisible(e.root.Position, sp) then
			table.insert(targets, toVec(sp))
		end
		local preferred, index =
			Combat.aimAssist(toVec(e.root.Position), toVec(dir), priority, Config.Combat.RangedAimAssistAngleDegrees, math.max(weapon.range, 10))
		local assisted = Combat.aimAssist(toVec(e.root.Position), toVec(dir), targets, Config.Combat.RangedAimAssistAngleDegrees, math.max(weapon.range, 10))
		local chosen = if index then preferred else assisted
		d = Vector3.new(chosen.x, 0, chosen.z)
	end
	local p: Projectile = {
		id = newId(),
		owner = e,
		weapon = weapon,
		position = e.root.Position,
		direction = d,
		remaining = weapon.range,
		hit = {},
	}
	table.insert(projectiles, p)
	fx({ t = "proj", id = p.id, origin = p.position, dir = d, speed = weapon.speed, range = weapon.range, weapon = weapon.id, guild = e.guildId })
end

-- 弾の当たり判定の太さ。弓の矢は太い当たり判定（＋ProjectileHitBonus）を使わず、体に実際に近い矢だけ当てる
-- （2026-10-22 会社：乱れ撃ちが吸い寄せられて見える → 弓の技すべてを1.5に）
local BOW_HIT_RADIUS = 1.5
local function projectileHitRadius(weapon: Weapon): number
	if weapon.system == "bow" then
		return BOW_HIT_RADIUS
	end
	return BODY_RADIUS + PROJECTILE_RADIUS + Config.Combat.ProjectileHitBonus
end
-- Find the first physical contact, including targets in front of a wall in the
-- same heartbeat. Explosive projectiles apply one area hit, never direct+area twice.
local function explosiveStep(p: Projectile, from: Vector3, step: number): (Vector3, boolean)
	local distance = step + 1
	local contacted: Instance? = nil
	local ray = workspace:Raycast(from, p.direction * step, wallParams)
	if ray then
		distance = (ray.Position - from).Magnitude
	end
	local function contact(pos: Vector3, radius: number, identity: Instance)
		local relative = pos - from
		local along = relative:Dot(p.direction)
		local perpendicular = (relative - p.direction * along).Magnitude
		if perpendicular <= radius then
			local entry = math.max(0, along - math.sqrt(math.max(0, radius * radius - perpendicular * perpendicular)))
			if along + radius >= 0 and entry <= step and entry < distance then
				distance = entry
				contacted = identity
			end
		end
	end
	for _, target in entities do
		if target.alive and isEnemy(p.owner, target) then
			contact(target.root.Position, BODY_RADIUS + PROJECTILE_RADIUS, target.model)
		end
	end
	for _, placed in placeables do
		if not placed.removed and (placed.kind ~= "trap" or placed.part:GetAttribute("Decoy") == true) and placed.guildId ~= p.owner.guildId then
			contact(placed.part.Position, math.max(placed.part.Size.X, placed.part.Size.Z) / 2, placed.part)
		end
	end
	local symbolPos = hooks.symbolPosition()
	if symbolPos and not (p.weapon.targetLock and p.weapon.targetLock.entity) and hooks.symbolAttackable(p.owner) then
		contact(symbolPos, SYMBOL_RADIUS + PROJECTILE_RADIUS, workspace)
	end
	local hit = distance <= step
	local pos = from + p.direction * (if hit then distance else step)
	if hit then
		local centre = toVec(pos)
		local sight = pos - p.direction * 0.1
		local areaWeapon = table.clone(p.weapon)
		areaWeapon.kind = "ground"
		forTargets(p.owner, function(target, radius, identity)
			return identity == contacted or Vector2.new(target.X - centre.x, target.Z - centre.z).Magnitude <= (p.weapon.radius or 0) + radius
		end, areaWeapon, sight)
		fx({ t = "burst", pos = pos, radius = p.weapon.radius, weapon = p.weapon.id, guild = p.owner.guildId })
	end
	return pos, hit
end

local function stepProjectiles(dt: number)
	for i = #projectiles, 1, -1 do
		local p = projectiles[i]
		local weapon = p.weapon
		local step = math.min((weapon.speed or 80) * dt, p.remaining)
		local from = p.position
		if weapon.radius and weapon.radius > 0 then
			local impact, hit = explosiveStep(p, from, step)
			p.position = impact
			p.remaining -= step
			if hit or p.remaining <= 0 then
				table.remove(projectiles, i)
				fx({ t = "projEnd", id = p.id, pos = impact })
			end
			continue
		end
		local to = from + p.direction * step
		local owner = p.owner
		local ray = workspace:Raycast(from, p.direction * step, wallParams)
		local wallDistance = if ray then (ray.Position - from).Magnitude else step
		local finished = ray ~= nil
		if ray then
			to = ray.Position
		end
		local contacts: { any } = {}
		local function contact(pos: Vector3, radius: number, kind: string, target: any)
			local delta = Vector3.new(pos.X - from.X, 0, pos.Z - from.Z)
			local along = delta:Dot(p.direction)
			local across = (delta - p.direction * along).Magnitude
			if across > radius or along + radius < 0 then
				return
			end
			local entry = math.max(0, along - math.sqrt(math.max(0, radius * radius - across * across)))
			if entry <= wallDistance and spellVisible(from, pos) then
				table.insert(contacts, { distance = entry, centre = along, kind = kind, target = target, pos = pos })
			end
		end
		for _, target in entities do
			if target.alive and isEnemy(owner, target) and not p.hit[target] then
				contact(target.root.Position, projectileHitRadius(weapon), "entity", target)
			end
		end
		for _, placed in placeables do
			if
				not placed.removed
				and placed.guildId ~= owner.guildId
				and not p.hit[placed]
				and (placed.kind ~= "trap" or placed.part:GetAttribute("Decoy") == true)
			then
				contact(placed.part.Position, math.max(placed.part.Size.X, placed.part.Size.Z) / 2, "placed", placed)
			end
		end
		local symbolPos = hooks.symbolPosition()
		if symbolPos and not (weapon.targetLock and weapon.targetLock.entity) and not p.hit.symbol and hooks.symbolAttackable(owner) then
			contact(symbolPos, SYMBOL_RADIUS + PROJECTILE_RADIUS, "symbol", nil)
		end
		table.sort(contacts, function(a, b)
			return if math.abs(a.distance - b.distance) < 0.0001 then a.centre < b.centre else a.distance < b.distance
		end)
		for _, hit in contacts do
			local stop = not weapon.pierce
			if hit.kind == "entity" then
				p.hit[hit.target] = true
				CombatService.damageEntity(owner, hit.target, weapon, weapon.damage)
			elseif hit.kind == "placed" then
				p.hit[hit.target] = true
				damagePlaceable(owner, hit.target, weapon.damage, weapon)
				stop = stop or hit.target.kind == "barricade"
			else
				p.hit.symbol = true
				hitSymbol(owner, weapon)
				stop = true
			end
			if stop then
				finished = true
				-- Never bend arrows into a character's centre on contact.
				to = from + p.direction * hit.distance
				break
			end
		end
		p.position = to
		p.remaining -= step
		if finished or p.remaining <= 0 then
			table.remove(projectiles, i)
			fx({ t = "projEnd", id = p.id, pos = to })
		end
	end
end

local function countOwned(e: Entity, kind: Types.PlaceKind): { Placeable }
	local list = {}
	for _, p in placeables do
		if p.owner == e and p.kind == kind then
			table.insert(list, p)
		end
	end
	return list
end

local TRAP_CLEAR_CHARACTER = 6 -- キャラからこれより近くには罠を置けない【仮調整】
local TRAP_CLEAR_SYMBOL = 14 -- 象徴からこれより近くには置けない【仮調整】
local TRAP_CLEAR_PLACEABLE = 6 -- ほかの設置物からこれより近くには置けない【仮調整】
function CombatService.trapBlocked(e: Entity, weapon: Weapon, target: Vector3): boolean
	local at = Vector3.new(target.X, 0, target.Z)
	local function near(pos: Vector3, distance: number): boolean
		return (Vector3.new(pos.X, 0, pos.Z) - at).Magnitude < distance
	end
	for _, other in entities do
		if other.alive and near(other.root.Position, TRAP_CLEAR_CHARACTER) then
			return true
		end
	end
	local sp = hooks.symbolPosition()
	if sp and near(sp, TRAP_CLEAR_SYMBOL) then
		return true
	end
	local same = {}
	for _, p in placeables do
		if not p.removed and p.owner == e and p.weapon.id == weapon.id then
			table.insert(same, p)
		end
	end
	local limit = if Loadout.bonus(e.passives, nil, "placement_master") > 0 then 2 else 1
	local replaced = if #same >= limit then same[1] else nil
	for _, p in placeables do
		-- Only the oldest trap actually removed by this placement is exempt.
		if not p.removed and p ~= replaced and near(p.part.Position, TRAP_CLEAR_PLACEABLE) then
			return true
		end
	end
	return false
end

local function place(e: Entity, weapon: Weapon, target: Vector3, dir: Vector3)
	local kind = weapon.placeKind :: Types.PlaceKind
	local limit = if kind == "decoy"
		then 1
		elseif weapon.system == "trap" then 1
			+ (if Loadout.bonus(e.passives, nil, "placement_master") > 0 then 1 else 0) -- 2026-10-20 会社：同じ種類は1個（名人で2個）
		elseif kind == "barricade" then Config.Combat.MaxBarricadesPerPlayer
		elseif kind == "trap" then Config.Combat.MaxTrapsPerPlayer
		else 1
	local mine = countOwned(e, weapon.placeKind :: Types.PlaceKind)
	if weapon.system == "trap" then
		for i = #mine, 1, -1 do
			if mine[i].weapon.id ~= weapon.id then
				table.remove(mine, i)
			end
		end
	end
	if #mine >= limit then
		CombatService.removePlaceable(mine[1]) -- 一番古いものを消す
	end
	local part = Instance.new("Part")
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	local index = groupIndexOf(e.guildId)
	local groundY = 0
	local down = workspace:Raycast(target + Vector3.new(0, 20, 0), Vector3.new(0, -40, 0), solidParams)
	if down then
		groundY = down.Position.Y
	end
	local pos = Vector3.new(target.X, groundY, target.Z)
	if kind == "barricade" then
		part.Name = "Barricade"
		part.Size = Vector3.new(12, 7, 1.5)
		part.CFrame = CFrame.lookAt(pos + Vector3.new(0, 3.5, 0), pos + Vector3.new(0, 3.5, 0) + dir)
		part.Material = Enum.Material.WoodPlanks
		part.Color = Color3.fromRGB(140, 100, 60)
		part.CollisionGroup = "Barricade" .. index
		if index == MAX_GROUP_GUILDS then
			for model, ally in entities do
				if ally.guildId == e.guildId then
					allowOverflowModel(part, model)
				end
			end
		end
	elseif kind == "trap" or kind == "decoy" then
		part.Name = if kind == "decoy" then "Decoy" else "Trap"
		part.Size = Vector3.new(3, 0.4, 3)
		part.CFrame = CFrame.new(pos + Vector3.new(0, 0.2, 0))
		part.Material = Enum.Material.Metal
		part.Color = Color3.fromRGB(90, 90, 95)
		part.CanCollide = false
		-- 罠は自分のチームにだけ見える（設計書 4.4・#109）。サーバーでは見えない状態で置き、
		-- 同じチームの人の画面だけで見えるようにする（Fx の罠の表示）
		part.Transparency = 1
	else
		part.Name = "RallyBanner"
		part.Size = Vector3.new(1, 10, 1)
		part.CFrame = CFrame.new(pos + Vector3.new(0, 5, 0))
		part.Material = Enum.Material.Wood
		part.Color = Color3.fromRGB(90, 70, 50)
		part.CanCollide = false
	end
	part:SetAttribute("GuildId", e.guildId)
	part:SetAttribute("Kind", kind)
	part:SetAttribute("Hp", weapon.placeHp)
	part:SetAttribute("MaxHp", weapon.placeHp)
	part:SetAttribute("Radius", weapon.radius or 0)
	CollectionService:AddTag(part, "Placeable")
	part.Parent = placeFolder
	local p: Placeable = {
		id = newId(),
		kind = weapon.placeKind :: Types.PlaceKind,
		owner = e,
		guildId = e.guildId,
		part = part,
		hp = weapon.placeHp or 1,
		maxHp = weapon.placeHp or 1,
		expiresAt = now() + (weapon.duration or 60),
		weapon = weapon,
		removed = false,
		enemyDamage = 0,
	}
	table.insert(placeables, p)
	fx({ t = "place", pos = pos, kind = kind, guild = e.guildId })
	return p
end

local function dash(e: Entity, weapon: Weapon, dir: Vector3)
	local distance = weapon.dashDistance or 16
	local from = e.root.Position
	local ray = workspace:Raycast(from, dir * distance, solidParams)
	local travel = if ray then math.max(0, (ray.Position - from).Magnitude - 2.5) else distance
	local to = from + dir * travel
	local a, b = toVec(from), toVec(to)
	-- 敵のバリケードで止まる
	for _, p in placeables do
		if p.kind == "barricade" and p.guildId ~= e.guildId then
			if Combat.segmentDistance(a, b, toVec(p.part.Position)) < 3 then
				local d = (p.part.Position - from):Dot(dir) - 3
				if d < travel then
					travel = math.max(0, d)
					to = from + dir * travel
					b = toVec(to)
				end
			end
		end
	end
	e.moveGraceUntil = now() + 1
	e.root.CFrame = CFrame.lookAt(to, to + dir)
	fx({ t = "dash", from = from, to = to, model = e.model })
	if basic then
		basic.moved(e, weapon)
	end
	forTargets(e, function(pos, r)
		return Combat.segmentDistance(a, b, toVec(pos)) <= r + 2.5
			or (weapon.id == "sword_rush" and Combat.inArc(b, toVec(dir), toVec(pos), 6, weapon.angle or 120, r))
	end, weapon, from)
	if weapon.id == "sword_rush" then
		fx({ t = "melee", origin = to, dir = dir, range = 6, angle = weapon.angle or 120, weapon = weapon.id, guild = e.guildId })
	end
end

local attackGeneration = 0

local function meteorRain(e: Entity, weapon: Weapon, center: Vector3)
	local generation = attackGeneration
	local count = weapon.meteorCount or 1
	local duration = weapon.meteorDuration or 0
	local fall = weapon.meteorFallSeconds or 0.45
	local radius = weapon.meteorImpactRadius or 4
	local spread = math.max(0, (weapon.radius or radius) - radius)
	for i = 1, count do
		local angle = math.random() * math.pi * 2
		local distance = math.sqrt(math.random()) * spread
		local impact = center + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
		if not spellVisible(center, impact) then
			continue
		end
		local delay = if count > 1 then (i - 1) * duration / (count - 1) else 0
		task.delay(delay, function()
			if generation ~= attackGeneration or not hooks.canFight() or (e.player and not e.player.Parent) then
				return
			end
			fx({ t = "meteor", pos = impact, radius = radius, duration = fall, guild = e.guildId, weapon = weapon.id })
			task.delay(fall, function()
				if generation ~= attackGeneration or not hooks.canFight() or (e.player and not e.player.Parent) then
					return
				end
				fx({ t = "burst", pos = impact, radius = radius, guild = e.guildId, weapon = weapon.id })
				local hits = if weapon.mechanic == "meteor" then 3 else 1
				local strike = table.clone(weapon)
				strike.damage = weapon.damage
				for pulse = 0, hits - 1 do
					task.delay(pulse * Config.CompanyCombat.MeteorHitInterval, function()
						if generation ~= attackGeneration or not hooks.canFight() or (e.player and not e.player.Parent) then
							return
						end
						forTargets(e, function(pos, r)
							return Vector2.new(pos.X - impact.X, pos.Z - impact.Z).Magnitude <= radius + r
						end, strike, impact)
					end)
				end
			end)
		end)
	end
end

local function initCompany()
	company = CompanyCombat.new({
		now = now,
		entities = CombatService.allEntities,
		enemy = isEnemy,
		current = function(e: Entity): boolean
			return entities[e.model] == e
		end,
		canFight = function(): boolean
			return hooks.canFight()
		end,
		generation = function(): number
			return attackGeneration
		end,
		locked = function(w: any): any
			return w.targetLock
		end,
		visible = spellVisible,
		canSee = CombatService.canSee,
		reveal = reveal,
		heal = heal,
		status = applyStatus,
		movement = updateMovement,
		settle = settleControl,
		note = noteSupport,
		fx = fx,
		projectile = spawnProjectile,
		damage = CombatService.damageEntity,
		area = forTargets,
		symbolRadius = SYMBOL_RADIUS,
		symbol = function(): Vector3?
			return hooks.symbolPosition()
		end,
		symbolAttackable = function(e: Entity): boolean
			return hooks.symbolAttackable(e)
		end,
		hitSymbol = hitSymbol,
		raycast = function(origin: Vector3, direction: Vector3): RaycastResult?
			return workspace:Raycast(origin, direction, wallParams)
		end,
		cooldown = function(e: Entity, slot: number)
			if e.player then
				skillResultEvent:FireClient(e.player, skillCooldownData(e, slot, true))
			end
		end,
	})
	basic = BasicCombat.new({
		now = now,
		entities = CombatService.allEntities,
		enemy = isEnemy,
		current = function(e: Entity)
			return entities[e.model] == e
		end,
		canFight = function()
			return hooks.canFight()
		end,
		generation = function()
			return attackGeneration
		end,
		locked = function(w: any): any
			return w.targetLock
		end,
		visible = spellVisible,
		meleeVisible = visible,
		canSee = CombatService.canSee,
		heal = heal,
		status = applyStatus,
		settle = settleControl,
		movement = updateMovement,
		note = noteSupport,
		fx = fx,
		projectile = spawnProjectile,
		area = forTargets,
		damage = CombatService.damageEntity,
		poison = poisonTarget,
		knock = knockback,
		reveal = reveal,
		interrupt = function(e: Entity)
			interruptCast(e)
			company.interrupted(e)
		end,
		interruptCredit = function(e: Entity, target: Entity)
			local t = now()
			settleControl(target, t)
			local used = 0
			for i = #target.controlHistory, 1, -1 do
				local row = target.controlHistory[i]
				if t - row.at >= 10 then
					table.remove(target.controlHistory, i)
				else
					used += row.points
				end
			end
			local points = math.min(5, math.max(0, 10 - used))
			e.contribution.support += points * 10
			if points > 0 then
				table.insert(target.controlHistory, { at = t, points = points })
			end
		end,
		placements = function()
			return placeables
		end,
		symbolRadius = SYMBOL_RADIUS,
		place = place,
		remove = CombatService.removePlaceable,
		raycast = function(o: Vector3, d: Vector3)
			return workspace:Raycast(o, d, wallParams)
		end,
		target = function(e: Entity, dir: Vector3, range: number, w: any)
			if w and w.targetLock then
				return w.targetLock.entity
			end
			local best, turn = nil, math.huge

			for _, a in entities do
				if a ~= e and a.alive and isEnemy(e, a) and CombatService.canSee(e, a) and visible(e.root.Position, a.root.Position) then
					local d = a.root.Position - e.root.Position
					local angle = Combat.angleBetween(toVec(dir), toVec(d))
					local impaired = Combat.hasStatus(e.statuses, "blind", now()) or Combat.hasStatus(e.statuses, "darkness", now())
					local limit = SkillRules.angle(range, impaired)
					if d.Magnitude <= range and angle <= limit and angle < turn then
						best, turn = a, angle
					end
				end
			end
			return best
		end,
		move = function(e: Entity, goal: Vector3, teleport: boolean): boolean
			local from = e.root.Position
			local delta = goal - from
			if delta.Magnitude < 0.01 then
				return true
			end
			if not teleport and (not passable(from, goal) or workspace:Raycast(from - Vector3.new(0, 2, 0), delta, lowBarrierParams)) then
				return false
			end
			if teleport and workspace:Raycast(goal, Vector3.new(0, 0.1, 0), solidParams) then
				return false
			end
			for _, p in placeables do
				if
					not p.removed
					and p.kind == "barricade"
					and p.guildId ~= e.guildId
					and Combat.segmentDistance(toVec(from), toVec(goal), toVec(p.part.Position)) < 3
				then
					return false
				end
			end
			e.moveGraceUntil = now() + 1.5
			e.root.CFrame = CFrame.lookAt(goal, goal + flat(delta))
			fx({ t = "dash", from = from, to = goal, model = e.model })
			return true
		end,
		decoy = function(p: any, e: Entity)
			local model = Instance.new("Model")
			model.Name = "DecoyAppearance"
			local offset = CFrame.new(p.part.Position + Vector3.new(0, 3, 0)) * e.root.CFrame:Inverse()
			for _, part in e.model:GetDescendants() do
				if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
					local clone = part:Clone()
					for _, d in clone:GetDescendants() do
						-- Cloning a limb retains references to attachments/parts outside that limb.
						-- New R15 AnimationConstraints and WeldConstraints are not JointInstances:
						-- anchoring a visual copy while those survive can tether the real character.
						if d:IsA("JointInstance") or d:IsA("Constraint") or d:IsA("WeldConstraint") or d:IsA("BodyMover") or d:IsA("LuaSourceContainer") then
							d:Destroy()
						end
					end
					clone.Anchored = true
					clone.CanCollide = false
					clone.CanTouch = false
					clone.CanQuery = false
					clone.CFrame = offset * part.CFrame
					clone.Parent = model
				end
			end
			model.Parent = p.part
			p.part.Size = Vector3.new(3, 5, 2)
			p.part.CFrame += Vector3.new(0, 2.5, 0)
		end,
		directSymbol = function(e: Entity, w: Weapon, dir: Vector3)
			local p = w.targetLock and w.targetLock.placeable
			if p then
				if not p.removed and (p.part.Position - e.root.Position).Magnitude <= w.range + 2 and spellVisible(e.root.Position, p.part.Position) then
					damagePlaceable(e, p, w.damage, w)
					fx({ t = "melee", origin = e.root.Position, dir = dir, range = w.range, angle = 60, weapon = w.id, guild = e.guildId })
				end
				return
			end
			local pos = hooks.symbolPosition()
			if not pos or not hooks.symbolAttackable(e) then
				return
			end
			if (pos - e.root.Position).Magnitude > w.range + SYMBOL_RADIUS or not spellVisible(e.root.Position, pos) then
				return
			end
			if not (w.targetLock and w.targetLock.symbol) and not Combat.inArc(toVec(e.root.Position), toVec(dir), toVec(pos), w.range, 60, SYMBOL_RADIUS) then
				return
			end
			hitSymbol(e, w)
			fx({ t = "melee", origin = e.root.Position, dir = dir, range = w.range, angle = 60, weapon = w.id, guild = e.guildId })
		end,
		steal = function(e: Entity, a: Entity)
			company.steal(e, a)
		end,
		cooldown = function(e: Entity, slot: number)
			if e.player then
				skillResultEvent:FireClient(e.player, skillCooldownData(e, slot, true))
			end
		end,
	})
end

local function execute(e: Entity, weapon: Weapon, dir: Vector3, target: Vector3?)
	local lock = weapon.targetLock
	if lock then
		if not targetValid(e, weapon) then
			fx({ t = "skill", weapon = weapon.id, model = e.model, origin = e.root.Position, dir = dir, guild = e.guildId })
			return
		end
		local delta = targetPosition(lock) - e.root.Position
		if delta.Magnitude > 0.01 then
			dir = flat(delta)
		end
		lock.direction = dir
		if SkillRules.mode(weapon) == "projectile" then
			lock.releasePosition = targetPosition(lock)
		end
	end
	if weapon.mechanic ~= "shadow_hide" and weapon.mechanic ~= "shadow_step" then
		reveal(e)
	end
	local origin = e.root.Position
	-- 技を出した瞬間（#177・#178：どの技でも、技ごとの出だしの演出と音をクライアントが出す）
	fx({ t = "skill", weapon = weapon.id, model = e.model, origin = origin, dir = dir, target = target, guild = e.guildId })
	if lock and lock.placeable and (weapon.mechanic == "drain" or weapon.mechanic == "explosion") then
		local p = lock.placeable
		local before = p.hp
		damagePlaceable(e, p, weapon.damage, weapon)
		if weapon.mechanic == "drain" then
			heal(e, math.max(0, before - p.hp), e)
		end
		fx({ t = "companyArea", pos = lock.position, radius = 4, duration = 0.6, kind = weapon.mechanic })
		return
	end
	if
		lock
		and (
			weapon.mechanic == "shadow_bind"
			or weapon.mechanic == "shadow_pin"
			or weapon.mechanic == "word_bind"
			or weapon.mechanic == "shadow_step"
			or weapon.mechanic == "drain"
		)
	then
		if lock.entity then
			-- 影縫い：発動の時点で相手が鈍足・移動不可・スタン・氷結のどれでもなければ不発（CT には入る。#349）
			if weapon.mechanic == "shadow_pin" then
				local held = false
				for _, kind in { "slow", "root", "stun", "freeze" } do
					if Combat.hasStatus(lock.entity.statuses, kind, now()) then
						held = true
					end
				end
				if not held then
					return
				end
			end
			CombatService.damageEntity(e, lock.entity, weapon, weapon.damage)
			if weapon.mechanic == "drain" then
				fx({ t = "companyBolt", from = origin, model = lock.entity.model, kind = "drain" })
			end
		elseif lock.symbol then
			hitSymbol(e, weapon)
		end
		return
	end
	if lock and weapon.mechanic == "whirlwind" then
		local moving = table.clone(weapon)
		moving.dashDistance = math.min(35, (targetPosition(lock) - origin).Magnitude)
		dash(e, moving, dir)
		return
	end
	if basic and basic.execute(e, weapon, dir, target) then
		return
	end
	if company.execute(e, weapon, dir, target) then
		return
	end
	local skillTime = now()
	local speed = scope(e, weapon, "skill_speed")
	if speed > 0 then
		e.passiveSpeed = speed
		e.passiveSpeedUntil = skillTime + Config.SystemTuning.SkillWindow
	end
	local guard = scope(e, weapon, "skill_guard")
	if guard > 0 then
		e.passiveGuard = guard
		e.passiveGuardUntil = skillTime + Config.SystemTuning.SkillWindow
	end
	if scope(e, weapon, "skill_regen") > 0 then
		e.regenStarted = skillTime
		e.regenUntil = skillTime + Config.SystemTuning.RegenSeconds
		e.regenNext = skillTime + 1
	end
	updateMovement(e)
	if weapon.kind == "melee" then
		if weapon.combo then
			local single = table.clone(weapon)
			single.combo = nil
			local generation = attackGeneration
			for hit = 1, Config.SystemTuning.ComboHits do
				task.delay((hit - 1) * Config.SystemTuning.ComboInterval, function()
					if e.alive and entities[e.model] == e and generation == attackGeneration then
						fx({
							t = "melee",
							origin = e.root.Position,
							dir = dir,
							range = weapon.range,
							angle = weapon.angle or 90,
							weapon = weapon.id,
							guild = e.guildId,
						})
						forTargets(e, function(pos, r)
							return Combat.inArc(toVec(e.root.Position), toVec(dir), toVec(pos), weapon.range, weapon.angle or 90, r)
						end, single, e.root.Position)
					end
				end)
			end
			return
		end
		local angle = weapon.angle or 60
		fx({ t = "melee", origin = origin, dir = dir, range = weapon.range, angle = angle, weapon = weapon.id, guild = e.guildId })
		forTargets(e, function(pos, r)
			return Combat.inArc(toVec(origin), toVec(dir), toVec(pos), weapon.range, angle, r)
		end, weapon, origin)
	elseif weapon.kind == "projectile" then
		spawnProjectile(e, weapon, dir)
	elseif weapon.kind == "ground" then
		local center = target or (origin + dir * weapon.range * 0.6)
		local hit = workspace:Raycast(origin, center - origin, wallParams)
		if hit then
			center = hit.Position - (center - origin).Unit * 0.5
		end
		local radius = radiusOf(e, weapon)
		if weapon.meteorCount then
			meteorRain(e, weapon, center)
			return
		end
		fx({ t = "burst", pos = center, radius = radius, weapon = weapon.id, guild = e.guildId })
		if weapon.poison then
			local generation = attackGeneration
			for tick = 0, Config.SystemTuning.PoisonCloudSeconds - 1 do
				task.delay(tick, function()
					if entities[e.model] ~= e or generation ~= attackGeneration then
						return
					end
					for _, other in entities do
						if
							other.alive
							and isEnemy(e, other)
							and (other.root.Position - center).Magnitude <= radius + BODY_RADIUS
							and spellVisible(center, other.root.Position)
						then
							poisonTarget(e, other, weapon)
						end
					end
				end)
			end
		end
		if weapon.heal then
			for _, other in entities do
				if
					other.alive
					and not isEnemy(e, other)
					and (other.root.Position - center).Magnitude <= radius + BODY_RADIUS
					and spellVisible(center, other.root.Position)
				then
					heal(other, weapon.heal * (1 + scope(e, weapon, "heal")), e)
				end
			end
		end
		forTargets(e, function(pos, r)
			return Vector2.new(pos.X - center.X, pos.Z - center.Z).Magnitude <= radius + r
		end, weapon, center)
	elseif weapon.kind == "dash" then
		dash(e, weapon, dir)
	elseif weapon.kind == "self" then
		local t = now()
		local duration = (weapon.duration or 3) + scope(e, weapon, "buff_duration")
		if weapon.stealth then
			e.stealthUntil = t + Config.SystemTuning.StealthSeconds
			e.model:SetAttribute("Stealthed", true)
		end
		if weapon.reveal then
			local contacts = {}
			for _, other in entities do
				if other.alive and isEnemy(e, other) and (other.root.Position - origin).Magnitude <= Config.SystemTuning.RevealRadius then
					reveal(other)
					other.revealSources[e] = { endsAt = t + Config.SystemTuning.RevealSeconds, points = 0, windowAt = t }
					table.insert(contacts, { model = other.model, pos = other.root.Position })
				end
			end
			for _, ally in entities do
				if ally.player and not isEnemy(e, ally) then
					Net.event("RevealContacts"):FireClient(ally.player, contacts, Config.SystemTuning.RevealSeconds)
				end
			end
		end
		local allies = { e }
		if weapon.radius then
			for _, other in entities do
				if other ~= e and other.alive and not isEnemy(e, other) and (other.root.Position - origin).Magnitude <= weapon.radius then
					table.insert(allies, other)
				end
			end
		end
		for _, a in allies do
			if weapon.heal then
				heal(a, weapon.heal * (1 + scope(e, weapon, "heal")), e)
			end
			if weapon.buffDamage then
				a.damageBuffLayers[e] = { value = weapon.buffDamage, endsAt = t + duration }
				if weapon.buffDamage >= a.damageBuff or t >= a.damageBuffUntil then
					a.damageBuff = weapon.buffDamage
					a.damageBuffUntil = t + duration
					a.damageBuffOwner = e
				end
			end
			if a == e and weapon.system == "scripture" and (weapon.guard or weapon.buffDamage) then
				e.passiveGuard = scope(e, weapon, "buff_guard")
				e.passiveGuardUntil = t + duration
			end
			if weapon.guard then
				local old = a.guardLayers[e]
				a.guardLayers[e] = { value = math.max(if old and t < old.endsAt then old.value else 0, weapon.guard), endsAt = t + duration }
				if t >= a.guardUntil or weapon.guard > a.guard then
					a.guardOwner = e
				end
				a.guard = math.max(if t < a.guardUntil then a.guard else 0, weapon.guard)
				a.guardUntil = t + duration
			end
			if weapon.id == "banner_charge" then
				a.speedBuff = 0.3
				a.speedBuffUntil = t + duration
				updateMovement(a)
				task.delay(duration + 0.05, function()
					updateMovement(a)
				end)
			end
			if not weapon.stealth then
				fx({ t = "buff", model = a.model, duration = duration, weapon = weapon.id })
			end
		end
	elseif weapon.kind == "place" then
		place(e, weapon, target or (origin + dir * 8), dir)
	end
end

function CombatService.useSkill(e: Entity, slot: number, dirIn: Vector3?, targetIn: Vector3?): (boolean, string?)
	if not hooks.canFight() then
		return false, "skill.notYet"
	end
	if not e.alive then
		return false, "skill.dead"
	end
	-- 設計書 11.1b G-11: スタート地点（無敵エリア）の中では技を使えない
	if hooks.isStartArea and hooks.isStartArea(e.root.Position) then
		return false, "skill.safeZone"
	end
	local weaponId = e.actives[slot]
	if weaponId and not Release.item(weaponId) and not ContentAccess.test(e.player) then
		return false, "skill.noWeapon"
	end
	local weapon = if weaponId then Weapons.byId[weaponId] else nil
	if not weapon then
		return false, "skill.noWeapon"
	end
	local t = now()
	if e.casting then
		return false, "skill.casting"
	end
	if
		not Combat.canAct(e.statuses, t)
		or Combat.hasStatus(e.statuses, "barrier", t)
		or (weapon.damageType == "magic" and Combat.hasStatus(e.statuses, "silence", t))
	then
		return false, "skill.disabled"
	end
	if (e.cooldowns[slot] or 0) > t + 0.05 then
		return false, "skill.cooldown"
	end
	if e.gcdUntil > t + 0.05 then
		return false, nil -- 技と技の間の短い待ち時間（お知らせは出さない）
	end
	local ratio = SkillTiming.ratio(weapon, e.cooldowns[slot] or t, t, if e.skillClock then e.skillClock.tornado else 0)
	local charged = SkillTiming.prepare(weapon, ratio)
	charged.range = SkillRules.range(charged)
	weapon = charged
	-- 向き：クライアントの向き（なければキャラの正面）
	local dir = if dirIn and dirIn.Magnitude > 0.01 then flat(dirIn) else flat(e.root.CFrame.LookVector)
	local target: Vector3? = nil
	if weapon.aim == "ground" then
		-- All devices select direction; placement distance is authoritative and fixed.
		if targetIn then
			local wanted = targetIn - e.root.Position
			if Vector3.new(wanted.X, 0, wanted.Z).Magnitude > 0.01 then
				dir = flat(wanted)
			end
		end
		target = SpellAim.target(e.root.Position, dir, weapon.range, wallParams)
	end
	-- 罠を置けない場所（2026-10-20 会社決定）：キャラ・象徴・ほかの設置物の近く。足元に置く・象徴のまわりに
	-- 敷き詰めるのは強すぎるため。置けないときはクールタイムを使わずに断る
	if weapon.kind == "place" and weapon.placeKind == "trap" and target and CombatService.trapBlocked(e, weapon, target) then
		return false, "skill.placeBlocked"
	end
	if SkillRules.needsTarget(weapon) then
		charged.targetLock = selectSkillTarget(e, weapon, dir)
		if not charged.targetLock then
			return false, "skill.noTarget"
		end
	end
	-- キャラの向きをそろえる
	if not e.player then
		e.root.CFrame = CFrame.lookAt(e.root.Position, e.root.Position + dir)
	end
	endProtection(e) -- 技を使ったら無敵は解ける
	if basic then
		basic.begin(e, charged)
	end
	weapon = charged
	local castTime = company.castTime(e, weapon) * (1 - math.min(Loadout.Caps.castReduction, e.stats.castReduction))
	local duration = castTime + weapon.cooldown * (1 - scope(e, weapon, "cooldown"))
	e.cooldowns[slot] = t + duration
	if e.skillClock then
		e.skillClock.durations[weapon.id] = duration
	end
	e.gcdUntil = t + math.max(castTime, Config.Combat.GlobalCooldown)
	if e.player then
		local data = skillCooldownData(e, slot)
		data.castUntil = t + castTime
		skillResultEvent:FireClient(e.player, data)
	end
	if castTime <= 0.01 then
		company.onUse(e, slot, weapon)
		execute(e, weapon, dir, target)
		return true, nil
	end
	castToken += 1
	local token = castToken
	e.casting = { token = token, slot = slot, endsAt = t + castTime, weapon = weapon }
	company.castStarted(e, castTime)
	e.model:SetAttribute("CastDirection", dir)
	updateMovement(e)
	local preview: Vector3? = target
	if not preview then
		preview = company.previewTarget(e, weapon, dir)
	end
	if not preview and weapon.damageType == "magic" and weapon.kind == "projectile" and weapon.range > 0 then
		local hit = workspace:Raycast(e.root.Position, dir * weapon.range, wallParams)
		local reach: Vector3 = if hit then hit.Position else e.root.Position + dir * weapon.range
		local nearest = (reach - e.root.Position).Magnitude
		for _, other in entities do
			if other ~= e and other.alive and isEnemy(e, other) then
				local offset = other.root.Position - e.root.Position
				local ahead = offset:Dot(dir)
				local across = (offset - dir * ahead).Magnitude
				if ahead > 0 and ahead < nearest and across <= BODY_RADIUS then
					nearest = ahead
					reach = other.root.Position
				end
			end
		end
		preview = reach
	end
	fx({
		t = "cast",
		model = e.model,
		duration = castTime,
		weapon = weapon.id,
		pos = preview,
		radius = weapon.radius,
		dir = dir,
		guild = e.guildId,
		placeKind = weapon.placeKind, -- 罠を置くときは、敵の画面に置く場所を出さない
	})
	task.delay(castTime, function()
		local c = e.casting
		if not c or c.token ~= token then
			return -- 気絶・封印・死亡で中断された
		end
		e.casting = nil
		updateMovement(e)
		if e.alive and Combat.canAct(e.statuses, now()) and hooks.canFight() then
			local releaseDir = e.model:GetAttribute("CastDirection")
			local finalDir = if typeof(releaseDir) == "Vector3" then releaseDir else dir
			local finalTarget = target
			-- 地面を指定する技は、詠唱を始めた瞬間の位置で発動する（2026-10-20 会社：詠唱中に照準を動かしても変えない）
			if weapon.aim == "ground" then
				finalDir = dir
				finalTarget = target or SpellAim.target(e.root.Position, dir, weapon.range, wallParams)
			end
			company.onUse(e, slot, weapon)
			execute(e, weapon, finalDir, finalTarget)
		end
	end)
	return true, nil
end

-- 定期処理 -------------------------------------------------------------

-- 移動の見張り：プレイヤーのキャラ（クライアントが動かしている）が、許される速さより速く動いたら
-- 最後に正常だった位置へ戻す。通信の揺れで誤検知しないよう、経過時間に応じて許す距離を広げ、
-- 続けて 2 回はみ出したときだけ戻す。突進・吹き飛ばし・復活の直後は見ない。
local MOVE_SLACK = 6
local MOVE_FACTOR = 1.6

function CombatService.guardMovement()
	local t = now()
	for _, e in entities do
		if e.player and e.alive then
			local pos = e.root.Position
			local moved = Vector2.new(pos.X - e.lastPos.X, pos.Z - e.lastPos.Z).Magnitude
			local allowed = e.humanoid.WalkSpeed * (t - e.lastPosAt) * MOVE_FACTOR + MOVE_SLACK
			if t < e.moveGraceUntil or moved <= allowed then
				e.moveViolations = 0
				if t >= e.moveGraceUntil then
					e.contribution.moved += moved -- お金の計算用（突進などは数えない）
				end
				e.lastPos = pos
				e.lastPosAt = t
			else
				e.moveViolations += 1
				if e.moveViolations >= 2 then
					GuardLog.record(e.player, "movement", moved, allowed)
					warn(`[Guard] {e.name} の移動が速すぎるため戻しました（{math.floor(moved)} > {math.floor(allowed)}）`)
					e.root.CFrame = CFrame.new(e.lastPos) * e.root.CFrame.Rotation
					e.root.AssemblyLinearVelocity = Vector3.zero
					e.moveViolations = 0
					e.lastPosAt = t
				end
			end
		end
	end
end

local function tickSlow()
	local t = now()
	-- 旗の重複は毎回最大値を選び直す。撤去された強い旗を弱い旗で延長しない。
	for _, e in entities do
		company.tick(e)
		if basic then
			basic.tick(e)
		end
		syncStatusAttributes(e, t)
		e.model:SetAttribute("Blinded", Combat.hasStatus(e.statuses, "blind", t))
		e.model:SetAttribute("Darkened", Combat.hasStatus(e.statuses, "darkness", t))
		e.damageBuff, e.damageBuffUntil, e.damageBuffOwner = 0, 0, nil
		for source, layer in e.damageBuffLayers do
			if t >= layer.endsAt then
				e.damageBuffLayers[source] = nil
			elseif layer.value > e.damageBuff then
				e.damageBuff = layer.value
				e.damageBuffUntil = layer.endsAt
				e.damageBuffOwner = source
			end
		end
		if e.stealthUntil > 0 and t >= e.stealthUntil then
			reveal(e)
		end
		if e.poison then
			local poison = e.poison
			local interval = if basic then basic.poisonInterval(e) else 10
			if interval ~= (poison :: any).interval then
				(poison :: any).interval = interval
				poison.nextTick = math.min(poison.nextTick, t + interval)
			end
			while e.alive and poison.nextTick <= t and poison.nextTick <= poison.endsAt do
				poison.nextTick += interval
				local tickWeapon = table.clone(poison.weapon)
				tickWeapon.tickDamage = true
				tickWeapon.mechanic = nil
				tickWeapon.poison = nil
				tickWeapon.status = nil
				tickWeapon.knockback = nil
				CombatService.damageEntity(poison.owner, e, tickWeapon, poison.damage)
			end
			if t >= poison.endsAt or not e.alive then
				e.poison = nil
				e.poisonImmuneUntil = poison.endsAt + Config.Combat.StatusReapplyCooldown
				e.model:SetAttribute("Poisoned", false)
				e.model:SetAttribute("Burning", false)
			end
		end
		while e.alive and e.regenNext > 0 and e.regenNext <= t and e.regenNext <= e.regenUntil do
			if e.lastDamagedAt > e.regenStarted then
				e.regenUntil = 0
				break
			end
			e.regenNext += 1
			heal(e, Config.SystemTuning.RegenPerSecond, nil)
		end
	end
	-- 自然回復
	for _, e in entities do
		if e.alive and e.stats.regen > 0 and t - e.lastDamagedAt >= Config.Combat.RegenOutOfCombatSeconds then
			heal(e, e.stats.regen * 0.5, nil)
		end
	end
	-- 旗の鼓舞
	for _, p in placeables do
		if p.kind == "banner" then
			local r = p.weapon.radius or 12
			for _, e in entities do
				if e.alive and e.guildId == p.guildId and (e.root.Position - p.part.Position).Magnitude <= r then
					if t >= e.damageBuffUntil or (p.weapon.buffDamage or 0.1) > e.damageBuff then
						e.damageBuffOwner = p.owner
					end
					e.damageBuff = math.max(if t < e.damageBuffUntil then e.damageBuff else 0, p.weapon.buffDamage or 0.1)
					e.damageBuffUntil = t + 0.7
				end
			end
		end
	end
	-- 期限切れの設置物
	for _, p in table.clone(placeables) do
		if t >= p.expiresAt then
			CombatService.removePlaceable(p)
		end
	end
	-- 状態異常の切れ目で移動速度を戻す・動いたら無敵を解く
	for _, e in entities do
		updateMovement(e)
		checkProtection(e)
		-- 設計書 11.1b G-11: 守りギルドはスタート地点（無敵エリア）に入れない
		local isOwner = hooks.isOwnerGuild ~= nil and hooks.isOwnerGuild(e.guildId)
		if hooks.isStartArea and e.alive then
			local inStart = hooks.isStartArea(e.root.Position)
			if isOwner and inStart then
				local p = e.root.Position
				e.moveGraceUntil = math.max(e.moveGraceUntil, now() + 1)
				e.root.CFrame = CFrame.new(p.X, p.Y, -2)
			end
		end
	end
	CombatService.guardMovement()
end

local function tickHealAura()
	for _, e in entities do
		if e.alive and e.stats.healAura > 0 then
			for _, other in entities do
				-- 自分は含めない（支援用の効果なので周りの味方だけ）
				if other ~= e and other.alive and other.guildId == e.guildId and (other.root.Position - e.root.Position).Magnitude <= 14 then
					heal(other, e.stats.healAura, e)
				end
			end
		end
	end
end

local function tickTraps()
	for _, p in table.clone(placeables) do
		if p.kind == "trap" and not p.removed and not (p :: any).basic then
			local r = (p.weapon.radius or 4)
			for _, e in entities do
				if e.alive and not e.protected and e.guildId ~= p.guildId and (e.root.Position - p.part.Position).Magnitude <= r then
					CombatService.damageEntity(p.owner, e, p.weapon, p.weapon.damage)
					CombatService.removePlaceable(p)
					break
				end
			end
		end
	end
end

-- 試合の区切りで設置物・弾を片づける
function CombatService.clearAll()
	for _, bank in skillClocks do
		table.clear(bank.ready)
		table.clear(bank.durations)
		bank.tornado = 0
		bank.last = now()
	end
	if company then
		company.clear()
		if basic then
			basic.clear()
		end
	end
	attackGeneration += 1
	for _, e in entities do
		reveal(e)
		e.poison = nil
		e.model:SetAttribute("Poisoned", false)
		e.model:SetAttribute("Frozen", false)
		for _, attr in STATUS_ATTRS do
			e.model:SetAttribute(attr, false)
		end
		e.model:SetAttribute("Blinded", false)
		e.model:SetAttribute("Darkened", false)
		e.model:SetAttribute("DarkFieldUntil", 0)
		e.model:SetAttribute("LightFieldUntil", 0)
		e.model:SetAttribute("FastCastReady", false)
		e.model:SetAttribute("TornadoCharge", 0)
		e.model:SetAttribute("ShadowActive", false)
		e.statuses = Combat.newStatusState()
		e.casting = nil
		e.damageBuff, e.damageBuffUntil, e.damageBuffOwner = 0, 0, nil
		e.guard, e.guardUntil, e.guardOwner = 0, 0, nil
		table.clear(e.guardLayers)
		updateMovement(e)
		e.passiveGuardUntil = 0
		e.passiveSpeedUntil = 0
		e.regenUntil = 0
		table.clear(e.damageBuffLayers)
		table.clear(e.revealSources)
	end
	for _, p in table.clone(placeables) do
		CombatService.removePlaceable(p)
	end
	table.clear(projectiles)
	refreshWallParams()
end

function CombatService.takeWeaponDamage(): { [string]: number }
	local copy = weaponDamage
	weaponDamage = {}
	return copy
end

-- サーバーがキャラを動かすとき（雑談ルームへ移すなど）に、移動の見張りを少し止める
function CombatService.graceMovement(model: Model, seconds: number)
	local e = entities[model]
	if e then
		e.moveGraceUntil = now() + seconds
	end
end

-- 戦闘員から外す（ロビーの練習場から出たとき）。移動の速さと衝突を元に戻す
function CombatService.unregister(model: Model)
	-- 起き上がりなどで、もう消えたキャラのこともある（そのときは属性に触らず、記録だけ片付ける）
	pcall(function()
		model:SetAttribute("Stealthed", false)
		model:SetAttribute("Poisoned", false)
	end)
	disconnectEntity(model)
	local e = entities[model]
	if not e then
		return
	end
	CombatService.removePlaceablesOf(e)
	for _, p in placeables do
		if p.kind == "barricade" then
			for _, child in p.part:GetChildren() do
				if child:IsA("NoCollisionConstraint") and child.Part1 and child.Part1:IsDescendantOf(model) then
					child:Destroy()
				end
			end
		end
	end
	entities[model] = nil
	e.alive = false
	e.casting = nil
	if e.forceField then
		e.forceField:Destroy()
		e.forceField = nil
	end
	pcall(function()
		model:SetAttribute("Combatant", nil)
		CollectionService:RemoveTag(model, "Combatant")
		for _, attribute in
			{ "Poisoned", "Frozen", "Burning", "Blinded", "Darkened", "FastCastReady", "StatusStun", "StatusRoot", "StatusSlow", "StatusSilence" }
		do
			model:SetAttribute(attribute, false)
		end
		model:SetAttribute("Protected", nil)
		setModelGroup(model, "Default")
		if e.humanoid.Health > 0 then
			e.humanoid.WalkSpeed = if e.player
					and table.find(Config.AdminUserIds, e.player.UserId)
					and AdminLayout.contains(e.root.Position)
				then AdminLayout.FastWalkSpeed
				else Config.Character.BaseWalkSpeed
			e.humanoid.JumpPower = 0
			e.humanoid.MaxHealth = 100
			e.humanoid.Health = 100
		end
	end)
end

-- 登録済みエンティティの装備・武器を安全・リアルタイムに更新する（練習場や装備切り替えなど）
function CombatService.updateLoadout(e: Entity, actives: { string }, passives: { string }): boolean
	if not e.alive then
		return false
	end
	local testing = ContentAccess.test(e.player)
	actives, passives = Release.ids(actives, testing), Release.ids(passives, testing)
	CombatService.removePlaceablesOf(e)
	e.casting = nil
	e.actives = actives
	bindSkillClock(e)
	e.passives = table.clone(passives)
	local stats = Loadout.computeStats(passives)
	e.stats = stats
	local h = e.humanoid
	if h.Health > 0 then
		h.MaxHealth = stats.maxHp
		h.Health = math.min(h.Health, stats.maxHp)
	end
	if basic then
		basic.register(e)
	end
	updateMovement(e)
	sendSkillLoadout(e)
	return true
end

function CombatService.start(h: Hooks)
	initCompany()
	hooks = h
	if workspace:GetAttribute("CombatStarted") then
		refreshWallParams()
		return -- ロビー練習場からStudio戦場へ移る際、接続と更新ループを二重にしない
	end
	workspace:SetAttribute("CombatStarted", true)
	fxEvent = Net.event("Fx")
	skillResultEvent = Net.event("SkillResult")
	placeFolder = Instance.new("Folder")
	placeFolder.Name = "Placeables"
	placeFolder.Parent = workspace
	refreshWallParams()

	local limiter = Net.rateLimiter(12, 12, function(player)
		GuardLog.record(player, "skillRate")
	end)
	Net.event("UseSkill").OnServerEvent:Connect(function(player: Player, slot: any, payload: any)
		if not limiter(player) then
			return
		end
		if typeof(slot) ~= "number" or slot ~= slot or slot < 1 or slot > 12 then
			GuardLog.record(player, "skillPayload")
			return
		end
		local e = CombatService.entityOf(player)
		if not e then
			return
		end
		local dir: Vector3? = nil
		local target: Vector3? = nil
		if typeof(payload) == "table" then
			if payload.dir ~= nil and not finiteVector(payload.dir) then
				GuardLog.record(player, "skillPayload")
				return
			end
			if payload.target ~= nil and not finiteVector(payload.target) then
				GuardLog.record(player, "skillPayload")
				return
			end
			if payload.dir ~= nil then
				dir = payload.dir
			end
			if payload.target ~= nil then
				target = payload.target
			end
		end
		if typeof(payload) == "table" and payload.updateAim == true then
			if e.casting and e.casting.slot == math.floor(slot) and dir and dir.Magnitude > 0.01 then
				local weapon = Weapons.byId[e.actives[e.casting.slot]]
				-- 地面を指定する技は詠唱を始めた位置で固定する（2026-10-20 会社）。向きを変えられるのは弾などだけ
				if not (weapon and (weapon.aim == "ground" or SkillRules.needsTarget(weapon))) then
					e.model:SetAttribute("CastDirection", flat(dir))
				end
			end
			return
		end
		local ok, reason = CombatService.useSkill(e, math.floor(slot), dir, target)
		if not ok then
			skillResultEvent:FireClient(player, { t = "denied", slot = slot, reason = reason })
		end
	end)

	RunService.Heartbeat:Connect(function(dt)
		local t = now()
		for key, bank in skillClocks do
			local e = bank.entity
			local elapsed = math.max(0, t - bank.last)
			bank.last = t
			if e and not e.player and not e.alive then
				skillClocks[key] = nil -- 練習兵は別名・別職の新規ユニットとして補充される。
			elseif e and (not e.player or e.player.Parent) then
				local position = bank.position
				pcall(function()
					if e.root.Parent then
						position = e.root.Position
					end
				end)
				local moving = e.alive and (position - bank.position).Magnitude > 0.1
				bank.position = position
				local all, count = true, 0
				for _, id in e.actives do
					if Weapons.byId[id] then
						count += 1
						if (bank.ready[id] or t) <= t then
							all = false
						end
					end
				end
				local commonSpeed = if not moving then Loadout.bonus(e.passives, nil, "meditation") else 0
				if count > 0 and all then
					commonSpeed += Loadout.bonus(e.passives, nil, "frenzy")
				end
				local placementSpeed = if Loadout.bonus(e.passives, nil, "placement_master") > 0 then 0.3 else 0
				for id, ready in bank.ready do
					local w = Weapons.byId[id]
					local slot = table.find(e.actives, id)
					local speed = if slot then commonSpeed else 0
					if w and w.kind == "place" and w.mechanic ~= "decoy" then
						speed += if slot then placementSpeed else 0
					end
					if speed > 0 and ready > t - elapsed then
						local remaining = ready - (t - elapsed)
						bank.ready[id] = ready - math.min(elapsed, remaining / (1 + speed)) * speed
						if slot and e.player and t >= (bank.syncAt or 0) then
							skillResultEvent:FireClient(e.player, skillCooldownData(e, slot, true))
						end
					end
				end
				if t >= (bank.syncAt or 0) then
					bank.syncAt = t + 0.25
				end
			end
		end
		for _, target in entities do
			company.checkLinkDistance(target)
			if basic then
				basic.checkLinkDistance(target)
			end
			if target.casting and target.casting.weapon and not targetValid(target, target.casting.weapon) then
				local lock = target.casting.weapon.targetLock
				if lock then
					lock.invalid = true
				end
			end
			settleControl(target, now())
		end
		stepProjectiles(dt)
		tickTraps()
	end)
	task.spawn(function()
		local n = 0
		while true do
			task.wait(0.5)
			n += 1
			tickSlow()
			if n % 4 == 0 then
				tickHealAura()
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		CombatService.removePlaceablesOfPlayer(player)
		for key, bank in skillClocks do
			if bank.entity and bank.entity.player == player then
				skillClocks[key] = nil
			end
		end
	end)
end

CombatService.refreshWallParams = refreshWallParams
-- テスト用：その位置まで体が通れるか（突進・踏み込みと同じ判定。動かさない）
function CombatService.moveForTest(e: Entity, goal: Vector3): boolean
	local from = e.root.Position
	return passable(from, goal) and workspace:Raycast(from - Vector3.new(0, 2, 0), goal - from, lowBarrierParams) == nil
end

return CombatService
