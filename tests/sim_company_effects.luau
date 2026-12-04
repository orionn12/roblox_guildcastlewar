--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local net = rt.requireInstance(shared.Net)
net.setup()
local p, ally = rt:addPlayer("Viewer"), rt:addPlayer("Ally")
p:LoadCharacterAsync()
ally:LoadCharacterAsync()
local ctx = rt:createClient(p)
local effects = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Fx)
effects.start()
local pos = p.Character:GetPivot().Position
local folder = rt.workspace.LocalFx
ally.Character:SetAttribute("Combatant", true)
ally.Character:SetAttribute("Poisoned", true)
rt:run(0.3)
-- 毒の表示は StatusVisuals（#175：頭上の「どく」の札と緑の泡）
assert(folder:FindFirstChild("PoisonBubble", true), "毒は霧が消えた後も状態が見える")
rt:run(6)
assert(folder:FindFirstChild("PoisonBubble", true), "自然治癒しない毒の表示も持続")
ally.Character:SetAttribute("Poisoned", false)
rt:run(0.3)
assert(not folder:FindFirstChild("PoisonBubble", true), "毒解除で表示を片付ける")
local function fx(d)
	net.event("Fx"):FireClient(p, d)
end
fx({ t = "companyLink", model = p.Character, target = ally.Character, duration = 10, range = 38 })
rt:run(0.1)
assert(folder:FindFirstChild("CompanyEnergy"), "ソウルリンクの線")
ally.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(100, 0, 0)))
rt:run(0.1)
assert(not folder:FindFirstChild("CompanyEnergy"), "距離でリンクの線が消える")
-- ソウルリンクの線は2本まで（2026-10-21 会社）。3本目で一番古い線が消える
local third = rt:addPlayer("Third")
third:LoadCharacterAsync()
local fourth = rt:addPlayer("Fourth")
fourth:LoadCharacterAsync()
ally.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(4, 0, 0)))
third.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(-4, 0, 0)))
fourth.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(0, 0, 4)))
local function energy(): number
	local n = 0
	for _, item in folder:GetChildren() do
		if item.Name == "CompanyEnergy" then
			n += 1
		end
	end
	return n
end
fx({ t = "companyLink", model = p.Character, target = ally.Character, duration = 10, range = 38, id = 1 })
fx({ t = "companyLink", model = p.Character, target = third.Character, duration = 10, range = 38, id = 2 })
rt:run(0.1)
assert(energy() == 2 and folder:FindFirstChild("CompanyEnergyGlow"), "緑の光の線を2本保てる")
fx({ t = "companyLink", model = p.Character, target = fourth.Character, duration = 10, range = 38, id = 3 })
rt:run(0.1)
assert(energy() == 2, "3本目で古い線が消える")
fx({ t = "companyLinkCut", model = p.Character, target = third.Character, id = 2 })
rt:run(0.1)
assert(energy() == 1, "切れた線を消す")
fx({ t = "companyLinkCut", model = p.Character, target = fourth.Character, id = 3 })
rt:run(0.1)
third.Character:Destroy()
fourth.Character:Destroy()
-- ライト（2026-10-21 会社）：自分の上の光の玉が光を放つ
fx({ t = "companyLightOrb", model = p.Character, radius = 10, duration = 1.4 })
rt:run(0.3)
local orb = folder:FindFirstChild("LightOrb")
assert(orb and orb.CFrame.Position.Y > p.Character:GetPivot().Position.Y + 3 and orb:FindFirstChildOfClass("PointLight"), "ライトは頭上の光の玉")
rt:run(1.5)
assert(not folder:FindFirstChild("LightOrb"), "ライトの玉は時間で片付ける")
p.Character:SetAttribute("FastCastReady", true)
for _, kind in { "bless", "guard", "fast", "shield" } do
	fx({ t = "companyBuff", model = p.Character, kind = kind, duration = 2 })
	assert(folder:FindFirstChild("SpellBuff_" .. kind), "強化の絵 " .. kind)
