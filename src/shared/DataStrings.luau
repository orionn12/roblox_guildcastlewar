--!strict
-- 装備・職業の名前と説明の英語（日本語はデータの表そのもの）。設計書 5：言語。
-- データの表に行を足したら、ここにも英語を足す（tests/run.luau が抜けを見つける）。

local data = {
	passives = {
		onehand_sword_p1 = { name = "Ready Blade", desc = "After a one-handed sword skill, take 6% less damage for 2 seconds." },
		onehand_sword_p2 = { name = "Footwork", desc = "After a one-handed sword skill, move 6% faster for 2 seconds." },
		twohand_sword_p1 = { name = "Heavy Strike", desc = "Two-handed sword damage increases by 6%." },
		twohand_sword_p2 = { name = "Steadfast", desc = "Stun and root durations are reduced by 10%." },
		dagger_p1 = { name = "Vital Point", desc = "Dagger attacks from behind deal 10% more damage." },
		dagger_p2 = { name = "Quick Escape", desc = "After a dagger hit, move 8% faster for 2 seconds." },
		stealth_p1 = { name = "Poison Expertise", desc = "Stealth poison damage increases by 6%." },
		stealth_p2 = { name = "Light Step", desc = "After a stealth skill, move 6% faster for 2 seconds." },
		bow_p1 = { name = "Bow Expertise", desc = "Bow cooldowns are 6% shorter." },
		bow_p2 = { name = "True Aim", desc = "Bow projectiles deal 6% more damage." },
		trap_p1 = { name = "Trapper's Timing", desc = "Trap cooldowns are 6% shorter." },
		trap_p2 = { name = "Sharp Trap", desc = "Traps deal 6% more damage." },
		onehand_staff_p1 = { name = "Quick Words", desc = "One-handed staff casting is 6% faster." },
		onehand_staff_p2 = { name = "Concentration", desc = "Resist ordinary damage interruptions 10% of the time while casting with a one-handed staff." },
		twohand_staff_p1 = { name = "Arcane Power", desc = "Two-handed staff damage increases by 6%." },
		twohand_staff_p2 = { name = "Widened Spell", desc = "Two-handed staff area radius increases by 6%." },
		prayer_p1 = { name = "Compassion", desc = "Prayer healing increases by 6%." },
		prayer_p2 = { name = "Catch Breath", desc = "After a prayer skill, recover 2 HP per second for 3 seconds. Damage ends this effect." },
		scripture_p1 = { name = "Lasting Blessing", desc = "Scripture buffs last 1 second longer." },
		scripture_p2 = { name = "Sacred Protection", desc = "Take 6% less damage during your own scripture buff." },
	},

	weapons = {
		dagger_combo = { name = "Flurry", desc = "Slash three times in quick succession." },
		stealth_poison = { name = "Poison Mist", desc = "Place a lingering poison cloud in the chosen direction." },
		stealth_bind = { name = "Shadow Bind", desc = "A shadow projectile briefly roots the enemy." },
		stealth_hide = { name = "Hide", desc = "Hide briefly. Nearby enemies can faintly see you. Attacking, damage, traps and detection reveal you." },
		stealth_reveal = { name = "Sense Presence", desc = "Reveal nearby enemies on your allies' minimaps and uncover hidden enemies." },
		trap_thorn = { name = "Thorn Trap", desc = "A trap that damages the enemy who triggers it. Only allies can see it." },
		scripture_bless = { name = "Blessing", desc = "Increase damage dealt by you and nearby allies." },
		scripture_bolt = { name = "Scripture Bolt", desc = "Fire a bolt of sacred light." },
		scripture_guard = { name = "Protective Verse", desc = "Reduce damage taken by you and nearby allies." },

		sword_slash = { name = "Sweeping Slash", desc = "A wide slash in front of you." },
		sword_rush = { name = "Rushing Slash", desc = "Dash through enemies, then sweep in front of your landing. Each enemy is hit once." },
		sword_spin = { name = "Whirlwind", desc = "Slash everything around you." },
		sword_thrust = { name = "Flash Thrust", desc = "A narrow, long-reaching thrust." },
		sword_cross = { name = "Cross Cut", desc = "A charged, heavy double strike." },
		fist_jab = { name = "Flurry", desc = "A quick flurry of punches." },
		fist_palm = { name = "Palm Strike", desc = "Knocks back and briefly stuns." },
		fist_uppercut = { name = "Rising Fist", desc = "Land a heavy blow." },
		fist_quake = { name = "Quake Stomp", desc = "Shake the ground and slow those around you." },
		shield_bash = { name = "Shield Bash", desc = "Stun with your shield. Damage always interrupts casting, regardless of armor." },
		shield_guard = { name = "Guard Stance", desc = "Greatly reduce damage taken for a moment." },
		shield_wall = { name = "Iron Wall", desc = "Reduce damage taken by you and nearby allies." },
		shield_charge = { name = "Shield Charge", desc = "Charge behind your shield and push enemies back." },
		staff_fireball = { name = "Fireball", desc = "Hurl a fireball that explodes on contact, damaging nearby enemies." },
		staff_ice = { name = "Ice Bolt", desc = "Slows the enemy it hits." },
		staff_thunder = { name = "Thunderbolt", desc = "Call lightning down on a chosen spot." },
		staff_seal = { name = "Sealing Light", desc = "Seals the skills of the enemy it hits." },
		gstaff_meteor = { name = "Meteor", desc = "After a long cast, meteors rain on scattered spots over several seconds." },
		gstaff_flame = { name = "Inferno", desc = "Burn everything in front of you." },
		gstaff_chain = { name = "Earth Chains", desc = "Bind enemies in an area to the ground." },
		gstaff_blizzard = { name = "Blizzard", desc = "Chill a wide area." },
		bow_quick = { name = "Quick Shot", desc = "Loose an arrow quickly." },
		bow_pierce = { name = "Piercing Arrow", desc = "An arrow that passes through enemies." },
		bow_rain = { name = "Arrow Rain", desc = "Rain arrows on a chosen spot." },
		bow_snare = { name = "Pinning Arrow", desc = "Pins the enemy it hits in place." },
		bow_power = { name = "Great Bow", desc = "A fully drawn shot." },
		dagger_stab = { name = "Vital Stab", desc = "Quickly strike a vital spot." },
		dagger_shadow = { name = "Shadow Step", desc = "Dash forward in an instant." },
		dagger_throw = { name = "Throwing Knife", desc = "Throw a knife." },
		dagger_blind = { name = "Blinding Sand", desc = "Throw sand to seal skills." },
		tool_barricade = { name = "Build Barricade", desc = "Put up a fence that blocks a path (up to 3 each)." },
		tool_trap = { name = "Bear Trap", desc = "A trap that binds enemies who step on it (up to 3 each)." },
		tool_hammer = { name = "Repair Hammer", desc = "Strike. Hitting an allied barricade repairs it." },
		tool_bomb = { name = "Throw Bomb", desc = "Lob a bomb. Strong against the Keepheart and structures." },
		banner_rally = { name = "Rallying Banner", desc = "Plant a banner that raises nearby allies' damage." },
		banner_spear = { name = "Banner Thrust", desc = "Thrust with the banner pole." },
		banner_charge = { name = "Charge Order", desc = "Speed up nearby allies." },
		banner_wave = { name = "Banner Sweep", desc = "Swing the banner in a wide arc." },
		cannon_shell = { name = "Bombard", desc = "Fire a shell at a distant spot. Strong against the Keepheart and structures." },
		cannon_grape = { name = "Grapeshot", desc = "Spray shot in front of you." },
		cannon_smoke = { name = "Smoke Shell", desc = "Smoke that slows enemies." },
		sword_twin = { name = "Twin Shadow", desc = "Slash quickly with two blades." },
		bow_homing = { name = "Seeking Arrow", desc = "An arrow with strong aim assist." },
		staff_nova = { name = "Star Burst", desc = "Explode everything around you." },
		staff_heal = { name = "Healing Light", desc = "Heals an ally or yourself." },
		staff_sanctuary = { name = "Sanctuary", desc = "Creates a sacred area that heals allies inside." },
		staff_purify = { name = "Purify", desc = "Emits holy light that damages enemies." },
	},
	armors = {
		heavy_iron = { name = "Iron Armor", desc = "Sturdy armor." },
		heavy_helm = { name = "Knight's Helm", desc = "A helm that protects your head." },
		heavy_regen = { name = "Regenerating Mail", desc = "Heals you after a while without being hit." },
		heavy_bulwark = { name = "Rampart Plate", desc = "Heavy, but blocks well." },
		heavy_steadfast = { name = "Steadfast Armor", desc = "Shortens status effects." },
		robe_sage = { name = "Sage's Robe", desc = "Casts faster." },
		robe_mend = { name = "Mending Vestment", desc = "Slowly heals nearby allies." },
		robe_guard = { name = "Warding Robe", desc = "Helps keep casting when hit. Cannot prevent interrupting skills." },
		robe_leech = { name = "Soul Drinker Robe", desc = "Drains part of the damage you deal." },
		light_leather = { name = "Leather Armor", desc = "Easy-to-move-in leather." },
		light_boots = { name = "Gale Boots", desc = "Move faster." },
		light_cloak = { name = "Hunter's Cloak", desc = "A cloak that drains a little." },
		light_vest = { name = "Chain Shirt", desc = "Chain worn under clothes." },
		acc_life = { name = "Ring of Life", desc = "Raises max HP." },
		acc_vamp = { name = "Vampire Ring", desc = "Heals you by part of the damage you deal." },
		acc_ward = { name = "Ward Necklace", desc = "Reduces damage taken." },
		acc_vigor = { name = "Vigor Necklace", desc = "Heals you after a while without being hit." },
		acc_wind = { name = "Wind Charm", desc = "Move a little faster." },
		acc_resolve = { name = "Resolve Charm", desc = "Shortens status effects." },
		acc_focus = { name = "Focus Bracelet", desc = "Casts faster." },
		acc_aid = { name = "Medic's Charm", desc = "Slowly heals nearby allies." },
		acc_crown = { name = "Banner Lord's Crown", desc = "A crown fit for a guild leader." },
		light_phantom = { name = "Phantom Garb", desc = "Light as a shadow." },
	},
	jobs = {
		warrior = { name = "Warrior", role = "Frontline", desc = "Switch between a nimble one-handed sword and wide-reaching two-handed sword attacks." },
		mage = { name = "Magician", role = "Magic", desc = "Overwhelm foes with powerful two-handed staff magic." },
		archer = { name = "Archer", role = "Ranged / traps", desc = "Attack from afar with a bow and hold foes in place with traps." },
		scout = { name = "Thief", role = "Ambush / disruption", desc = "Disrupt foes with dagger ambushes, poison and stealthy tricks." },
		healer = { name = "Healer", role = "Healing / buffs", desc = "Heal allies with prayers and support them with scripture buffs and barriers." },
		engineer = { name = "Engineer", role = "Fortifier", desc = "Builds barricades and traps to make places easy to hold." },
		bannerman = { name = "Bannerman", role = "Support / recruiting", desc = "Rallies allies with banners. Can recruit in the lobby." },
		monk = { name = "Monk", role = "Sturdy support", desc = "Stands in front with fists and shield, healing allies with vestments." },
		trapper = { name = "Trapper", role = "Ambush", desc = "Sets traps on paths and shoots down the enemies caught." },
		gunner = { name = "Gunner", role = "Siege", desc = "Siege specialist. Cannons are strong against the Keepheart and structures." },
		twinblade = { name = "Twinblade", role = "Melee combos", desc = "Special class (exchange). Keeps attacking with swords and daggers." },
	},
}
for _, w in require("./Data/CompanySkills") do
	data.weapons[w.id] = { name = w.englishName or w.name, desc = w.englishDescription or w.description }
