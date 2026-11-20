--!strict
local Shared = game:GetService("ReplicatedStorage").Shared
local Locale = require(Shared.Locale)
local Ui = require(script.Parent.Ui)
local Panel = {}
local function titleOf(r: { [string]: any }): string
	return Locale.t(if r.draw then "result.draw" elseif r.won then "result.win" else "result.lose")
end
function Panel.open(screen: ScreenGui, r: { [string]: any }, closed: (() -> ())?)
	local window, body = Ui.panel(screen, titleOf(r), closed)
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	local function line(text: string, color: Color3?)
		Ui.text(
			list,
			text,
			{ TextSize = 20, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, -12, 0, 32), TextColor3 = color or Ui.Theme.text }
		)
	end
	local function render()
		-- 臨時ギルドは保存名が「A」なので、戦場の画面と同じく「臨時ギルドA」と出す
		local ownerName = r.winnerName
		for _, guild in r.ranking or {} do
			if ownerName and guild.name == r.winnerName then
				ownerName = Locale.flagName(ownerName, guild.temporary, nil, guild.id)
				break
			end
		end
		line(Locale.t("result.owner", { name = ownerName or "—" }))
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
			line(
				Locale.t("result.rank", { rank = i, name = Locale.flagName(tostring(guild.name or ""), guild.temporary, nil, guild.id), points = guild.points })
			)
		end
		for _, member in r.board or {} do
			line(
				tostring(member.name or "")
					.. "   "
					.. Locale.t("result.statKDA", { kills = member.kills or 0, deaths = member.deaths or 0, assists = member.assists or 0 })
			)
		end
	end
	render()
	-- 11/20 A/B実機：試合後のロビーでは保存した言語が結果より遅れて届くことがあり、英語の人に日本語の結果が出た。
	-- 開いている間に言語が変わったら、見出しと中身をその言語で作り直す。
	local connection: RBXScriptConnection? = nil
	connection = require(script.Parent.ClientSettings).Changed:Connect(function()
		if not window.Parent then
			if connection then
				connection:Disconnect()
			end
			return
		end
		local title = window:FindFirstChild("PanelTitle", true) :: TextLabel?
		if title then
			title.Text = titleOf(r)
		end
		Ui.clear(list)
		render()
	end)
end
return Panel
