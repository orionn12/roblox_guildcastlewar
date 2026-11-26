--!strict
-- Catalog failures must retain a playable handmade soldier; checked rigs are
-- cached without sharing live mutations. Asset appearance is verified in Studio.
local R = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
R.implementMethod("Humanoid", "GetAccessories", function(h)
	local list = {}
	for _, a in h.Parent:GetChildren() do
		if a:IsA("Accessory") then
			table.insert(list, a)
		end
	end
	return list
end)
for _, mode in { require("@lune/process").args[1] or "success" } do
	local rt = Runtime.new()
	rt:mountProject("battle.project.json")
	local calls = 0
	rt.services.Players.CreateHumanoidModelFromDescription = function(_, desc)
		calls += 1
		local hasHat, hat = pcall(function()
			return desc.HatAccessory
		end)
		if not hasHat or hat ~= "98439774961166" then
			return rt.makeCharacter("Fallback")
		end
		if mode == "loadFailure" then
			error("forced asset service outage")
		end
		if mode == "slow" then
			rt.task.wait(12)
		end
		local m = rt.makeCharacter("Catalog")
		for _, side in { "Left", "Right" } do
			for _, suffix in { "LowerArm", "Hand", "LowerLeg", "Foot" } do
				local p = R.Instance.new("Part")
				p.Name, p.Size, p.CFrame, p.Parent = side .. suffix, R.Vector3.one, R.CFrame.new(), m
			end
		end
		for i = 1, (if mode == "missing" then 6 else 7) do
			local a = R.Instance.new("Accessory")
			a.Name, a.Parent = "Armor" .. i, m
			local h = R.Instance.new("Part")
			h.Name, h.CFrame, h.Parent = "Handle", R.CFrame.new(), a
			local mesh = R.Instance.new("SpecialMesh")
			mesh.MeshId = if mode == "missingMesh" then "" else "rbxassetid://1"
			mesh.Parent = h
		end
		local malicious = R.Instance.new("Script")
		malicious.Name, malicious.Parent = "CatalogScript", m
		return m
	end
	local armor = rt.requireInstance(rt.game.ServerScriptService.Battle.SoldierArmor)
	local appearance = rt.requireInstance(rt.game.ServerScriptService.Battle.GuardAppearance)
	local model = nil
	rt.task.spawn(function()
		model = armor.create()
	end)
	rt:run(if mode == "slow" then 9 else 1)
	assert(model, "armor loading is bounded")
	local chosen = mode == "success"
	assert((model:GetAttribute("CatalogArmor") == true) == chosen, mode)
	appearance.apply(model, R.Color3.fromRGB(200, 60, 60), "shield")
	assert(model:FindFirstChild("SoldierCape1"), "team cape survives either path")
	assert((model:FindFirstChild("GuardHelmet") ~= nil) ~= chosen, "handmade armor only on fallback")
	assert(not model:FindFirstChild("CatalogScript"), "catalog scripts never execute")
	if chosen then
		for _, name in { "SoldierGauntlet", "SoldierGreave", "SoldierSabatons" } do
			local silver = model:FindFirstChild(name)
			assert(silver and silver.Color == R.Color3.fromRGB(161, 166, 174), "team colors must not repaint selected metal")
		end
		local second = armor.create()
		assert(calls == 1 and second ~= model, "one catalog load, separate live models")
		model:SetAttribute("LiveOnly", true)
		assert(second:GetAttribute("LiveOnly") == nil, "no shared live mutations")
		local plates = 0
		for _, p in model:GetChildren() do
			if p:IsA("BasePart") and p.Name:find("^Soldier") then
				assert(not p.CanCollide and not p.CanTouch and not p.CanQuery and p.Massless, "armor cannot alter hitboxes or mass")
				plates += 1
			end
		end
		assert(plates >= 18, "selected hands and segmented boots are present")
	elseif mode == "slow" then
		local t = rt.now
		assert(not armor.create():GetAttribute("CatalogArmor"), "pending catalog uses handmade fallback")
		assert(rt.now == t, "later requests do not wait on pending catalog")
		rt:run(5)
		assert(armor.create():GetAttribute("CatalogArmor"), "successful background load used for next respawn")
	else
		local before = calls
		armor.create()
		assert(calls == before + 1, "failed catalog is not fetched again during cooldown")
	end
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("PASS soldier armor " .. mode)
end
