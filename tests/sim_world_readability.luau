--!strict
-- 閲覧者の陣営が変わると色が入れ替わり、象徴のHP表示が追従する。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game:GetService("ReplicatedStorage")
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local me = rt:addPlayer("Viewer")
me:LoadCharacterAsync()
me:SetAttribute("GuildId", "a")
local ctx = rt:createClient(me)
local modules = rt.game:GetService("StarterPlayer").StarterPlayerScripts.BattleClient
local function character(name, guild)
	local p = rt:addPlayer(name)
	p:LoadCharacterAsync()
	local model = p.Character
	local outline = roblox.Instance.new("Highlight")
	outline.Name = "SideOutline"
	outline.Parent = model
	local tag = roblox.Instance.new("BillboardGui")
	tag.Name = "GuildTag"
	tag.Adornee = model.Head
	tag:SetAttribute("GuildId", guild)
	local plate = roblox.Instance.new("Frame")
	plate.Name = "Plate"
	plate.Parent = tag
	local side = roblox.Instance.new("TextLabel")
	side.Name = "Side"
	side.Parent = plate
	tag.Parent = model.Head
	return model
end
local ally = character("Ally", "a")
local enemy = character("Enemy", "b")
rt:require(ctx, modules.GuildTags).start()
rt:require(ctx, modules.Hud).start()
rt:run(0.5, 0.05)
assert(ally.SideOutline.OutlineColor.B > ally.SideOutline.OutlineColor.R, "味方の輪郭は青")
assert(enemy.SideOutline.OutlineColor.R > enemy.SideOutline.OutlineColor.G, "敵の輪郭は橙")
assert(not ally:FindFirstChild("SideGroundRing"), "足元も同じ陣営色")
assert(enemy.Humanoid.HealthDisplayType == roblox.Enum.HumanoidHealthDisplayType.AlwaysOff, "敵の標準HPバーは隠す")
assert(ally.Humanoid.HealthDisplayType == roblox.Enum.HumanoidHealthDisplayType.AlwaysOn, "味方のHPバーは残す")
me:SetAttribute("GuildId", "b")
rt:run(0.5, 0.05)
assert(ally.SideOutline.OutlineColor.R > ally.SideOutline.OutlineColor.G, "所属変更後は元味方が橙")
assert(enemy.SideOutline.OutlineColor.B > enemy.SideOutline.OutlineColor.R, "所属変更後は敵だった人が青")
assert(enemy.Humanoid.HealthDisplayType == roblox.Enum.HumanoidHealthDisplayType.AlwaysOn, "所属変更にHP表示も追従")
-- Studioでは札だけ先に複製され、Adorneeや文字の子が後で届く場合がある。
local delayed = rt:addPlayer("Delayed")
delayed:LoadCharacterAsync()
local delayedTag = roblox.Instance.new("BillboardGui")
delayedTag.Name = "GuildTag"
delayedTag:SetAttribute("GuildId", "b")
delayedTag.Parent = delayed.Character
rt.workspace.DescendantAdded:Fire(delayedTag)
rt:run(0.5, 0.05)
local plate = roblox.Instance.new("Frame")
plate.Name = "Plate"
plate.Parent = delayedTag
local side = roblox.Instance.new("TextLabel")
side.Name = "Side"
side.Parent = plate
rt:run(0.5, 0.05)
assert(side.Text ~= "" and delayedTag.Adornee == delayed.Character.Head, "遅れて届いた札も表示先を設定")
assert(not delayed.Character:FindFirstChild("SideGroundRing"), "遅れて届いた味方も青")
local symbol = roblox.Instance.new("Part")
symbol.Name = "Keepheart"
symbol.CFrame = roblox.CFrame.new(0, 5, -20)
symbol.Parent = rt.workspace
rt.services.CollectionService:AddTag(symbol, "Keepheart")
local state = { phase = "running", symbolHp = 50, symbolMax = 100, guilds = {} }
net.event("BattleState"):FireClient(me, state)
rt:run(0.5, 0.05)
local bar = symbol:FindFirstChild("WorldSymbolBar")
assert(bar and bar.Enabled and bar:FindFirstChild("WorldSymbolFill", true).Size.X.Scale == 0.5, "象徴の上に残りHP半分を表示")
state.symbolHp = 25
net.event("BattleState"):FireClient(me, state)
rt:run(0.5, 0.05)
assert(bar:FindFirstChild("WorldSymbolFill", true).Size.X.Scale == 0.25, "HPの減少が追従する")
state.phase = "waiting"
net.event("BattleState"):FireClient(me, state)
rt:run(0.5, 0.05)
assert(not bar.Enabled, "戦闘外はHP表示を隠す")
local fx = rt:require(ctx, rep.ClientCommon.Fx)
fx.start()
local joint = roblox.Instance.new("Motor6D")
joint.Name = "Waist"
joint.C0 = roblox.CFrame.new(0, 1, 0)
joint.Parent = ally.Head
local originalPose = joint.C0
local originalRoot = ally.HumanoidRootPart.CFrame
local originalSymbol = symbol.CFrame
for _ = 1, 6 do
	net.event("Fx"):FireClient(me, { t = "hit", victim = ally, attacker = me.Character, pos = ally.HumanoidRootPart.CFrame.Position, amount = 20 })
	net.event("Fx"):FireClient(me, { t = "hit", victim = symbol, symbol = true, pos = symbol.CFrame.Position, amount = 20 })
	rt:run(0.05, 0.01)
end
rt:run(0.4, 0.05)
assert(ally.HumanoidRootPart.CFrame == originalRoot, "被弾演出で当たり判定の根を動かさない")
assert(joint.C0 == originalPose and symbol.CFrame == originalSymbol, "連続被弾の後も姿勢と結晶の角度を戻す")
-- 新R15のAnimationConstraintはC0ではなくTransformへ反動を重ねる。
joint:Destroy()
local upgraded = roblox.Instance.new("AnimationConstraint")
upgraded.Name = "Waist"
upgraded.Parent = ally.Head
local originalTransform = upgraded.Transform
for _ = 1, 4 do
	net.event("Fx"):FireClient(me, { t = "hit", victim = ally, attacker = me.Character, pos = ally.HumanoidRootPart.CFrame.Position, amount = 20 })
	rt:run(0.05, 0.01)
	assert(upgraded.Transform ~= originalTransform, "新R15でも被弾姿勢を重ねる")
	-- Studioの物理処理による小さな回転丸め差も再現する。
	upgraded.Transform *= roblox.CFrame.Angles(0.0000001, 0, 0)
end
rt:run(0.4, 0.01)
assert(upgraded.Transform:FuzzyEq(originalTransform, 0.00001), "新R15は反動を累積せず元のTransformへ戻す")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 味方敵の輪郭・足元・象徴HP表示のテスト OK")
