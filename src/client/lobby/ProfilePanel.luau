--!strict
-- 個人の戦績。会社決定によりレベル・実績・称号・装備図鑑は表示しない。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))

local State = require(script.Parent.State)

local ProfilePanel = {}

local T = Ui.Theme
local L = Locale.t

function ProfilePanel.open(screen: ScreenGui)
	local conn: RBXScriptConnection? = nil
	local _, body = Ui.panel(screen, L("profile.title"), function()
		if conn then
			conn:Disconnect()
		end
	end)
	local list = Ui.scroll(body)
	Ui.list(list, 6)

	local function renderMain()
		Ui.clear(list)
		local p = State.getProfile()
		if p.lastResult then
			Ui.button(list, L("result.reopen"), function()
				require(game:GetService("ReplicatedStorage").ClientCommon.MatchResultPanel).open(screen, p.lastResult)
			end, { Name = "PreviousMatchResult", LayoutOrder = 1 })
		end
		local s = p.stats or {}
		local matches = s.matches or 0
		local wins = s.wins or 0
		local winRate = if matches > 0 then math.floor(wins / matches * 100) else 0

		local statsGrid = Ui.frame(list, {
			Name = "StatsGrid",
			Size = UDim2.new(1, -8, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			LayoutOrder = 4,
		})
		local gridLayout = Instance.new("UIGridLayout")
		gridLayout.CellSize = UDim2.new(0.32, -4, 0, if Ui.isGamepad() then 80 else 58)
		gridLayout.CellPadding = UDim2.fromOffset(4, 4)
		gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
		gridLayout.Parent = statsGrid

		local statCards = {
			{ icon = "⚔️", num = tostring(matches), label = L("profile.statMatches"), color = T.text },
			{ icon = "🏆", num = tostring(wins), label = L("profile.statWinRate", { pct = winRate }), color = T.accent },
			{ icon = "💥", num = tostring(s.kills or 0), label = L("profile.statKills"), color = T.text },
			{ icon = "✚", num = tostring(s.assists or 0), label = L("profile.statAssists"), color = T.good },
			{ icon = "🏰", num = tostring(s.captures or 0), label = L("profile.statCaptures"), color = T.accent },
		}

		for idx, sc in statCards do
			local card = Ui.frame(statsGrid, {
				BackgroundColor3 = T.panel,
				LayoutOrder = idx,
			})
			Ui.corner(card, 6)
			Ui.stroke(card, T.panel2, 1)
			Ui.text(card, `{sc.icon} {sc.num}`, {
				Position = UDim2.new(0, 6, 0, 4),
				Size = UDim2.new(1, -12, 0, if Ui.isGamepad() then 34 else 24),
				Font = T.bold,
				TextSize = 16,
				TextColor3 = sc.color,
			})
			Ui.text(card, sc.label, {
				Position = UDim2.new(0, 6, 0, if Ui.isGamepad() then 42 else 30),
				Size = UDim2.new(1, -12, 0, if Ui.isGamepad() then 30 else 20),
				TextSize = 11,
				TextColor3 = T.subtext,
			})
		end
	end
	local refresh = Ui.refresher(list, function()
		local p = State.getProfile()
		return Ui.signature(p.stats)
	end, renderMain)
	refresh()
	conn = State.Changed:Connect(function(what)
		if what == "profile" then
			refresh()
		end
	end)
end

return ProfilePanel
