--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local player = rt:addPlayer("Viewer")
player:LoadCharacterAsync()
local ctx = rt:createClient(player)
local art = rt:require(ctx, rep.ClientCommon.SkillIllustration)
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local root = ui.frame(ui.screen("ArtCheck"))
local catalog = rt.requireInstance(rep.Shared.SystemCatalog)
local signatures = {}
local shapeSignatures = {}
local count = 0
for id in catalog do
	local picture = art.add(root, id)
	assert(picture:GetAttribute("ItemId") == id and picture:FindFirstChildOfClass("Camera"), "正しい技の絵")
	local pieces = {}
	for _, node in picture:GetChildren() do
		if node:IsA("BasePart") then
			table.insert(pieces, node.Name .. tostring(node.CFrame) .. tostring(node.Size) .. tostring(node.Color))
		end
	end
	local signature = table.concat(pieces, "|")
	assert(not signatures[signature], "別々の絵: " .. id .. " / " .. tostring(signatures[signature]))
	signatures[signature] = id
	-- 位置の違いだけでなく、形の組み合わせ（部品の名前と大きさ）が違うこと（#186：その技に合った別々の絵）
	assert(picture:GetAttribute("Motif") == id, "専用のモチーフで描いている: " .. id)
	local shapes = {}
	for _, node in picture:GetChildren() do
		if node:IsA("BasePart") and node.Name ~= "Stroke" then
			table.insert(shapes, node.Name .. tostring(node.Size))
		end
	end
	table.sort(shapes)
	local shape = table.concat(shapes, "|")
	assert(not shapeSignatures[shape], "形の組み合わせが同じ絵: " .. id .. " / " .. tostring(shapeSignatures[shape]))
	shapeSignatures[shape] = id
	count += 1
	picture:Destroy()
end
assert(count == 91, "51技と40パッシブの専用画")
local weapons = rt.requireInstance(rep.Shared.Data.Weapons)
assert(weapons.byId.greatsword_slam.englishName == "Earth Impact", "改名しても保存IDは維持")
assert(weapons.byId.greatsword_howl.range == 50 and weapons.byId.greatsword_howl.angle == 160, "ハウリングを広い扇状に")
local fx = rt:require(ctx, rep.ClientCommon.Fx)
fx.start()
local target = R.Vector3.new(20, 3, -25)
net.event("Fx"):FireClient(player, { t = "cast", model = player.Character, weapon = "gstaff_meteor", duration = 3, pos = target, radius = 9, guild = "a" })
rt:run(0.3)
local circles, farthest = 0, 0
for _, node in rt.workspace.LocalFx:GetChildren() do
	if node.Name == "CastCircle" then
		-- 11/28（#445）：魔法陣は1枚の板に描く。外の輪の半径＝板の幅の半分−余白0.5。
		local flat = node.CFrame.Position - target
		assert(R.Vector3.new(flat.X, 0, flat.Z).Magnitude < 0.5, "魔法陣の中心は着弾地点")
		farthest = math.max(farthest, node.Size.X / 2 - 0.5)
		circles += 1
	end
end
-- 2026-10-20 会社：魔法陣は着弾地点に、範囲の大きさ（半径9）に合わせて大きく
assert(farthest < 9 + 1.5, "魔法陣は着弾地点へ（範囲の外へはみ出さない）")
assert(farthest > 7, "範囲が大きい魔法は魔法陣も大きい")
assert(circles > 0 and not rt.workspace.LocalFx:FindFirstChild("CastArea"), "塗りつぶした丸を線の魔法陣に置換")
net.event("Fx"):FireClient(player, { t = "castInterrupted", model = player.Character })
rt:run(0.1)
assert(not rt.workspace.LocalFx:FindFirstChild("CastCircle"), "中断時に魔法陣を片付ける")
player.Character:SetAttribute("Combatant", true)
player.Character:SetAttribute("Poisoned", true)
rt:run(0.3)
assert(not rt.workspace.LocalFx:FindFirstChild("Chip_poison", true), "状態異常の札を作らない")
local preview = ui.screen("VisualCandidateTest", 50)
rt:require(ctx, rep.ClientCommon.VisualPreview).open(preview)
assert(preview:FindFirstChild("MapStyleA", true) and preview:FindFirstChild("MapStyleB", true), "城と画面の候補を比較できる")
local cards = 0
for _, node in preview:GetDescendants() do
	if string.sub(node.Name, 1, 8) == "Preview_" then
		cards += 1
	end
end
assert(cards == 91, "候補画面から全91品の絵も確認できる")
local style = preview:FindFirstChild("StyleA", true)
assert(style:IsA("TextButton") and style.Selectable, "パッドで候補を選択できる")
rt:click(style)
rt:run(0.1)
local windows = 0
for _, node in preview:GetDescendants() do
	if node.Name == "Window" and node:IsA("Frame") then
		windows += 1
	end
end
assert(windows == 2, "候補を選ぶと大きな地図で比較できる")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 全91品の固有画・改名互換・扇形・着弾魔法陣・中断・状態異常の札撤去")
