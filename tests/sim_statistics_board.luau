--!strict
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local rep, common = rt.game.ReplicatedStorage, rt.game.ServerScriptService.Common
rt.requireInstance(rep.Shared.Net).setup()
rt.requireInstance(common.OperationsService).start()
local admin = rt:addPlayer("StatisticsAdmin", function(player)
	player.UserId = 9704392268
end)
local ctx = rt:createClient(admin)
local ui = rt:require(ctx, rep.ClientCommon.Ui)
local panel = rt:require(ctx, rep.ClientCommon.OperationsPanel)
local stats = rt.requireInstance(common.Statistics)
local keys = { "guard.defended", "guard.defeated", "symbol.capture.direct", "symbol.capture.erosion" }
local screen = ui.screen("StatisticsTest")
local function verify(values)
	panel.statistics(screen)
	local summary = screen:FindFirstChild("BattleStatisticsSummary", true)
	assert(summary and summary.LayoutOrder == -3, "戦場の4項目を日付ボタンより先に表示")
	assert(summary.UIGridLayout.CellSize.X.Scale == 0.5, "4項目は2列で比較できる")
	for i, key in keys do
		local row = summary:FindFirstChild("Statistic_" .. key)
		assert(row and row.LayoutOrder == i, "守備兵勝敗・直接・削りの表示順を固定")
		assert(row.Text:find("  :  " .. values[i], 1, true), "0件を含む実際の統計値を表示")
		local count = 0
		for _, item in screen:GetDescendants() do
			if item.Name == row.Name then
				count += 1
			end
		end
		assert(count == 1, "概要と一覧で同じ項目を二重表示しない")
	end
end
verify({ 0, 0, 0, 0 })
for i, key in keys do
	stats.add(key, i)
end
rt:run(1)
verify({ 1, 2, 3, 4 })
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 統計ボード：0件と実件数・4項目の先頭2列表示・順序・重複なし")
