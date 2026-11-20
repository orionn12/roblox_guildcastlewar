--!strict
-- 会社午後決定：囮の独立、倍率、画面の呼び方、ランダムヒント。
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
math.randomseed(20261025)
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local rep = rt.game.ReplicatedStorage
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local locale = rt.requireInstance(rep.Shared.Locale)
local weapons = rt.requireInstance(rep.Shared.Data.Weapons)
for _, w in weapons.list do
	for _, lang in { "ja", "en" } do
		local text = locale.weaponDetail(w.id, lang)
		assert(not text:find("MCT") and not text:find("で1回"), w.id .. " 古い呼び方なし")
		if lang == "en" then
			assert(not text:match("%f[%a]CT%f[%A]") and not text:match("%f[%a]CD%f[%A]"), w.id .. " 英語Cooldown")
		end
	end
end
local progression = rt.requireInstance(rep.Shared.Progression)
local activity = {
	damageDealt = 1000,
	damageTaken = 0,
	support = 0,
	moved = 100,
	kills = 0,
	assists = 0,
	captures = 0,
	contributionScore = 1000,
	ownerContributionScore = 1000,
	activeSeconds = 900,
	matchDurationSeconds = 900,
}
-- #370: guild membership adds no multiplier; Plus/Premium and daily still stack.
for _, c in { { false, false, false, 300 }, { true, false, false, 300 }, { false, true, false, 360 }, { true, true, false, 360 }, { true, true, true, 432 } } do
	activity.guild, activity.premium, activity.dailyBattle = c[1], c[2], c[3]
	local amount, lines = progression.money(activity)
	assert(amount == c[4], "倍率は重複し上限300は倍率前: " .. amount)
	local sum = 0
	for _, line in lines do
		sum += line.amount
	end
	assert(sum == amount, "内訳と受取額の一致")
end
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
	guildIndex = function(id)
		return if id == "A" then 1 else 2
	end,
})
local function create(name, guild)
	local player = rt:addPlayer(name)
	player:LoadCharacterAsync()
	return combat.register(player.Character, { player = player, name = name, guildId = guild, actives = {}, passives = {}, noProtection = true })
end
local owner, foe = create("Owner", "A"), create("Foe", "B")
local V, C = R.Vector3.new, R.CFrame.new
local origin, dir = V(0, 4, -100), V(0, 0, -1)
owner.root.CFrame, foe.root.CFrame = C(origin), C(origin + V(50, 0, 0))
owner.moveGraceUntil, foe.moveGraceUntil = 10000, 10000
local passives = {}
for _, p in rt.requireInstance(rep.Shared.Data.Passives).list do
	if p.effect == "placement_master" or p.effect == "placement_quality" or p.effect == "placement_comfort" or p.effect == "raging_placements" then
		table.insert(passives, p.id)
	end
end
combat.updateLoadout(owner, { "trap_decoy", "trap_detonate" }, passives)
owner.humanoid.Health = 50
assert(weapons.byId.trap_decoy.cooldown == 30, "囮のCTは30秒")
assert(combat.useSkill(owner, 1, dir))
rt:run(0.1)
local decoy = rt.workspace.Placeables:GetChildren()[1]
assert(decoy:GetAttribute("Kind") == "decoy" and decoy:GetAttribute("MaxHp") == owner.humanoid.MaxHealth / 2, "独立した人形のHPは最大HPの半分")
assert(decoy:GetAttribute("Activations") == nil and decoy:FindFirstChild("DecoyAppearance"), "作動回数なし・見える姿を持つ")
local hp = foe.humanoid.Health
foe.root.CFrame = C(decoy.CFrame.Position + V(0, 0, 1))
rt:run(1)
owner.gcdUntil = 0
assert(combat.useSkill(owner, 2, dir))
rt:run(0.1)
assert(decoy.Parent and foe.humanoid.Health == hp, "接近・一斉起爆で爆発しない")
foe.root.CFrame = C(origin + V(50, 0, 0))
rt:run(20)
assert(decoy.Parent and owner.humanoid.Health == 50, "安心・暴れる設置物の対象外")
assert(owner.cooldowns[1] > rt.workspace:GetServerTimeNow(), "設置物名人でCT加速しない")
rt:run(40)
assert(not decoy.Parent, "質アップでも60秒で消える")
owner.gcdUntil = 0
assert(combat.useSkill(owner, 1, dir), "期限後に再設置")
rt:run(0.1)
local old = rt.workspace.Placeables:GetChildren()[1]
owner.cooldowns[1], owner.gcdUntil = 0, 0
assert(combat.useSkill(owner, 1, dir), "置き直し")
rt:run(0.1)
assert(not old.Parent and combat.getPlaceablesCount() == 1, "名人でも人形は1体だけ")
decoy = rt.workspace.Placeables:GetChildren()[1]
owner.root.CFrame = C(origin + V(30, 0, 0))
foe.root.CFrame = C(decoy.CFrame.Position + V(0, 0, 6))
combat.updateLoadout(foe, { "sword_bash" }, {})
local before = foe.humanoid.Health
-- 11/20 基本HP300：人形のHPは最大HPの半分（150）になり、2回では壊れない。壊れるまで攻撃する。
for _ = 1, 5 do
	foe.cooldowns[1], foe.gcdUntil = 0, 0
	assert(combat.useSkill(foe, 1, dir), "人形へ攻撃")
	rt:run(0.1)
	if not decoy.Parent then
		break
	end
