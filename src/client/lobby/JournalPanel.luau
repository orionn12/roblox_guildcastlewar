--!strict
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage").ClientCommon.Ui)
local State = require(script.Parent.State)
local Journal = {}
function Journal.open(screen: ScreenGui, kind: string)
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
			Ui.text(list, Locale.t("board.dailyBonusTitle"), { Font = Ui.Theme.bold, TextColor3 = Ui.Theme.accent })
			Ui.text(
				list,
				Locale.t(if profile.dailyBattleAvailable ~= false then "board.dailyBattleAvailable" else "board.dailyBattleClaimed"),
				{ TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y }
			)
			Ui.text(list, Locale.t("board.plusBonus"), { Name = "PlusBonusNote", TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y })
			local ok, tenFoot = pcall(function()
				return game:GetService("GuiService"):IsTenFootInterface()
			end)
			if profile.hasRobloxPlus then
				Ui.text(list, Locale.t("board.plusSubscribed"))
			elseif ok and not tenFoot and not game:GetService("UserInputService").VREnabled then
				Ui.button(list, Locale.t("board.plusJoin"), function()
					local success = pcall(function()
						(game:GetService("MarketplaceService") :: any):PromptRobloxSubscriptionPurchase(game:GetService("Players").LocalPlayer)
					end)
					if not success then
						Ui.toast("board.plusUnavailable", "info")
					end
				end, { Name = "RobloxPlusJoin" })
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
