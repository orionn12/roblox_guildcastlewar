--!strict
-- 2026-10-14会社決定：最初の5職と系統ごとの技2/パッシブ2。
local Types = require("./Types")
local list: { Types.Job } = {
	{
		id = "warrior",
		name = "ウォーリアー",
		role = "前線",
		systems = { "onehand_sword", "twohand_sword" },
		activeSlots = { "onehand_sword", "onehand_sword", "twohand_sword", "twohand_sword" },
		passiveSlots = { "onehand_sword", "onehand_sword", "twohand_sword", "twohand_sword" },
		special = false,
		description = "片手剣の小回りと両手剣の広範囲を使い分ける。",
	},
	{
		id = "scout",
		name = "シーフ",
		role = "奇襲・妨害",
		systems = { "dagger", "stealth" },
		activeSlots = { "dagger", "dagger", "stealth", "stealth" },
		passiveSlots = { "dagger", "dagger", "stealth", "stealth" },
		special = false,
		description = "短剣の奇襲と毒、隠密の奇策でかき乱そう",
	},
	{
		id = "archer",
		name = "アーチャー",
		role = "遠距離・罠",
		systems = { "bow", "trap" },
		activeSlots = { "bow", "bow", "trap", "trap" },
		passiveSlots = { "bow", "bow", "trap", "trap" },
		special = false,
		description = "弓の遠距離攻撃と罠の足止めを使う。",
	},
	{
		id = "mage",
		name = "マジシャン",
		role = "魔法",
		systems = { "onehand_staff", "twohand_staff" },
		activeSlots = { "onehand_staff", "onehand_staff", "twohand_staff", "twohand_staff" },
		passiveSlots = { "onehand_staff", "onehand_staff", "twohand_staff", "twohand_staff" },
		special = false,
		description = "両手杖の大魔法で敵を圧倒",
	},
	{
		id = "healer",
		name = "ヒーラー",
		role = "回復・強化",
		systems = { "prayer", "scripture" },
		activeSlots = { "prayer", "prayer", "scripture", "scripture" },
		passiveSlots = { "prayer", "prayer", "scripture", "scripture" },
		special = false,
		description = "祈りで味方を回復し、聖書の強化とバリアで支える。",
	},
}
local byId: { [string]: Types.Job } = {}
for _, job in list do
	byId[job.id] = job
end
local kits = {
	["warrior"] = {
		actives = { "sword_slash", "sword_rush", "sword_spin", "sword_cross" },
		passives = { "onehand_sword_p1", "onehand_sword_p2", "twohand_sword_p1", "twohand_sword_p2" },
	},
	["scout"] = {
		actives = { "dagger_stab", "dagger_throw", "stealth_world", "stealth_bind" },
		passives = {
			"dagger_p1",
			"dagger_p2",
			"stealth_p1",
			"stealth_p2",
		},
	},
	["archer"] = { actives = { "bow_quick", "bow_pierce", "tool_trap", "trap_blast" }, passives = { "bow_p1", "bow_p2", "trap_p1", "trap_p2" } },
	["mage"] = {
		actives = { "staff_fireball", "staff_ice", "gstaff_quake", "gstaff_thunder" },
		passives = { "onehand_staff_p1", "onehand_staff_p2", "twohand_staff_p1", "twohand_staff_p2" },
	},
	["healer"] = {
		actives = { "staff_heal", "staff_purify", "scripture_bless", "scripture_guard" },
		passives = { "prayer_p1", "prayer_p2", "scripture_p1", "scripture_p2" },
	},
}
return {
	list = list,
	byId = byId,
	starterChoices = { "warrior", "scout", "mage", "archer", "healer" },
	starterJob = "warrior",
	starterKits = kits,
	icons = { warrior = "⚔️", scout = "🗡️", mage = "🔮", archer = "🏹", healer = "💚" },
}