end
assert(not decoy.Parent and before - foe.humanoid.Health == 45, "破壊時のみ1回・質アップでも45ダメージ")
local ctx = rt:createClient(owner.player)
local travel = rt:require(ctx, rep.ClientCommon.TravelScreen)
travel.start()
local previous = nil
local seen = {}
for _ = 1, 30 do
	local gui = travel.show()
	local id = gui:GetAttribute("HintId")
	assert(id ~= previous, "同じヒントを連続させない")
	previous = id
	local picture = gui:FindFirstChild("RealisticHintPainting", true).Image
	assert(
		id == "H-5" or picture:find("rbxassetid://", 1, true) or picture:find("rbxthumb://", 1, true),
		"tutorial uses uploaded art or the equipment instructions diagram"
	)
	if id == "H-5" then
		assert(gui:FindFirstChild("EquipmentStep3", true), "equipment guide has all three illustrated steps")
	end
	seen[id] = true
	assert(gui:FindFirstChild("HintPainting", true) and gui:FindFirstChild("HintText", true).Text ~= "", "絵と説明文を表示")
end
assert(seen["H-1"] and seen["H-2"] and seen["H-3"] and seen["H-4"], "4種類すべてを選べる")
local getService = ctx.values.game.GetService
local fetched = {}
local previewSucceeds = true
ctx.values.game.GetService = function(self, name)
	if name == "ContentProvider" then
		return {
			PreloadAsync = function(_, contents, callback)
				local uri = contents[1]
				table.insert(fetched, uri)
				local success = previewSucceeds and uri:sub(1, 11) == "rbxthumb://"
				if success then
					for _, p in owner.player.PlayerGui:GetDescendants() do
						if p:IsA("ImageLabel") and p.Image == uri then
							p.IsLoaded = true
						end
					end
				end
				callback(uri, if success then R.Enum.AssetFetchStatus.Success else R.Enum.AssetFetchStatus.Failure)
			end,
		}
	end
	return getService(self, name)
end
local fallbackGui
repeat
	fallbackGui = travel.show()
until fallbackGui:GetAttribute("HintId") == "H-3"
rt:run(0.2)
local painting = fallbackGui:FindFirstChild("RealisticHintPainting", true)
local preview = fallbackGui:FindFirstChild("HintPreview", true)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
local primitiveCount = 0
for _, node in fallbackGui:FindFirstChild("HintPainting", true):GetChildren() do
	if node:IsA("BasePart") then
		primitiveCount += 1
	end
end
assert(primitiveCount <= 1, "guild hint no longer builds the old three flags even while both images fail")
assert(
	#fetched >= 2 and fetched[#fetched - 1]:find("rbxassetid://", 1, true) and fetched[#fetched]:find("w=768&h=432", 1, true),
	"failed full image retries Roblox's landscape preview"
)
assert(preview and preview.Visible and not fallbackGui:FindFirstChild("HintPainting", true).Visible, "loaded illustration preview replaces primitive fallback")
assert(painting.Image:find("rbxassetid://", 1, true), "failed preload retains original image for late decoding")
painting.IsLoaded = true
painting:GetPropertyChangedSignal("IsLoaded"):Fire()
rt:run(0.1)
assert(painting.Visible and not preview.Parent, "late full image replaces the preview without another teleport")
previewSucceeds = false
repeat
	fallbackGui = travel.show()
until fallbackGui:GetAttribute("HintId") == "H-3"
rt:run(0.2)
painting = fallbackGui:FindFirstChild("RealisticHintPainting", true)
assert(painting.Visible and not fallbackGui:FindFirstChild("HintPainting", true).Visible, "both image requests failing never restores the retired guild flags")
painting.IsLoaded = true
painting:GetPropertyChangedSignal("IsLoaded"):Fire()
rt:run(0.1)
assert(painting.Visible and not fallbackGui:FindFirstChild("HintPreview", true), "late image decoding recovers even after both preload requests failed")
net.event("TravelScreen"):FireClient(owner.player, false)
assert(not travel.visible(), "移動失敗時は画面を解除")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS afternoon: terminology, decoy independence, reward stacking and four illustrated hints")
