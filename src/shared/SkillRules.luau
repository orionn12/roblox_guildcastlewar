--!strict
-- 設計書4.1/4.3。入力・サーバー判定・説明で共通の技の型と距離。
local Rules = {}
Rules.SelectionLimit = 60
Rules.ScreenRange = 65
-- 12/1（#456）：光と闇のフィールドは自分を中心にした円。半径は画面に映る地面と同じくらいの広さ（約4800平方）。
Rules.FieldRadius = 40
Rules.AimLineLength = 100
Rules.LinkBreakRange = 60
local ranges: { [string]: number } = {
	fireball = 100,
	wind = 30,
	drain = 100,
	freeze = 100,
	missile = 100,
	meteor = 40,
	quake = 40,
	explosion = 100,
	thunder = 65,
	water = 70,
	healing = 10,
	sanctuary = 15,
	purify = 18,
	link = 100,
	quick = 100,
	barrier = 10,
	bless = 100,
	light = 40, -- Rules.FieldRadius
	guard = 100,
	fast = 100,
	flash = 15,
	sweep = 15,
	advance = 50,
	bash = 15,
	tornado = 70,
	howl = 50,
	wind_cutter = 25,
	whirlwind = 35,
	slam = 15,
	earth_split = 60,
	barrage = 100,
	snipe = 100,
	rapid_shot = 100,
	pull_arrow = 100,
	charge_arrow = 100,
	bear_trap = 15,
	ice_trap = 15,
	blast_trap = 15,
	decoy = 15,
	detonate = 65,
	assassinate = 15,
	impale = 15,
	throw_knife = 100,
	poison_knife = 15,
	poison_impact = 65,
	shadow_hide = 0,
	shadow_bind = 100,
	shadow_pin = 100,
	word_bind = 100,
	shadow_step = 100,
	shadow_world = 40, -- Rules.FieldRadius
}
local modes: { [string]: string } = {}
local groups: { [string]: { string } } = {
	enemy = { "shadow_bind", "shadow_pin", "word_bind", "drain", "explosion", "bash", "assassinate", "impale" },
	ally = { "quick", "bless", "guard", "fast", "link" },
	move = { "flash", "advance", "shadow_step", "whirlwind" },
	projectile = { "fireball", "freeze", "missile", "snipe", "rapid_shot", "pull_arrow", "charge_arrow", "throw_knife" },
	area = { "wind", "sweep", "wind_cutter", "howl", "poison_knife", "earth_split", "tornado", "water" },
	self = { "healing", "purify", "barrier", "slam", "shadow_hide" },
	ground = { "meteor", "quake", "sanctuary", "bear_trap", "ice_trap", "blast_trap", "decoy" },
	special = { "barrage", "thunder", "poison_impact", "detonate", "light", "shadow_world" },
}
for mode, mechanics in groups do
	for _, mechanic in mechanics do
		modes[mechanic] = mode
	end
end
function Rules.mode(w: any): string
	return modes[w.mechanic] or "legacy"
end
-- 水平の距離（光と闇のフィールドは地面の円で判定する）
function Rules.inField(center: Vector3, pos: Vector3, radius: number?): boolean
	local dx, dz = pos.X - center.X, pos.Z - center.Z
	local r = radius or Rules.FieldRadius
	return dx * dx + dz * dz <= r * r
end
function Rules.range(w: any): number
	return if w.mechanic == "wind_cutter" then 25 + 35 * math.clamp(w.mctRatio or 0, 0, 1) else (ranges[w.mechanic] or w.range)
end
function Rules.needsTarget(w: any): boolean
	local mode = Rules.mode(w)
	return mode == "enemy" or mode == "ally" or mode == "move" or mode == "projectile" or mode == "area"
end
function Rules.angle(range: number, impaired: boolean?): number
	return (if range <= 15 then 50 else 30) * (if impaired then 0.5 else 1)
end
function Rules.apply(w: any)
	if ranges[w.mechanic] == nil then
		return
	end
	w.range = Rules.range(w)
	if Rules.mode(w) == "ground" then
		w.aim = "ground"
	end
	if w.mechanic == "barrage" then
		w.aim = "facing"
	end
	if w.mechanic == "whirlwind" then
		w.dashDistance = 35
	end
	if w.mechanic == "slam" then
		w.radius = 15
	end
	if w.mechanic == "light" then
		w.damage = 5
	end
end
return Rules
