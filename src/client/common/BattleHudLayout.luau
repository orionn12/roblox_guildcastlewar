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
-- 12/4ユーザー（#466）：ゲーム機でも地図と時間を上に戻す（前は標準の体力のバーを避けて32下げていた。体力のバーは消した）
function Layout.mapTop(): number
	return 4
end
-- 11/18ユーザー指示：地図は上の帯（城主と残り時間）と同じ高さから始める。
-- PCとスマホの地図は上の帯の画面（TopbarSafeInsets）に置き、帯の上端（中央-22）にそろえる。
function Layout.mapPosition(): UDim2
	return if Layout.isConsole() then UDim2.new(0.95, 0, 0, Layout.mapTop()) else UDim2.new(1, -10, 0.5, -22)
end
-- 地図の上端から画面の上端までのおよその距離（地図の高さの計算用）。
function Layout.mapScreenTop(): number
	return if Layout.isConsole() then 58 + Layout.mapTop() else 10
end
local function narrow(): boolean
	return require(script.Parent.Ui).viewportSize(workspace.CurrentCamera).X < 760
end
function Layout.statusWidth(): number
	return if narrow() then 150 else 236
end
function Layout.statusPosition(): UDim2
	local map = Layout.mapPosition()
	return UDim2.new(map.X.Scale, map.X.Offset - mapWidth - 4, if Layout.isConsole() then 0 else 0.5, if Layout.isConsole() then Layout.mapTop() else 0)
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
		if Layout.isConsole() then
			return UDim2.new(map.X.Scale, map.X.Offset - mapWidth - 8, map.Y.Scale, map.Y.Offset + 56)
		end
		-- 城主＋残り時間の帯のすぐ下（純正の帯の下端から4px）、地図の左。
		return UDim2.new(map.X.Scale, map.X.Offset - mapWidth - 8, 0, 4)
	end
	return if Layout.isConsole() then UDim2.new(0.95, 0, 0, 88) else UDim2.new(1, -10, 0, 8)
end
-- ロビーの招待は上のバーの右横（同じ高さ）。画面上の実位置が分かるときだけ、バーの中央の高さへ合わせる。
function Layout.lobbyInviteY(gui: ScreenGui): number?
	local ok, y = pcall(function(): number?
		local top = gui.Parent and gui.Parent:FindFirstChild("LobbyTopUi")
		local bar = top and top:FindFirstChild("StatusBar") :: Frame?
		if not bar or bar.AbsoluteSize.Y <= 0 then
			return nil
		end
		return bar.AbsolutePosition.Y + bar.AbsoluteSize.Y / 2 - gui.AbsolutePosition.Y
	end)
	return if ok and typeof(y) == "number" then y else nil
end
return Layout