end
assert(folder.SpellBuff_bless:FindFirstChild("AngelFeather") and folder.SpellBuff_bless:FindFirstChild("HaloBead"), "ブレスは天使の羽と光の輪")
assert(folder.SpellBuff_guard.Size.Y >= 6 and folder.SpellBuff_guard:FindFirstChild("GuardVeilMotes"), "ホーリーガードは青いベールで体を包む")
assert(folder.SpellBuff_fast:FindFirstChild("SpellbookPages"), "ファストキャストは本")
assert(folder.SpellBuff_shield.Size.Y >= 6, "魔法盾は体を包む")
fx({ t = "melee", weapon = "staff_wind", origin = pos, dir = roblox.Vector3.new(0, 0, -1), range = 9, angle = 100 })
assert(folder:FindFirstChild("WindLance"), "風の槍は斬撃と別の演出")
fx({ t = "proj", weapon = "staff_missile", id = 777, origin = pos, dir = roblox.Vector3.new(1, 0, 0), speed = 30, range = 10 })
assert(folder:FindFirstChild("MagicMissile"), "魔法の矢")
for _, kind in { "healing", "sanctuary", "barrier", "light", "explosion" } do
	fx({ t = "companyArea", pos = pos, radius = 10, duration = 2, kind = kind })
	assert(folder:FindFirstChild("SpellArea_" .. kind), "領域 " .. kind)
