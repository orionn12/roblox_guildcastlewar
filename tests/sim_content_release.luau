--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
local release = rt.requireInstance(shared.ContentRelease)
local gacha = rt.requireInstance(shared.Gacha)
assert(not release.item("future_skill") and not release.job("future_job"), "new IDs default to operator testing")
config.ContentRelease.items.staff_fireball = "test"
config.ContentRelease.items.sword_slash = "invalid"
assert(not release.item("sword_slash"), "invalid publication states fail closed")
config.ContentRelease.items.sword_slash = nil
config.ContentRelease.items.onehand_staff_p1 = "test"
config.ContentRelease.jobs.mage = "test"
for _, item in gacha.pool() do
	assert(item.id ~= "staff_fireball" and item.id ~= "onehand_staff_p1", "test items are absent from paid and free shared pool")
end
assert(not gacha.catalogEntry("staff_fireball"), "test items cannot be exchanged")
local loadout = rt.requireInstance(shared.Loadout)
assert(not loadout.randomStarterKit("mage"), "unpublished jobs cannot be selected as starters")
local normalized = loadout.autoFill(
	"mage",
	{ actives = { "staff_fireball" }, passives = { "onehand_staff_p1" } },
	{ staff_fireball = true, onehand_staff_p1 = true }
)
assert(normalized.actives[1] == "" and normalized.passives[1] == "", "saved draft loadouts cannot enter ordinary combat")
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(common.CombatService)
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
	guildIndex = function()
		return 1
	end,
})
local owner = rt:addPlayer("Owner", function(p)
	p.UserId = 9704392268
end)
owner:LoadCharacterAsync()
local function register()
	return combat.register(
		owner.Character,
		{ player = owner, name = "Owner", guildId = "A", actives = { "staff_fireball" }, passives = { "onehand_staff_p1" }, noProtection = true }
	)
end
local e = register()
assert(e.actives[1] == "" and e.passives[1] == "", "admin cannot use test content in an ordinary session")
rt.workspace:SetAttribute("PrivateDebugOwner", tostring(owner.UserId))
owner:SetAttribute("StudioBattle", true)
assert(rt.requireInstance(common.ContentAccess).test(owner), "dedicated session access is authorized")
e = register()
assert(e.actives[1] == "staff_fireball" and e.passives[1] == "onehand_staff_p1", "authorized dedicated test session can use draft content")
owner:SetAttribute("StudioBattle", false)
e.actives[1] = "staff_fireball"
local ok, reason = combat.useSkill(e, 1, { dir = require("@lune/roblox").Vector3.new(0, 0, -1) })
assert(not ok and reason == "skill.noWeapon", "stale or forged draft skill is rejected outside the dedicated test session")
config.ContentRelease.items.staff_fireball = "public"
assert(gacha.catalogEntry("staff_fireball"), "Config publication switch makes the same ID available")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS content release: new IDs default to test; pool/exchange/starter/normal combat isolated; dedicated operator session and publication switch")
