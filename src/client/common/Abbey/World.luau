--!nonstrict
local Atelier = require(script.Parent.Atelier)
local World = {}
local at, angle = CFrame.new, CFrame.Angles
local M = Enum.Material
local function tree(a, cf, size, tint)
	a:place("maple", cf, size, tint)
	local origin = at(cf.Position)
	a:penumbra(origin * at(1.9, 0.14, -0.57) * angle(0, 0.39, 0), size * 1.26, size * 0.83, 0.25)
	a:penumbra(origin * at(size * 4.17, 0.153, -size * 1.87) * angle(0, 0.56, 0), size * 1.37, size * 1.1, 0.45)
end
local function hall(a, root)
	for _, p in root:GetDescendants() do
		if not p:IsA("BasePart") then
			continue
		end
		local n = p.Name
		if n == "FountainCollider" then
			require(script.Parent.Battle).fountain(a, p)
		elseif n == "CastleFloor" then
			a:paint(p, 0x292739, M.Slate)
		elseif n == "RedCarpet" or n == "RoomCarpetPath" then
			a:paint(p, 0x881b39, M.Fabric)
		elseif n == "SortieBackWall" then
			a:paint(p, 0x48485f, M.Brick)
		elseif n == "RoyalDoorLeaf" or n == "DoorRaisedPanel" or n == "DoorHandle" or n == "DoorMetalBand" or n == "SortiePillar" then
			a:paint(p)
		end
	end
	for i = -7, 9 do
		for x = -1, 1 do
			local cf = at(x * 48, 0, 16 + i * 32)
			a:place("paving", cf * angle(0, (i + x) % 2 * math.pi, 0), 1, if x == 0 then 0xe2e2ee else 0xb9bfda).CastShadow = false
		end
	end
	for i = -4, 5 do
		a:place("runner", at(0, 0.274, i * 48))
	end
	for i = 0, 7 do
		local z = 60 + (i - 3.5) * 58
		a:place("rose", at(0, 0.342, z), 0.87, 0xc2bdcb)
		for _, s in { -1, 1 } do
			for _, o in { -7, 7 } do
				local f = at(s * 15, 0, z + o)
				a:place("iris", f, 1.16)
				a:lamp(f, 0.95)
				local out = at(s * 26, 0, z + o * 1.58)
				a:place("pier", out, 0.73)
				a:penumbra(out * at(1.35, 0.149, -1.06) * angle(0, 0.51, 0), 2.13, 1.02, 0.19)
				a:place("iris", out * at(-s * 2, 0, -2), 1.25)
				if s * o > 0 then
					a:place("drift", out * at(-2 * s, 0.08, 1.8) * angle(0, i, 0), 1.14).CastShadow = false
					tree(a, out * at(-s * 2, 0, 1.8) * angle(0, i * 0.53, 0), 1.23, if (s + i) % 3 == 0 then 0xae705b else 0xe0ad75)
				end
				a:place("standard", out * at(0, 11, 2.3), 0.63)
			end
		end
	end
	a:place("portal", at(0, 0, -223.66))
	a:place("rose", at(0, 0.35, -205), 1.21)
	for _, s in { -1, 1 } do
		for _, x in { 14, 30, 46, 62 } do
			local k = at(x * s, 0, -221.5)
			a:place("pier", k, 1.23)
			a:penumbra(k * at(1.06, 0.142, 1.83) * angle(0, -0.63, 0), 2.02, 1.06, 0.25)
			a:place("iris", k * at(0, 0, 3.43), 1.59)
			a:lamp(k * at(0, 0, 3.12), 1.48)
			if x > 14 then
				a:place("standard", k * at(-8 * s, 16, -0.37), 1.18)
			end
		end
		for i, z in { -211, -192 } do
			local cf = at(s * (if i == 1 then 24 else 31), 0, z)
			a:shade(cf, 3.6)
			a:place("drift", cf * at(0, 0.08, 0) * angle(0, i * s, 0), 1.29).CastShadow = false
			local tint = if s < 0 then (if i == 1 then 0xa66e6c else 0xdbc392) else (if i == 1 then 0xebc381 else 0xb67564)
			tree(a, cf * angle(0, s * i, 0), if s * i == 1 then 1.2 else 1.4, tint)
			a:place("iris", cf, 1.87)
			a:place("moss", cf * at(-s * 2, 0.114, 2.1), 1.46)
			a:place("moss", cf * at(s, 0.13, -2.2), 1.23)
			for k = 0, 6 do
				a:place("iris", cf * angle(0, k * 1.37, 0) * at(0, 0, 2.4 + k * 0.38), 0.78 + (k % 3) * 0.24, 0xb9cbd9)
			end
		end
		for _, z in { -212, -197 } do
			local cf = at(14 * s, 0, z)
			a:place("iris", cf, 1.18)
			a:lamp(cf, 1)
		end
	end
end
function World.render(root)
	if root:FindFirstChild("Cloister") then
		return
	end
	local a = Atelier.new()
	if root.Name == "Castle" then
		require(script.Parent.Battle).draw(a, root)
	elseif root:GetAttribute("RoomKind") then
		require(script.Parent.Room).draw(a, root)
	else
		hall(a, root)
	end
	a:finish(root)
	if root.Name == "Castle" and game:GetService("RunService"):IsRunning() then
		require(script.Parent.Regiment).start()
	end
end
function World.sun()
	local l = game:GetService("Lighting")
	l.ClockTime, l.GeographicLatitude = 15.88, 26
	l.Brightness, l.ExposureCompensation = 3.35, -0.17
	l.ShadowSoftness = 0.22
	l.Ambient = Color3.fromRGB(61, 50, 88)
	l.OutdoorAmbient = Color3.fromRGB(91, 94, 138)
	l.ColorShift_Top = Color3.fromRGB(47, 21, 9)
	l.EnvironmentDiffuseScale = 0.48
	l.EnvironmentSpecularScale = 0.7
end
local function renderSafely(root)
	if root.Name ~= "Lobby" and root.Name ~= "Castle" then
		return
	end
	local old = root:WaitForChild("LightGarden", 30)
	if not old or not root.Parent then
		return
	end
	task.wait(0.45)
	if not root.Parent then
		return
	end
	-- Some hosts lack the runtime mesh API entirely. Keep their world intact.
	local okMethod, create = pcall(function()
		return game:GetService("AssetService").CreateEditableMesh
	end)
	if not okMethod or type(create) ~= "function" then
		root:SetAttribute("SceneryMode", "server")
		return
	end
	local ok, reason = pcall(World.render, root)
	if root.Parent then
		root:SetAttribute("SceneryMode", if ok and root:FindFirstChild("Cloister") then "sculpted" else "server")
	end
	if not ok then
		warn("V2 scenery fallback", reason)
	end
end
function World.start()
	World.sun()
	workspace.ChildAdded:Connect(function(child)
		task.spawn(renderSafely, child)
	end)
	for _, child in workspace:GetChildren() do
		if child.Name == "Lobby" or child.Name == "Castle" then
			task.spawn(renderSafely, child)
		end
	end
end
return World
