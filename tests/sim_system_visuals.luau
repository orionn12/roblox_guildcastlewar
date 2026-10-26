--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local net = rt.requireInstance(shared.Net)
net.setup()
local me, enemy = rt:addPlayer("Viewer"), rt:addPlayer("HiddenEnemy")
me:LoadCharacterAsync()
enemy:LoadCharacterAsync()
me:SetAttribute("GuildId", "A")
enemy.Character:SetAttribute("GuildId", "B")
enemy.Character:PivotTo(roblox.CFrame.new(30, 4, 0))
local ctx = rt:createClient(me)
local view = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.StealthView)
local head = enemy.Character.Head
for _, instance in enemy.Character:GetDescendants() do
	if instance:IsA("BasePart") then
		instance.LocalTransparencyModifier = 0
	end
end
head.LocalTransparencyModifier = 0.3
local label = roblox.Instance.new("BillboardGui")
label.Enabled, label.Parent = false, head
local outline = roblox.Instance.new("Highlight")
outline.Enabled, outline.Parent = true, enemy.Character
local group = roblox.Instance.new("SoundGroup")
group.Volume, group.Parent = 0.8, rt.game:GetService("SoundService")
local footsteps = roblox.Instance.new("Sound")
footsteps.Volume, footsteps.RuntimeSoundGroup, footsteps.Parent = 0.6, group, head
local ungrouped = roblox.Instance.new("Sound")
ungrouped.Parent = head
local particles = roblox.Instance.new("ParticleEmitter")
particles.Enabled, particles.Parent = true, head
enemy.Character:SetAttribute("Stealthed", true)
view.apply(enemy.Character)
assert(head.LocalTransparencyModifier == 1 and not outline.Enabled and not label.Enabled, "Far enemy body, name and outline are concealed")
assert(
	not particles.Enabled and footsteps.Volume == 0 and footsteps.RuntimeSoundGroup.Volume == 0,
	"particles and footsteps do not expose a concealed character"
)
footsteps.Volume = 0.7
assert(footsteps.RuntimeSoundGroup.Volume == 0, "engine volume changes cannot briefly unmute hidden footsteps")
enemy.Character:PivotTo(me.Character:GetPivot() + roblox.Vector3.new(3, 0, 0))
view.apply(enemy.Character)
assert(head.LocalTransparencyModifier == 1 and not outline.Enabled and not label.Enabled, "Nearby enemy stays completely hidden without true sight")
me.Character:SetAttribute("TrueSight", true)
view.apply(enemy.Character)
assert(math.abs(head.LocalTransparencyModifier - 0.65) < 0.00001 and outline.Enabled, "True sight reveals a faint silhouette")
me.Character:SetAttribute("TrueSight", false)
enemy.Character:SetAttribute("GuildId", "A")
view.apply(enemy.Character)
assert(math.abs(head.LocalTransparencyModifier - 0.65) < 0.00001, "Allies see a faint silhouette")
enemy.Character:SetAttribute("GuildId", "B")
enemy.Character:SetAttribute("Stealthed", false)
view.apply(enemy.Character)
assert(math.abs(head.LocalTransparencyModifier - 0.3) < 0.00001 and outline.Enabled and not label.Enabled, "Original visibility restores after concealment")
assert(
	particles.Enabled and footsteps.RuntimeSoundGroup == group and math.abs(footsteps.Volume - 0.6) < 0.001,
	"original particle and sound settings are restored"
)
assert(ungrouped.RuntimeSoundGroup == nil, "sounds without an original group restore nil")
enemy.Character:SetAttribute("AdminRoomHidden", true)
me.Character:SetAttribute("TrueSight", true)
view.apply(enemy.Character)
assert(head.LocalTransparencyModifier == 1 and not view.visible(enemy.Character), "admin room privacy overrides true sight")
enemy.Character:SetAttribute("AdminRoomHidden", false)
me.Character:SetAttribute("TrueSight", false)
view.apply(enemy.Character)
local fx = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Fx)
fx.start()
local pos = me.Character:GetPivot().Position
net.event("Fx"):FireClient(me, { t = "burst", weapon = "stealth_poison", pos = pos, radius = 8, guild = "A" })
net.event("Fx"):FireClient(me, { t = "burst", weapon = "gstaff_chain", pos = pos, radius = 8, guild = "A" })
net.event("Fx"):FireClient(me, { t = "buff", weapon = "scripture_bless", model = me.Character, duration = 5 })
rt:run(0.1)
local folder = rt.workspace.LocalFx
for id, weapon in { "staff_fireball", "staff_ice", "bow_quick" } do
	net.event("Fx")
		:FireClient(me, { t = "proj", id = id, weapon = weapon, origin = pos, dir = roblox.Vector3.new(1, 0, 0), speed = 10, range = 30, guild = "A" })
