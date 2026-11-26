--!strict
-- Studioで1人が掲示板を操作し、通知だけで終わらず本物の戦場へ移行する。
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
math.randomseed(314159)
local rt = Runtime.new({ studioBattlePreview = true })
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:run(1)
local ctx
local p = rt:addPlayer("Solo", function(player)
	ctx = rt:createClient(player)
end)
rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
rt:run(2)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
local ui = ctx.playerGui:FindFirstChild("LobbyUi")
local mage
for _, d in ui:GetDescendants() do
	if d:IsA("TextLabel") and string.find(d.Text, "マジシャン", 1, true) and d.Parent:IsA("TextButton") then
		mage = d.Parent
		break
	end
end
assert(mage, "初期職の選択肢がある")
rt:click(mage)
rt:run(3)
local tutorial = ui:FindFirstChild("TutorialDeploy", true)
if tutorial then
	local uiCommon = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Ui)
	uiCommon.closePanels(ui)
end
local prompt = roblox.Instance.new("ProximityPrompt")
prompt:SetAttribute("Opens", "board")
ctx.prompt:Fire(prompt)
rt:run(1)
assert(not ui:FindFirstChild("SortieButton", true), "入口から直接出撃し、選択窓を開かない")
print("Studio departure: starting the preview")
rt:run(17)
print("Studio departure: preview scene ready")
assert(p:GetAttribute("StudioBattle") == true and rt.workspace:GetAttribute("StudioBattle") == true, "1人で戦場へ移行")
assert(rt.workspace:FindFirstChild("Lobby") == nil, "ロビーの床と練習場が戦場に残らない")
assert(ui.Enabled == false, "ロビー画面を閉じる")
assert(ctx.playerGui:FindFirstChild("Hud"), "戦場の画面を起動")
assert(ctx.playerGui:FindFirstChild("SkillBar").Enabled, "技を操作できる")
assert(not rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.TravelScreen).visible(), "戦場の準備完了後は説明画面が戦闘を覆わない")
local scripts = rt.game:GetService("ServerScriptService")
local match = rt.requireInstance(scripts.BattlePreview.MatchService)
assert(match.getPhase() == "running", "通知ではなく実際の試合が動く")
assert(rt:invokeServer("LobbyRequest", p, "getState").profile.job == "mage", "職業と装備を保持する")
local combat = rt.requireInstance(scripts.Common.CombatService)
local botPositions = {}
for _, npc in combat.allEntities() do
	if not npc.player and npc.alive then
		botPositions[npc.model] = npc.root.CFrame.Position
	end
end
assert(next(botPositions) ~= nil, "Studio内出撃でも練習botを起動する")
rt:run(1)
local movedBot = false
for model, before in botPositions do
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and (root.CFrame.Position - before).Magnitude > 0.1 then
		movedBot = true
	end
end
assert(movedBot, "出現するだけでなくbotの戦闘AIが動く")
local entity = combat.entityOf(p)
assert(entity and #entity.actives == 4, "本物の戦場に4技を登録")
local _, built = match.getMap()
combat.graceMovement(p.Character, 10)
p.Character:PivotTo(roblox.CFrame.new(built.symbolPosition + roblox.Vector3.new(0, 0, 6)))
assert(combat.useSkill(entity, 1, roblox.Vector3.new(0, 0, -1)), "戦場で魔法を使える")
rt:run(2)
local fx = rt.game:GetService("ReplicatedStorage").Remotes.Fx
local impact = p.Character:GetPivot().Position + roblox.Vector3.new(0, 0, -8)
fx:FireClient(p, { t = "meteor", pos = impact, radius = 4, duration = 0.45 })
rt:run(0.1)
local localFx = rt.workspace:FindFirstChild("LocalFx")
local meteor = localFx and localFx:FindFirstChild("FallingMeteor")
assert(meteor and meteor:FindFirstChild("MoltenCore"), "燃える隕石が落下する")
assert(meteor:FindFirstChild("MeteorFireTail", true), "炎の尾を持つ")
fx:FireClient(p, { t = "burst", weapon = "gstaff_meteor", pos = impact, radius = 4 })
rt:run(0.1)
local dust = localFx:FindFirstChild("ImpactDust", true)
assert(dust and dust:GetAttribute("TestEmitted") == 16, "着弾時の土煙を放出")
assert(localFx:FindFirstChild("MeteorFragment"), "着弾の岩片を表示")
rt:run(4)
assert(not localFx:FindFirstChild("FallingMeteor"), "落下モデルを回収")
assert(not localFx:FindFirstChild("MeteorImpact"), "着弾パーティクルを回収")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
local armorFallbacks = 0
for _, warning in rt.warnings do
	if string.find(warning, "[SoldierArmor] catalog unavailable; using handmade armor:", 1, true) then
		assert(string.find(warning, "incomplete soldier catalog rig", 1, true), warning)
		armorFallbacks += 1
	else
		assert(string.find(warning, "DataStore", 1, true), warning)
	end
end
assert(armorFallbacks == 1, "offline avatar fixture reports missing catalog assets once, without repeated fetching")
for _, npc in combat.allEntities() do
	if not npc.player and npc.alive then
		assert(npc.model:FindFirstChild("GuardHelmet") and npc.model:FindFirstChild("SoldierCape1"), "offline fallback remains visibly armored")
	end
end
print("✓ Studio掲示板から1人出撃・職業保持・戦場HUD・技発動 OK")
