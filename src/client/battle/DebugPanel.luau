--!strict
-- Studioの練習操作。公開サーバーではUIもRemoteも作らない。
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Common = game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon")
local Net = require(Shared.Net)
local Locale = require(Shared.Locale)
local Jobs = require(Shared.Data.Jobs)
local Config = require(Shared.Config)
local Ui = require(Common.Ui)
local DebugPanel = {}
function DebugPanel.start()
	if
		not RunService:IsStudio()
		and (workspace:GetAttribute("PrivateDebugOwner") == nil or not table.find(Config.AdminUserIds, game:GetService("Players").LocalPlayer.UserId))
	then
		return
	end
	local screen = Ui.screen("StudioDebugUi", 25)
	local function open()
		Ui.closePanels(screen)
		local _, body = Ui.panel(screen, Locale.t("debug.panelTitle"))
		local list = Ui.scroll(body)
		Ui.list(list, 8)
		local status = Ui.text(list, "", { Name = "DebugStatus", Size = UDim2.new(1, 0, 0, 44), TextWrapped = true })
		local function request(action: string, value: any)
			local ok, result = pcall(function()
				return Net.func("StudioDebug"):InvokeServer(action, value)
			end)
			if not status.Parent then
				return
			end
			status.Text = Locale.t(if ok and result then "debug.applied" else "debug.failed")
		end
		Ui.button(list, Locale.t("debug.returnLobby"), function()
			request("lobby", nil)
		end, { Name = "DebugReturnLobby" })
		for _, n in { 0, 3, 12, 25 } do
			Ui.button(list, Locale.t("debug.panelBots", { n = n }), function()
				request("bots", n)
			end, { Name = "DebugBots" .. n })
		end
		for _, seconds in { 30, 120, Config.Match.DurationSeconds } do
			Ui.button(list, Locale.t("debug.panelTime", { sec = seconds }), function()
				request("time", seconds)
			end, { Name = "DebugTime" .. seconds })
		end
		for _, hp in { 1, math.floor(Config.Symbol.MaxHp / 2), Config.Symbol.MaxHp } do
			Ui.button(list, Locale.t("debug.panelSymbol", { hp = hp }), function()
				request("symbol", hp)
			end, { Name = "DebugSymbol" .. hp })
		end
		for _, enabled in { true, false } do
			Ui.button(list, Locale.t(if enabled then "debug.invincibleOn" else "debug.invincibleOff"), function()
				request("invincible", enabled)
			end, { Name = if enabled then "DebugInvincibleOn" else "DebugInvincibleOff" })
		end
		Ui.button(list, Locale.t("debug.finish"), function()
			request("finish", nil)
		end, { Name = "DebugFinish" })
		-- 系統ごとの技を4つずつ装備して試す（技の演出・音の確認。#177）
		local Weapons = require(Shared.Data.Weapons)
		local systems: { [string]: { string } } = {}
		local order: { string } = {}
		for _, w in Weapons.list do
			local system = (w :: any).system
			if system then
				if not systems[system] then
					systems[system] = {}
					table.insert(order, system)
				end
				table.insert(systems[system], w.id)
			end
		end
		table.sort(order)
		for _, system in order do
			local ids = systems[system]
			table.sort(ids)
			for page = 0, math.ceil(#ids / 4) - 1 do
				local chunk = {}
				for i = page * 4 + 1, math.min(#ids, page * 4 + 4) do
					table.insert(chunk, ids[i])
				end
				local names = {}
				for _, id in chunk do
					table.insert(names, Locale.itemName(id))
				end
				Ui.button(list, Locale.t("debug.trySkills", { names = table.concat(names, " / ") }), function()
					request("skills", chunk)
				end, { Name = `DebugSkills_{system}_{page}`, TextSize = 12 })
			end
		end
		for _, job in Jobs.list do
			Ui.button(list, Locale.jobName(job.id), function()
				request("job", job.id)
			end, { Name = "DebugJob_" .. job.id })
		end
	end
	Ui.button(
		screen,
		Locale.t("debug.panelTitle"),
		open,
		{ Name = "DebugPanelButton", Position = UDim2.new(0, 12, 1, -160), Size = UDim2.fromOffset(150, 40), TextSize = 14 }
	)
end
return DebugPanel