end
net.event("Fx"):FireClient(me, { t = "melee", weapon = "gstaff_flame", origin = pos, dir = roblox.Vector3.new(1, 0, 0), range = 22, angle = 60, guild = "A" })
net.event("Fx"):FireClient(me, { t = "buff", weapon = "staff_heal", model = me.Character, duration = 3 })
rt:run(0.2)
assert(
	folder:FindFirstChild("Fireball") and folder:FindFirstChild("GreatFlame") and folder:FindFirstChild("PrayerLight"),
	"Fireball, directional flame and healing use their own visuals"
)
assert(folder.IceShard.CFrame.LookVector.X > 0.99 and folder.ArrowShaft.CFrame.LookVector.X > 0.99, "Shards and arrows maintain their flight direction")
assert(
	folder:FindFirstChild("PoisonCloud") and folder:FindFirstChild("BindingStone") and folder:FindFirstChild("ScriptureSeal"),
	"Distinct skill visuals are generated"
)
for _, instance in folder:GetDescendants() do
	if instance:IsA("BasePart") then
		assert(not instance.CanCollide and not instance.CanQuery and not instance.CanTouch, "Visuals never affect movement or attacks")
	end
end
rt:run(6)
assert(
	not folder:FindFirstChild("PoisonCloud") and not folder:FindFirstChild("BindingStone") and not folder:FindFirstChild("ScriptureSeal"),
	"Transient effects are removed"
)
local minimap = rt:require(ctx, rt.game.StarterPlayer.StarterPlayerScripts.BattleClient.Minimap)
minimap.start()
local map = rt.requireInstance(shared.MapGen).generate(17)
local cells = {}
for index, cell in map.cells do
	cells[index] = cell.feature
end
net.event("MapLayout"):FireClient(
	me,
	{ width = map.width, height = map.height, cellSize = 20, startDepth = 30, cells = cells, edges = map.edges, entrances = map.entrances, symbol = map.symbol }
)
net.event("RevealContacts"):FireClient(me, { { pos = roblox.Vector3.new(10, 4, -20) } }, 6)
rt:run(0.1)
local gui = ctx.playerGui.Minimap
local contact = gui:FindFirstChild("RevealedEnemy", true)
assert(contact and contact.AnchorPoint == roblox.Vector2.new(0.5, 0.5), "Detection places a centered marker on the minimap")
rt:run(2)
assert(contact.Parent ~= nil and contact.BackgroundTransparency > 0, "Detection survives periodic map updates and ages visibly")
gui.Enabled = false
net.event("RevealContacts"):FireClient(me, { { pos = roblox.Vector3.new(30, 4, -20) } }, 6)
rt:run(4.1)
assert(gui:FindFirstChild("RevealedEnemy", true) == nil, "Expired detection clears, and inactive lobby UI accepts no new contacts")
for _, warning in rt.warnings do
	assert(not string.find(warning, "[Fx]", 1, true), warning)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS concealment/restoration, distinct poison/binding/scripture visuals and effect cleanup")
