--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
rt.requireInstance(shared.Net).setup()
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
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
local player = rt:addPlayer("DecoyOwner")
player:LoadCharacterAsync()
local character = player.Character
character:FindFirstChildOfClass("Humanoid").PlatformStand = false
character:PivotTo(R.CFrame.new(0, 4, -100))
local head, root = character.Head, character.HumanoidRootPart
local first = R.Instance.new("Attachment")
first.Name, first.Parent = "DecoyRigAttachment", head
local second = R.Instance.new("Attachment")
second.Name, second.Parent = "OriginalRootAttachment", root
local animation = R.Instance.new("AnimationConstraint")
animation.Name, animation.Attachment0, animation.Attachment1, animation.Parent = "ModernRigConnection", first, second, head
local weld = R.Instance.new("WeldConstraint")
weld.Name, weld.Part0, weld.Part1, weld.Parent = "AccessoryConnection", head, root, head
local motor = R.Instance.new("Motor6D")
motor.Name, motor.Part0, motor.Part1, motor.Parent = "LegacyRigConnection", root, head, head
-- Demonstrate the pre-fix hazard: a single-part clone keeps its external owner reference.
local unsafe = head:Clone()
assert(unsafe.AccessoryConnection.Part1 == root, "cloning a limb retains the owner's external weld reference")
unsafe:Destroy()
local entity =
	combat.register(character, { player = player, name = player.Name, guildId = "A", actives = { "trap_decoy" }, passives = {}, noProtection = true })
local original = root.CFrame
assert(combat.useSkill(entity, 1, R.Vector3.new(0, 0, -1)), "decoy can be placed")
rt:run(0.2)
local appearance = rt.workspace.Placeables:FindFirstChild("DecoyAppearance", true)
assert(appearance and #appearance:GetChildren() > 0, "decoy retains visible body copies")
for _, instance in appearance:GetDescendants() do
	assert(
		not instance:IsA("Constraint") and not instance:IsA("WeldConstraint") and not instance:IsA("JointInstance"),
		"decoy has no physical links to its owner"
	)
	if instance:IsA("BasePart") then
		assert(instance.Anchored and not instance.CanCollide and not instance.CanTouch and not instance.CanQuery, "appearance is inert")
	end
end
assert(root.CFrame == original and not root.Anchored and not head.Anchored, "placing does not move or anchor owner")
assert(animation.Parent == head and animation.Attachment1 == second and weld.Part1 == root and motor.Parent == head, "owner rig remains intact")
assert(entity.humanoid.WalkSpeed > 0 and not entity.humanoid.PlatformStand, "owner is not movement-locked")
combat.removePlaceablesOf(entity)
assert(combat.getPlaceablesCount() == 0 and not root.Anchored, "removing decoy leaves owner free")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS decoy isolation: external weld hazard reproduced; modern/legacy rig connections removed from inert copies; owner intact and movable")