end
local passives = {
	onehand_staff_p1 = { name = "Double Cast", desc = "20% chance to reset the used skill cooldown. Its charge restarts from zero." },
	onehand_staff_p2 = { name = "Source of Magic", desc = "Every 2 minutes reset a random skill cooldown. Its charge restarts from zero." },
	onehand_staff_p3 = { name = "Magic Shield", desc = "Once per minute, block one magic hit and restore HP equal to the blocked damage." },
	onehand_staff_p4 = { name = "Magic Grace", desc = "Using magic restores 2% of maximum HP." },
	twohand_staff_p1 = { name = "Rapid Casting", desc = "Cast time reduced by 30%." },
	twohand_staff_p2 = { name = "Concentration", desc = "20% chance to resist damage interruption; guaranteed below 30% remaining cast time." },
	twohand_staff_p3 = { name = "Unconscious Casting", desc = "While casting restore 1% maximum HP every 0.5 seconds." },
	twohand_staff_p4 = { name = "Magic Frenzy", desc = "Cooldown progress increases by 20% while all equipped skills are cooling down." },
	prayer_p1 = { name = "Divine Alms", desc = "Every minute heal one random visible ally for low power." },
	prayer_p2 = { name = "Monk Resolve", desc = "At or below 30% HP take 20% less physical damage and restore 1% maximum HP every 10 seconds." },
	prayer_p3 = {
		name = "Crisis Avoidance",
		desc = "When at least 3 allies take simultaneous damage reset the longest remaining cooldown. 30 second trigger cooldown; the charge restarts from zero.",
	},
	prayer_p4 = { name = "Indomitable Will", desc = "When damage interrupts your cast restore 5% maximum HP." },
	scripture_p1 = { name = "Buff Grace", desc = "Giving support (a heal or a buff) heals you for 2% maximum HP." },
	scripture_p2 = { name = "Buff Gift", desc = "Giving support (a heal or a buff) heals that ally for 2% of their maximum HP." },
	scripture_p3 = { name = "Physical Link", desc = "Also receive the buff you grant. 30 second trigger cooldown." },
	scripture_p4 = {
		name = "Self Enhancement",
		desc = "20% more maximum HP; 20% less fire, water, wind and earth damage; 10% chance to resist stun, freeze and magic silence.",
	},
}
for id, value in passives do
	data.passives[id] = value
