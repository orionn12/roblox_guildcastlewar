--!strict
-- 採用した系統技/パッシブを実際のCombatServiceで検査する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
local weapons = rt.requireInstance(shared.Data.Weapons)
local a, b, ally = rt:addPlayer("Scout"), rt:addPlayer("Enemy"), rt:addPlayer("Ally")
local function entity(player, team, skills, passives, pos)
	player:SetAttribute("GuildId", team)
	if not player.Character then
		player:LoadCharacterAsync()
	end
	player.Character:PivotTo(roblox.CFrame.new(pos))
	return combat.register(
		player.Character,
		{ player = player, name = player.Name, guildId = team, actives = skills, passives = passives, noProtection = true }
	)
end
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
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local origin = roblox.Vector3.new(0, 4, -20)
local e = entity(a, "A", { "stealth_hide", "stealth_pin", "dagger_poison", "stealth_bind" }, { "stealth_p2" }, origin)
local target = entity(b, "B", { "sword_slash" }, {}, origin + roblox.Vector3.new(0, 0, -20))
local friend = entity(ally, "A", { "sword_slash" }, {}, origin + roblox.Vector3.new(0, 0, -3))

assert(combat.useSkill(e, 1, roblox.Vector3.new(0, 0, -1)))
assert(e.model:GetAttribute("Stealthed") and not combat.canSee(target, e), "遠い敵に潜伏を見せない")
assert(combat.canSee(friend, e), "味方には見える")
target.root.CFrame = roblox.CFrame.new(origin + roblox.Vector3.new(0, 0, -10))
assert(not combat.canSee(target, e), "近くでも看破なしでは発見できない")
target.passives = { "bow_p4" }
assert(combat.canSee(target, e), "看破がある相手は発見できる")
target.passives = {}
local hp = e.humanoid.Health
combat.damageEntity(target, e, weapons.byId.sword_slash, 20)
assert(e.humanoid.Health < hp and not e.model:GetAttribute("Stealthed"), "実際の被弾で潜伏解除")
rt:run(1)
target.root.CFrame = roblox.CFrame.new(origin + roblox.Vector3.new(0, 0, -6))
local before = target.humanoid.Health
assert(combat.useSkill(e, 3, roblox.Vector3.new(0, 0, -1)))
rt:run(11)
assert(target.humanoid.Health < before - 1, "毒が時間をかけて実ダメージ")
assert(friend.humanoid.Health == friend.humanoid.MaxHealth, "味方へ毒を付けない")
assert(e.contribution.damage > 1, "毒の実減少HPを貢献へ")
e.gcdUntil = 0
target.statuses.slow = { endsAt = rt.workspace:GetServerTimeNow() + 10, immuneUntil = 0 }
assert(combat.useSkill(e, 2, roblox.Vector3.new(0, 0, -1)))
rt:run(1)
assert(not e.model:GetAttribute("ShadowActive"), "影縫いは術者を拘束しない。60%の確率と耐性はsim_basic_companyで検査")
local healer = entity(
	a,
	"A",
	{ "prayer_quick", "scripture_bless", "scripture_light", "scripture_guard" },
	{ "prayer_p1", "prayer_p2", "scripture_p1", "scripture_p2" },
	origin
)
friend.humanoid.Health = friend.humanoid.MaxHealth - 100
assert(combat.useSkill(healer, 1, roblox.Vector3.new(0, 0, -1)))
rt:run(3)
assert(friend.humanoid.Health > friend.humanoid.MaxHealth - 100, "祈りで味方を回復")
healer.gcdUntil = 0
assert(combat.useSkill(healer, 2, roblox.Vector3.new(0, 0, -1)))
rt:run(1)
assert(friend.damageBuff > 0 and friend.damageBuffUntil > rt.now + 4, "祝福と持続パッシブを反映")
rt:run(1)
assert(friend.damageBuff > 0, "定期更新で祝福を消さない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 潜伏/近接発見/被弾解除・毒/味方保護/貢献・察知支援・祈り/聖書パッシブ OK")
