--!strict
local Shared = game:GetService("ReplicatedStorage").Shared
local Locale = require(Shared.Locale)
local Ui = require(script.Parent.Ui)
local Panel = {}
function Panel.open(screen: ScreenGui, r: { [string]: any }, closed: (() -> ())?)
	local _, body = Ui.panel(screen, Locale.t(if r.draw then "result.draw" elseif r.won then "result.win" else "result.lose"), closed)
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	local function line(text: string, color: Color3?)
		Ui.text(
			list,
			text,
			{ TextSize = 20, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, -12, 0, 32), TextColor3 = color or Ui.Theme.text }
		)
	end
	line(Locale.t("result.owner", { name = r.winnerName or "—" }))
	line(Locale.t("result.money", { amount = r.money or 0 }), Ui.Theme.good)
	line(
		Locale.t(
			"result.personal",
			{ score = r.contribution or 0, rank = r.rank or "—", kills = r.kills or 0, assists = r.assists or 0, damage = r.damage or 0 }
		)
	)
	line(Locale.t("result.statKDA", { kills = r.kills or 0, deaths = r.deaths or 0, assists = r.assists or 0 }))
	line(Locale.t("result.statDamages", { damage = r.damage or 0, taken = r.damageTaken or 0, symbol = r.symbolDamage or 0 }))
	line(Locale.t("result.statSupport", { support = r.support or 0 }))
	for _, money in r.moneyLines or {} do
		line(Locale.t("result.moneyLine", { label = Locale.t(money.key), amount = money.amount }), Ui.Theme.subtext)
	end
	for i, guild in r.ranking or {} do
		line(Locale.t("result.rank", { rank = i, name = guild.name, points = guild.points }))
	end
	for _, member in r.board or {} do
		line(
			tostring(member.name or "")
				.. "   "
				.. Locale.t("result.statKDA", { kills = member.kills or 0, deaths = member.deaths or 0, assists = member.assists or 0 })
		)
	end
end
return Panel
