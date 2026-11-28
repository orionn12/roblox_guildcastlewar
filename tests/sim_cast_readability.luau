--!strict
local R = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local p = rt:addPlayer("Caster")
p:LoadCharacterAsync()
local ctx = rt:createClient(p)
local common = rt.game.ReplicatedStorage.ClientCommon
local looks = rt:require(ctx, common.SkillLooks)
local effects = rt:require(ctx, common.CompanyEffects)
effects.startVision()
local center = R.Vector3.new(0, 3, -15)
for _, weapon in { "gstaff_meteor", "gstaff_water" } do
	looks.cast({ model = p.Character, weapon = weapon, duration = 10, pos = center, radius = 12 })
	rt:run(0.2)
	local found = false
	for _, item in rt.workspace.LocalFx:GetChildren() do
		if item.Name == "CastCircle" then
			found = true
			-- 11/28（#445）：板そのものは見せず、なめらかな線（芯＋光＋にじみ）だけを光らせる。
			assert(item.Transparency == 1, "#445 板は透明（円盤で青くしない）")
			local light = item:FindFirstChild("CastCircleLight")
			assert(light and light:IsA("SurfaceGui") and light.LightInfluence == 0, "#445 線は光る面に描く")
			local strokes, cores = 0, 0
			for _, stroke in light:GetDescendants() do
				if stroke:IsA("UIStroke") then
					strokes += 1
					assert(stroke.Color.B > stroke.Color.R and stroke.Transparency >= 0.45, "#445 薄い青白の光")
					if stroke.Thickness <= 2 then
						cores += 1
					end
				end
			end
			assert(cores >= 9 and strokes == cores * 3, "#445 細い芯の線ごとに、色の光とにじみを重ねる")
		end
		assert(
			item.Name ~= "CastCircleGlow" and not item:FindFirstChildOfClass("ParticleEmitter"),
			"#437 線以外を青くしない（円盤・青い粒なし）"
		)
	end
	assert(found, "world casting circles still exist")
	looks.cancelCast(p.Character)
end
looks.cast({ model = p.Character, weapon = "gstaff_meteor", duration = 10, pos = center, radius = 12 })
rt:run(0.3)
local gui = p.PlayerGui
assert(not gui:FindFirstChild("CastRangeVisibility"), "ordinary vision must not duplicate the world circle")
for _, effect in { "Darkened", "Blinded" } do
	p.Character:SetAttribute(effect, true)
	rt:run(0.1)
	local overlay = gui:FindFirstChild("CastRangeVisibility")
	assert(overlay and overlay.Enabled and overlay.DisplayOrder > gui.SpellVision.DisplayOrder, "range remains above either veil")
	local first = overlay:GetChildren()[1]
	assert(first.Active == false and first.Selectable == false, "range never steals controller/touch input")
	local before = first.Position
	looks.aimCast(p.Character, center + R.Vector3.new(3, 0, 0))
	rt:run(0.1)
	assert(first.Position ~= before, "projected range follows the server casting target")
	p.Character:SetAttribute(effect, false)
	rt:run(0.1)
	assert(not overlay.Enabled, "range overlay turns off after vision recovers")
	looks.aimCast(p.Character, center)
end
p.Character:SetAttribute("Blinded", true)
p.Character:SetAttribute("TrueSight", true)
rt:run(0.1)
assert(not gui.CastRangeVisibility.Enabled, "TrueSight uses ordinary world rendering")
looks.cancelCast(p.Character)
assert(not gui:FindFirstChild("CastRangeVisibility"), "cancellation removes range overlay")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS pale-blue cast range: dark/light, moving target, input, TrueSight, cancellation")
