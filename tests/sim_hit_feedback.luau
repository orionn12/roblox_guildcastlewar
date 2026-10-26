--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local scripts = rt.game:GetService("ServerScriptService")
local shared = rt.game:GetService("ReplicatedStorage").Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(scripts.Common.CombatService)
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
local a, b = rt:addPlayer("Attack"), rt:addPlayer("Target")
for _, p in { a, b } do
	p:LoadCharacterAsync()
end
combat.register(a.Character, { player = a, name = "A", guildId = "red", actives = { "sword_slash", "bow_quick" }, passives = {} })
combat.register(b.Character, { player = b, name = "B", guildId = "blue", actives = {}, passives = {} })
local attacker, target = combat.entityOf(a), combat.entityOf(b)
local rootJoint = roblox.Instance.new("Motor6D")
rootJoint.Name = "RootJoint"
rootJoint.Part0 = target.root
rootJoint.Part1 = b.Character.Head
rootJoint.C0 = roblox.CFrame.new()
rootJoint.Parent = target.root
attacker.protected, target.protected = false, false
local pose = rootJoint.C0
local headPose = b.Character.Head.CFrame
local rootPose = target.root.CFrame
local weapon = rt.requireInstance(shared.Data.Weapons).byId.sword_slash
combat.damageEntity(attacker, target, weapon, 10)
assert(target.humanoid.WalkSpeed == 0, "被弾直後は短い停止")
rt:run(0.15, 0.01)
assert(target.humanoid.WalkSpeed > 0 and target.alive, "停止後に通常速度へ戻る")
combat.damageEntity(attacker, target, weapon, 100000)
rt:run(0.05, 0.01)
assert(not target.alive and target.model:GetAttribute("Downed"), "死亡を登録")
assert(not target.humanoid.BreakJointsOnDeath, "体をばらばらにしない")
assert(target.root.Anchored and target.root.CFrame == rootPose, "倒れた場所で根を保持")
assert(rootJoint.Parent and not rootJoint.Enabled and rootJoint.C0 == pose, "関節は削除せず停止")
assert(b.Character.Head.Anchored and b.Character.Head.CFrame ~= headPose, "体が倒れた姿勢へ移る")
rt:run(1, 0.05)
assert(target.root.Anchored and b.Character.Head.Anchored, "復活まで姿勢を保持")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 被弾停止・復帰・関節保持・倒れた姿勢 OK")
