--!strict
-- Use the same full-screen safe area for console status, help, invite and map.
local Layout = {}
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
function Layout.invitePosition(): UDim2
	return if Layout.isConsole() then UDim2.new(0.95, 0, 0, 88) else UDim2.new(1, -10, 0, 8)
end
return Layout