end

for _, w in require("./Data/BasicSkills") do
	data.weapons[w.id] = { name = w.englishName or w.name, desc = w.englishDescription or w.description }
end
local basicEnglish: { [string]: { string } } = {
	onehand_sword_p1 = { "Swordsman Guard", "20% more maximum HP and 20% less damage taken." },
	onehand_sword_p2 = {
		"Indomitable Heart",
		"50% chance to remove an inflicted ailment other than instant death and heal 3% maximum HP. 10 second trigger cooldown.",
	},
	onehand_sword_p3 = { "Breathing", "20% more maximum HP. Restore 3% maximum HP every 10 seconds." },
	onehand_sword_p4 = {
		"Meditation",
		"After 5 seconds without moving, taking damage or using a skill, heal 1% maximum HP each second. Stationary cooldown recovery is 20% faster.",
	},
	twohand_sword_p1 = {
		"Last Stand",
		"Once per 3 minutes, survive a lethal hit other than instant death at 1 HP if initially at least 20% HP, then block damage for 2 seconds.",
	},
	twohand_sword_p2 = { "Assault Stance", "Take 50% less damage for 3 seconds after a movement attack." },
	twohand_sword_p3 = { "Trample", "Hit at least 3 foes with one area attack to heal 7% maximum HP." },
	twohand_sword_p4 = { "Intimidation", "Every 30 seconds, nearby foes each have a 30% chance of a 3-second root and a 30% chance of casting interruption." },
	bow_p1 = { "Running Shot", "Move 30% faster. Shoot without standing still or drawing a bow stance." },
	bow_p2 = { "Witch Hunt", "Each hit on a casting foe has a 10% chance to interrupt. A successful interruption heals 10% maximum HP." },
	bow_p3 = { "Body Evasion", "30% chance to evade physical attacks and 30% chance to resist slow, root or stun." },
	bow_p4 = { "Hunter Sight", "Ignore blindness and light or dark fields. See and hit hidden foes." },
	trap_p1 = { "Placement Master", "One extra placeable of each type. Triggered placeables remain hidden from foes. Placeable cooldowns recover 30% faster." },
	trap_p2 = { "Placement Quality", "Placeables deal 20% more damage, trigger 2 extra times and last 2 extra minutes." },
	trap_p3 = { "Reassurance", "Every 10 seconds heal 1% maximum HP per remaining placeable. Each activation also heals 1%." },
	trap_p4 = { "Raging Placeables", "Activate remaining placeables every 20 seconds." },
	dagger_p1 = { "Evasion Master", "50% chance to evade physical attacks. Evading heals 3% maximum HP." },
	dagger_p2 = { "Poison Master", "Poison on visible foes ticks every second. Cure poison on yourself and nearby allies after 3 seconds." },
	dagger_p3 = { "Sticky Fingers", "Each skill hit has a 30% chance to steal one enemy buff." },
	dagger_p4 = { "Spreading Poison", "Each attack hit has a 10% chance to poison. When a visible poisoned foe dies, spread poison nearby." },
	stealth_p1 = { "Lurker", "Hide after 10 stationary seconds. While hidden, ignore physical hits and their ailments, except from foes with true sight." },
	stealth_p2 = {
		"Shadow Movement",
		"Move while hidden or sustaining Shadow Bind. Shadow Pin and Assassination/Impale casting preserve the bind; other skills or leaving the target view end it.",
	},
	stealth_p3 = { "Shadow Power", "While hidden, heal 1% maximum HP each second." },
	stealth_p4 = { "Raging Shadow", "During Shadow Bind, deal 10 dark magic damage to the bound foe every 3 seconds." },
}
for id, v in basicEnglish do
	data.passives[id] = { name = v[1], desc = v[2] }
end
-- 技別の採用設定で更新された説明も、翻訳表の最終値にそろえる。
for _, weapon in require("./Data/Weapons").list do
	local entry = data.weapons[weapon.id]
	if entry and weapon.englishDescription then
		entry.desc = weapon.englishDescription
	end
end
return data
