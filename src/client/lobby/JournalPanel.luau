--!strict
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage").ClientCommon.Ui)
local State = require(script.Parent.State)
local Journal = {}
function Journal.open(screen: ScreenGui, kind: string, focusPlus: boolean?)
	local connection: RBXScriptConnection? = nil
	local _, body = Ui.panel(screen, Locale.t("bar." .. kind), function()
		if connection then
			connection:Disconnect()
		end
	end)
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	local function render()
		Ui.clear(list)
		if kind == "quests" then
			local profile = State.getProfile()
			local ok, tenFoot = pcall(function()
				return game:GetService("GuiService"):IsTenFootInterface()
			end)
			if ok and not tenFoot and not game:GetService("UserInputService").VREnabled then
				Ui.text(
					list,
					Locale.t("board.plusBonus"),
					{ Name = "PlusBonusNote", Font = Ui.Theme.bold, LayoutOrder = 1000, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y }
				)
			end
			if profile.hasRobloxPlus then
				Ui.text(list, Locale.t("board.plusSubscribed"), { LayoutOrder = 1001 })
			elseif ok and not tenFoot and not game:GetService("UserInputService").VREnabled then
				Ui.button(list, Locale.t("board.plusJoin"), function()
					local success = pcall(function()
						(game:GetService("MarketplaceService") :: any):PromptRobloxSubscriptionPurchase(game:GetService("Players").LocalPlayer)
					end)
					if not success then
						Ui.toast("board.plusUnavailable", "info")
					end
				end, { Name = "RobloxPlusJoin", LayoutOrder = 1001 })
			end
			for _, quest in State.getProfile().quests or {} do
				Ui.text(
					list,
					Locale.t(quest.key)
						.. "  "
						.. quest.progress
						.. "/"
						.. quest.target
						.. "\n"
						.. Locale.t(if quest.completed then "quest.completed" else "quest.reward", { amount = quest.reward }),
					{
						Name = "Quest_" .. quest.id,
						Size = UDim2.new(1, -8, 0, 0),
						AutomaticSize = Enum.AutomaticSize.Y,
						TextSize = 18,
					}
				)
			end
			Ui.text(
				list,
				Locale.t("board.dailyFirstTitle")
					.. "\n"
					.. Locale.t(if profile.dailyBattleAvailable ~= false then "board.dailyFirstReady" else "board.dailyFirstClaimed"),
				{
					Name = "DailyFirstBattle",
					LayoutOrder = 2000,
					Size = UDim2.new(1, -8, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					TextSize = 18,
				}
			)
			if focusPlus then
				task.delay(0.1, function()
					if not list.Parent then
						return
					end
					local note = list:FindFirstChild("PlusBonusNote") :: TextLabel?
					if note then
						pcall(function()
							list.CanvasPosition = Vector2.new(0, math.max(0, note.AbsolutePosition.Y - list.AbsolutePosition.Y + list.CanvasPosition.Y))
						end)
					end
				end)
			end
		else
			for _, weekly in { false, true } do
				Ui.text(list, Locale.t(if weekly then "board.rankingWeekly" else "board.ranking"), { Font = Ui.Theme.bold })
				local records = (if weekly then State.getBoard().weeklyRanking else State.getBoard().ranking) or {}
				if #records == 0 then
					Ui.text(list, Locale.t("board.noRanking"))
				end
				for i, guild in records do
					Ui.text(list, tostring(i) .. ". " .. guild.name .. "  " .. tostring(guild.points or guild.score or 0))
				end
			end
		end
	end
	render()
	connection = State.Changed:Connect(render)
end
return Journal