end
assert(folder:FindFirstChild("SanctuaryMotes", true), "sanctuary uses the gallery's soft golden light")
fx({ t = "companyArea", pos = pos, radius = 10, duration = 2, kind = "quake" })
fx({ t = "cast", model = p.Character, weapon = "gstaff_quake", duration = 2, pos = pos, radius = 18 })
-- 12/4ユーザー：大魔法などの魔法陣は自分が使っても見える（アースクエイクにも詠唱の魔法陣を出す）
assert(folder:FindFirstChild("CastCircle", true), "earthquake shows its casting circle")
rt:run(0.2)
assert(folder:FindFirstChild("QuakeSlab", true), "earthquake keeps ground deformation")
assert(not folder:FindFirstChild("SpellArea_quake", true) and not folder:FindFirstChild("QuakeCrater", true), "earthquake has no circular overlays")
for _, weapon in { "stealth_bind", "stealth_pin" } do
	local before = #folder:GetDescendants()
	fx({ t = "proj", weapon = weapon, id = 888, origin = pos, dir = roblox.Vector3.new(1, 0, 0), speed = 30, range = 10 })
	assert(#folder:GetDescendants() == before, "shadow projectiles have no visible orb or trail")
end
fx({ t = "companyLightning", pos = pos })
fx({ t = "companyWater", pos = pos, dir = roblox.Vector3.new(0, 0, -1), range = 30, duration = 1 })
fx({ t = "companyBolt", from = pos + roblox.Vector3.new(0, 0, 10), model = p.Character, kind = "quick" })
p.Character:SetAttribute("Combatant", true)
p.Character:SetAttribute("Frozen", true)
fx({ t = "status", model = p.Character, kind = "freeze", duration = 5 })
rt:run(0.3)
assert(folder:FindFirstChild("FreezeBlock", true), "氷結が見える")
p.Character:SetAttribute("Frozen", false)
rt:run(0.3)
assert(not folder:FindFirstChild("FreezeBlock", true), "割れたら氷の演出を除去")
-- 12/1（#456）から目くらましは地面の円で描く。ゲームの見下ろしのカメラのように、地面の位置を画面の位置に写して確かめる
local root = p.Character.HumanoidRootPart
local center = root.CFrame.Position
rt.worldToViewport = function(_camera, at)
	return roblox.Vector3.new(640 + (at.X - center.X) * 6, 360 + (at.Z - center.Z) * 6, 50), true
end
p.Character:SetAttribute("Blinded", true)
rt:run(0.1)
assert(ctx.playerGui.SpellVision.Enabled, "白い視界制限")
local rows, core = 0, 1
for _, edge in ctx.playerGui.SpellVision:GetChildren() do
	assert(edge.Name == "VisionVeil", "円の行の帯だけ（画面全体の四角い幕は使わない）: " .. edge.Name)
	if edge.Visible then
		rows += 1
		assert(not edge.Active and not edge.Selectable, "入力を奪わない")
		local gradient = edge:FindFirstChildOfClass("UIGradient")
		assert(gradient, "行ごとに縁を薄める")
		local keys = gradient.Transparency.Keypoints
		assert(keys[1].Value == 1 and keys[#keys].Value == 1, "縁は外へ向かって透明になる")
		for _, k in keys do
			core = math.min(core, k.Value)
		end
	end
end
assert(rows > 20 and core <= 0.08, `円の中はほぼ見えない濃さ（行{rows}・最も濃い{core}）`)
assert(ctx.playerGui.SpellVision.DisplayOrder < 3, "視界制限中も操作ボタンとHUDは見える")
p.Character:SetAttribute("Blinded", false)
p.Character:SetAttribute("Darkened", true)
rt:run(0.1)
assert(ctx.playerGui.SpellVision.Enabled, "暗闇の視界制限")
p.Character:SetAttribute("Darkened", false)
rt:run(0.1)
assert(not ctx.playerGui.SpellVision.Enabled, "解除で視界が戻る")
p.Character:SetAttribute("Darkened", true)
p.Character:SetAttribute("TrueSight", true)
rt:run(0.1)
assert(not ctx.playerGui.SpellVision.Enabled, "見破りは強い視界制限も無効")
p.Character:SetAttribute("Darkened", false)
p.Character:SetAttribute("TrueSight", false)
rt.worldToViewport = nil
for _, part in folder:GetDescendants() do
	if part:IsA("BasePart") then
		assert(not part.CanCollide and not part.CanQuery and not part.CanTouch, "演出に当たり判定なし")
	end
end
rt:run(3)
assert(folder:FindFirstChild("SpellBuff_fast"), "次回詠唱の本は詠唱するまで期限で消さない")
p.Character:SetAttribute("FastCastReady", false)
rt:run(0.3)
for _, part in folder:GetChildren() do
	assert(not string.find(part.Name, "Spell") and part.Name ~= "CompanyEnergy", "演出の期限後に残骸なし")
end
ally.Character:PivotTo(roblox.CFrame.new(pos + roblox.Vector3.new(3, 0, 0)))
fx({ t = "companyBuff", model = ally.Character, kind = "guard", duration = 30 })
fx({ t = "companyLink", model = p.Character, target = ally.Character, duration = 10, range = 38 })
rt:run(0.1)
ally.Character:SetAttribute("Poisoned", true)
rt:run(0.4)
assert(folder:FindFirstChild("PoisonBubble", true), "倒される前の毒の泡")
ally.Character:Destroy()
rt:run(0.3)
assert(
	not folder:FindFirstChild("PoisonBubble", true) and not folder:FindFirstChild("PoisonBubble"),
	"いなくなったモデルの毒の泡と札を残さない"
)
fx({ t = "basicEvade", model = p.Character })
fx({ t = "basicIntimidate", pos = pos, radius = 10 })
assert(folder:FindFirstChild("EvasionAfterimage") and folder:FindFirstChild("Intimidation"), "回避と威圧の演出")
rt:run(1)
assert(not folder:FindFirstChild("EvasionAfterimage") and not folder:FindFirstChild("Intimidation"), "回避と威圧の演出は時間で片付ける")
assert(not folder:FindFirstChild("SpellBuff_guard") and not folder:FindFirstChild("CompanyEnergy"), "モデル破棄後に強化やリンクを残さない")
for _, warning in rt.warnings do
	assert(not string.find(warning, "[Fx]", 1, true), warning)
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("会社決定の演出：領域・バリア・リンク切断・雷・水流・強化・氷結・視界回復・後始末 OK")
