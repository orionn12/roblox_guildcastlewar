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
	return if Layout.isConsole() then 32 else 4
end
function Layout.mapPosition(): UDim2
	return if Layout.isConsole() then UDim2.new(0.95, 0, 0, Layout.mapTop()) else UDim2.new(1, -10, 0, Layout.mapTop())
end
local function narrow(): boolean
	return require(script.Parent.Ui).viewportSize(workspace.CurrentCamera).X < 700
end
function Layout.statusWidth(): number
	return if narrow() then 150 else 236
end
function Layout.statusPosition(): UDim2
	local map = Layout.mapPosition()
	return UDim2.new(map.X.Scale, map.X.Offset - mapWidth - 4, if Layout.isConsole() then 0 else 0.5, if Layout.isConsole() then 32 else 0)
end
function Layout.helpPosition(): UDim2
	local status = Layout.statusPosition()
	return UDim2.new(status.X.Scale, status.X.Offset - Layout.statusWidth() - 3, status.Y.Scale, status.Y.Offset)
end
function Layout.helpSize(): UDim2
	local side = if Layout.isConsole() then 44 elseif narrow() then 28 else 32
	return UDim2.fromOffset(side, side)
end
function Layout.settingsPosition(): UDim2
	local help = Layout.helpPosition()
	return UDim2.new(help.X.Scale, help.X.Offset - Layout.helpSize().X.Offset - 3, help.Y.Scale, help.Y.Offset)
end
function Layout.invitePosition(): UDim2
	local battle = not workspace:FindFirstChild("Lobby") or game:GetService("Players").LocalPlayer:GetAttribute("StudioBattle")
	if battle then
		local map = Layout.mapPosition()
		return UDim2.new(map.X.Scale, map.X.Offset - mapWidth - 8, map.Y.Scale, map.Y.Offset + (if Layout.isConsole() then 56 else 48))
	end
	return if Layout.isConsole() then UDim2.new(0.95, 0, 0, 88) else UDim2.new(1, -10, 0, 8)
end
return Layout
