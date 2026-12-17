--!strict
local Runtime = require("./sim/Runtime")
local r = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local me = rt:addPlayer("Viewer")
me:LoadCharacterAsync()
me:SetAttribute("GuildId", "A")
rt.requireInstance(rt.game.ReplicatedStorage.Shared.Net).setup()
local ctx = rt:createClient(me)
local net = rt:require(ctx, rt.game.ReplicatedStorage.Shared.Net)
net.setup()
rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Fx).start()
local camera = rt.workspace.CurrentCamera
camera.CFrame = r.CFrame.new(0, 0, 30)
local collection = rt.services.CollectionService
local function trap(team, pos)
	local p = r.Instance.new("Part")
	p.Size = r.Vector3.new(3, 0.4, 3)
	p.CFrame = r.CFrame.new(pos)
	p.Anchored = true
	p.CanCollide = false
	p.Transparency = 1
	p:SetAttribute("Kind", "trap")
	p:SetAttribute("GuildId", team)
	p.Parent = rt.workspace
	collection:AddTag(p, "Placeable")
	return p
end
local friend = trap("A", r.Vector3.zero)
local foe = trap("B", r.Vector3.new(3, 0, 0))
local master = trap("B", r.Vector3.new(-3, 0, 0))
local offscreen = trap("B", r.Vector3.new(0, 0, 200))
rt:run(0.3)
assert(friend.Transparency < 1 and foe.Transparency == 1, "味方だけ表示")
net.event("Fx"):FireClient(me, { t = "basicTrapReveal", part = foe, pos = foe.CFrame.Position })
net.event("Fx"):FireClient(me, { t = "basicTrapReveal", part = master, pos = master.CFrame.Position, master = true })
net.event("Fx"):FireClient(me, { t = "basicTrapReveal", part = offscreen, pos = offscreen.CFrame.Position })
rt:run(0.3)
assert(foe.Transparency < 1 and master.Transparency == 1 and offscreen.Transparency == 1, "作動を画面で見た人だけ発見・名人は隠れたまま")
assert(friend.Color.B > friend.Color.R and foe.Color.R > foe.Color.B, "味方青・敵赤")
local target = rt:addPlayer("ShadowTarget")
target:LoadCharacterAsync()
local view = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.StealthView)
target.Character:SetAttribute("Stealthed", true)
assert(not view.targetable(target.Character), "hidden targets cannot attract the cursor without true sight")
me.Character:SetAttribute("TrueSight", true)
assert(view.targetable(target.Character), "true sight permits targeting hidden foes")
me.Character:SetAttribute("TrueSight", false)
target.Character:SetAttribute("Stealthed", false)
net.event("Fx")
	:FireClient(me, { t = "proj", id = 313, weapon = "dagger_throw", origin = r.Vector3.zero, dir = r.Vector3.new(0, 0, -1), range = 35, speed = 95 })
rt:run(0.1)
assert(
	rt.workspace.LocalFx:FindFirstChild("ThrowingKnife", true) and rt.workspace.LocalFx:FindFirstChild("KnifeHandle", true),
	"thrown knives have blades and handles"
)
net.event("Fx"):FireClient(me, { t = "basicShadowPin", target = target.Character })
assert(rt.workspace.LocalFx:FindFirstChild("ShadowPinNeedle", true), "pin is driven into the target shadow")
net.event("Fx"):FireClient(me, { t = "basicPoisonImpact", pos = r.Vector3.zero })
assert(rt.workspace.LocalFx:FindFirstChild("PoisonShockwave", true), "poison impact has an expanding shockwave")
me.Character:SetAttribute("ShadowActive", true)
net.event("Fx"):FireClient(me, { t = "basicShadowLink", model = me.Character, target = target.Character })
net.event("Fx"):FireClient(me, { t = "basicLine", from = r.Vector3.zero, to = r.Vector3.new(0, 0, -15), kind = "tornado" })
net.event("Fx"):FireClient(me, { t = "basicEvade", model = me.Character })
net.event("Fx"):FireClient(me, { t = "basicIntimidate", pos = r.Vector3.zero, radius = 10 })
net.event("Fx"):FireClient(me, { t = "basicDarkField", pos = r.Vector3.zero, radius = 10, duration = 3, guild = "A" })
rt:run(0.2)
assert(rt.workspace.LocalFx:FindFirstChild("ShadowBinding"), "影の線")
me.Character:SetAttribute("ShadowActive", false)
rt:run(0.2)
assert(not rt.workspace.LocalFx:FindFirstChild("ShadowBinding"), "影解除で線を撤去")
for _, p in rt.workspace.LocalFx:GetDescendants() do
	if p:IsA("BasePart") then
		assert(not p.CanCollide and not p.CanTouch and not p.CanQuery, "演出は判定を妨げない")
	end
end
local shoulder = r.Instance.new("Motor6D")
shoulder.Name = "RightShoulder"
shoulder.Transform = r.CFrame.new()
shoulder.Parent = me.Character
me.Character:SetAttribute("Combatant", true)
-- Lune serializes numeric attributes with reduced precision at epoch-sized values.
me.Character:SetAttribute("BowDrawUntil", rt.workspace:GetServerTimeNow() + 256)
local posed = false
for _ = 1, 3 do
	rt:run(0.1)
	posed = posed or not shoulder.Transform:FuzzyEq(r.CFrame.new(), 0.001)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(posed, "弓の構えを描画")
me.Character:SetAttribute("BowDrawUntil", 0)
rt:run(1)
assert(shoulder.Transform:FuzzyEq(r.CFrame.new(), 0.001), "構えの終了で元へ")

rt:run(4)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
-- A respawn can destroy the caster while its longer-lived field still exists.
-- 12/1（#456）から、味方の闇の範囲は画面の幕（SpellVision）の円の縁で見せる（3Dの部品ではない）。
-- 見下ろしのカメラのように、地面の位置を画面の位置に写して確かめる。
rt.worldToViewport = function(_camera, at)
	return r.Vector3.new(640 + at.X * 6, 360 + at.Z * 6, 50), true
end
local function fieldShown(): boolean
	local gui = me.PlayerGui:FindFirstChild("SpellVision")
	if not gui or not gui.Enabled then
		return false
	end
	for _, row in gui:GetChildren() do
		if row.Name == "VisionVeil" and row.Visible then
			return true
		end
	end
	return false
end
local caster = r.Instance.new("Model")
caster.Parent = rt.workspace
caster:SetAttribute("DarkFieldUntil", rt.workspace:GetServerTimeNow() + 256)
net.event("Fx"):FireClient(me, { t = "basicDarkField", pos = r.Vector3.zero, radius = 10, duration = 30, guild = "A", model = caster })
rt:run(0.1)
assert(fieldShown(), "caster field is visible before despawn")
caster:Destroy()
rt:run(0.2)
assert(not fieldShown(), "caster despawn removes the field immediately")
rt.worldToViewport = nil
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(#rt.warnings == 0, table.concat(rt.warnings, "\n"))
print("基本職演出：罠の個別発見/名人/画面外・青赤・影リンクの生成解除・非衝突 OK")
