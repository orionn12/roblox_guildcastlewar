--!strict
-- Use the same full-screen safe area for console status, help, invite and map.
local Layout = {}
local changed = Instance.new("BindableEvent")
Layout.Changed = changed.Event
local mapWidth = 150
function Layout.setMapWidth(width: number)
	if mapWidth ~= width then
		mapWidth = width
		changed:Fire()
	end
end
function Layout.isConsole(): boolean
	local ok, console = pcall(function()
		return game:GetService("GuiService"):IsTenFootInterface()
	end)
	return ok and console
end
function Layout.mapTop(): number
	return if Layout.isConsole() then 140 else 60
end
function Layout.mapPosition(): UDim2
	return if Layout.isConsole() then UDim2.new(0.95, 0, 0, Layout.mapTop()) else UDim2.new(1, -10, 0, Layout.mapTop())
end
function Layout.helpPosition(): UDim2
	return if Layout.isConsole() then UDim2.new(0.95, -248, 0, 32) else UDim2.new(1, -250, 0.5, 0)
end
function Layout.helpSize(): UDim2
	return UDim2.fromOffset(if Layout.isConsole() then 44 else 32, if Layout.isConsole() then 44 else 32)
end
function Layout.settingsPosition(): UDim2
	local help = Layout.helpPosition()
	return UDim2.new(help.X.Scale, help.X.Offset - Layout.helpSize().X.Offset - 8, help.Y.Scale, help.Y.Offset)
end
function Layout.invitePosition(): UDim2
	local battle = not workspace:FindFirstChild("Lobby") or game:GetService("Players").LocalPlayer:GetAttribute("StudioBattle")
	if battle then
		local map = Layout.mapPosition()
		return UDim2.new(map.X.Scale, map.X.Offset - mapWidth - 8, map.Y.Scale, map.Y.Offset)
	end
	return if Layout.isConsole() then UDim2.new(0.95, 0, 0, 88) else UDim2.new(1, -10, 0, 8)
end
return Layout
