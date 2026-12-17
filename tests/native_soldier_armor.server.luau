-- Local Studio integration fixture only; excluded from both Rojo projects.
local root = Instance.new("Folder")
root.Name = "Nov26ArmorReview"
root.Parent = workspace
local floor = Instance.new("Part")
floor.Size, floor.Position, floor.Anchored = Vector3.new(250, 1, 150), Vector3.new(0, -0.5, 0), true
floor.Parent = root
local armor = require(game.ServerScriptService.Battle.SoldierArmor)
workspace:SetAttribute("Nov26ArmorStage", "required")
local appearance = require(game.ServerScriptService.Battle.GuardAppearance)
local animation = require(game.ServerScriptService.Battle.SoldierAnimation)
local report = { models = 0, selected = 0, accessories = 0, colliders = 0, gauntletBindings = 0, bodyParts = 0, buildTimes = {}, frameTimes = {} }
local start = os.clock()
for i = 1, 30 do
	workspace:SetAttribute("Nov26ArmorStage", "creating " .. i)
	local t = os.clock()
	local m = armor.create()
	workspace:SetAttribute("Nov26ArmorStage", "created " .. i)
	table.insert(report.buildTimes, os.clock() - t)
	m.Name = "Soldier" .. i
	m:PivotTo(CFrame.new((i % 10) * 6, 4, math.floor((i - 1) / 10) * 12))
	m.Parent = root
	armor.attach(m)
	task.wait(0.25)
	local hr = m.HumanoidRootPart
	hr:SetNetworkOwner(nil)
	appearance.apply(m, if i % 2 == 0 then Color3.fromRGB(200, 60, 60) else Color3.fromRGB(60, 110, 210), "🛡️")
	animation.start(m)
	report.models += 1
	if m:GetAttribute("CatalogArmor") then
		report.selected += 1
	end
	report.accessories += #m.Humanoid:GetAccessories()
	for _, a in m.Humanoid:GetAccessories() do
		for _, p in a:GetDescendants() do
			if p:IsA("BasePart") and (p.CanCollide or p.CanTouch or p.CanQuery or not p.Massless) then
				report.colliders += 1
			end
		end
		local h = a:FindFirstChild("Handle")
		local r = h and h:FindFirstChildWhichIsA("RigidConstraint")
		if a.Name:lower():find("gauntlet") and r and r.Attachment1 and r.Attachment1.Parent.Name:find("LowerArm") then
			report.gauntletBindings += 1
		end
	end
	for _, p in m:GetChildren() do
		if p:IsA("BasePart") and p.Name:sub(1, 7) == "Soldier" then
			report.bodyParts += 1
			assert(not p.CanCollide and not p.CanQuery and not p.CanTouch and p.Massless, "decoration collision")
		end
	end
end
report.totalBuild = os.clock() - start
workspace:SetAttribute("Nov26ArmorBuilt", true)
for i = 1, 180 do
	local dt = game.RunService.Heartbeat:Wait()
	table.insert(report.frameTimes, dt)
	if i % 30 == 1 then
		for _, m in root:GetChildren() do
			if m:IsA("Model") then
				local pos = m.HumanoidRootPart.Position
				m.Humanoid:MoveTo(pos + Vector3.new(if i % 60 < 30 then 8 else -8, 0, 0))
			end
		end
	end
end
report.memoryMB = game.Stats:GetTotalMemoryUsageMb()
workspace:SetAttribute("Nov26ArmorReport", game.HttpService:JSONEncode(report))
workspace:SetAttribute("Nov26ArmorReady", true)
