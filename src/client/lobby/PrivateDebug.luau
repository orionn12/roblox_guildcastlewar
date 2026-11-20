--!strict
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage").ClientCommon.Ui)
local Debug = {}
local AdminLayout = require(Shared.AdminLayout)

function Debug.start()
	local player = Players.LocalPlayer
	local entrance: Part? = nil
	local debugScreen: ScreenGui? = nil
	local accountStand: Part? = nil
	local function refresh()
		if entrance or player:GetAttribute("PrivateDebugAccess") ~= true or player:GetAttribute("StudioBattle") then
			return
		end
		local portal = Instance.new("Part")
		portal.Name = "PrivateDebugEntrance"
		portal.Anchored, portal.CanCollide, portal.CanQuery, portal.CanTouch = true, false, false, false
		portal.Size, portal.CFrame = Vector3.new(8, 10, 1), CFrame.new(AdminLayout.Portal)
		portal.Material, portal.Color, portal.Transparency = Enum.Material.Neon, Color3.fromRGB(183, 115, 255), 0.4
		portal.Parent = workspace
		entrance = portal
		local titleGui = Instance.new("BillboardGui")
		titleGui.Size, titleGui.StudsOffsetWorldSpace = UDim2.fromOffset(180, 36), Vector3.new(0, 8, 0)
		titleGui.AlwaysOnTop, titleGui.MaxDistance, titleGui.Parent = true, 75, portal
		local title = Instance.new("TextLabel")
		title.Size, title.BackgroundTransparency, title.TextSize = UDim2.fromScale(1, 1), 0.25, 19
		title.Text, title.TextColor3, title.Parent = Locale.t("debug.privateTitle"), Color3.fromRGB(225, 191, 255), titleGui
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText, prompt.ObjectText = Locale.t("debug.privateTitle"), Locale.t("debug.privateTitle")
		prompt.RequiresLineOfSight, prompt.MaxActivationDistance = false, 12
		prompt.KeyboardKeyCode, prompt.GamepadKeyCode = Enum.KeyCode.E, Enum.KeyCode.ButtonA
		prompt.Parent = portal
		prompt.PromptShown:Connect(function()
			titleGui.Enabled = false
		end)
		prompt.PromptHidden:Connect(function()
			titleGui.Enabled = true
		end)
		local screen = Ui.screen("PrivateDebugSetup", 25)
		debugScreen = screen
		if player.UserId == Config.TestAccountOwnerUserId then
			local stand = Instance.new("Part")
			stand.Name = "OwnerTestAccount"
			stand.Size, stand.CFrame = Vector3.new(5, 3, 3), CFrame.new(AdminLayout.Account)
			stand.Anchored, stand.CanCollide = true, false
			stand.Material, stand.Color = Enum.Material.Wood, Color3.fromRGB(90, 55, 40)
			stand.Parent = workspace
			accountStand = stand
			local labelGui = Instance.new("BillboardGui")
			labelGui.Size, labelGui.StudsOffsetWorldSpace = UDim2.fromOffset(240, 60), Vector3.new(0, 6.5, 0)
			labelGui.AlwaysOnTop, labelGui.MaxDistance, labelGui.Parent = true, 60, stand
			local label = Instance.new("TextLabel")
			label.Size, label.TextSize, label.BackgroundTransparency = UDim2.fromScale(1, 1), 24, 0.2
			label.Text, label.TextColor3, label.Parent = Locale.t("testAccount.title"), Color3.fromRGB(255, 220, 155), labelGui
			local accountPrompt = Instance.new("ProximityPrompt")
			accountPrompt.ActionText, accountPrompt.ObjectText = Locale.t("testAccount.open"), Locale.t("testAccount.object")
			accountPrompt.KeyboardKeyCode, accountPrompt.GamepadKeyCode = Enum.KeyCode.E, Enum.KeyCode.ButtonA
			accountPrompt.RequiresLineOfSight, accountPrompt.MaxActivationDistance = false, 10
			accountPrompt.Parent = stand
			accountPrompt.PromptShown:Connect(function()
				labelGui.Enabled = false
			end)
			accountPrompt.PromptHidden:Connect(function()
				labelGui.Enabled = true
			end)
			accountPrompt.Triggered:Connect(function()
				Ui.closePanels(screen)
				local _, body = Ui.panel(screen, Locale.t("testAccount.title"))
				local list = Ui.scroll(body)
				Ui.list(list, 10)
				Ui.text(list, Locale.t("testAccount.rejoin"), { Size = UDim2.new(1, 0, 0, 76) })
				local status = Ui.text(list, Locale.t("testAccount.keep"), { Size = UDim2.new(1, 0, 0, 128) })
				local pending: string? = nil
				local busy = false
				Ui.button(list, Locale.t("testAccount.reset"), function()
					if busy then
						return
					end
					pending = "reset"
					status.Text = Locale.t("testAccount.resetConfirm")
				end)
				Ui.button(list, Locale.t("testAccount.grant"), function()
					if busy then
						return
					end
					pending = "grant"
					status.Text = Locale.t("testAccount.grantConfirm")
				end)
				Ui.button(list, Locale.t("testAccount.execute"), function()
					if busy or not pending then
						return
					end
					busy = true
					local action = pending
					task.spawn(function()
						local ok, result, temporary = pcall(function()
							return Net.func("TestAccount"):InvokeServer(action, action .. ":self")
						end)
						status.Text = if ok and result
							then (if temporary then Locale.t("testAccount.temporary") else Locale.t("testAccount.saved"))
							else Locale.t("testAccount.failed")
						busy = false
						pending = nil
						if ok and result then
							Ui.closePanels(screen)
						end
					end)
				end)
				Ui.button(list, Locale.t("testAccount.cancel"), function()
					if not busy then
						Ui.closePanels(screen)
					end
				end)
			end)
		end
		prompt.Triggered:Connect(function()
			Ui.closePanels(screen)
			local _, body = Ui.panel(screen, Locale.t("debug.privateTitle"))
			local list = Ui.scroll(body)
			Ui.list(list, 8)
			local team, bots = "TEST_A", 3
			local teamButton: TextButton
			teamButton = Ui.button(list, Locale.t("debug.privateTeam", { team = "A" }), function()
				team = if team == "TEST_A" then "TEST_B" else "TEST_A"
				teamButton.Text = Locale.t("debug.privateTeam", { team = if team == "TEST_A" then "A" else "B" })
			end)
			local count = Ui.text(list, Locale.t("debug.privateBots", { n = bots }))
			for _, delta in { -1, 1 } do
				Ui.button(list, if delta < 0 then "−" else "+", function()
					bots = math.clamp(bots + delta, 0, 24)
					count.Text = Locale.t("debug.privateBots", { n = bots })
				end)
			end
			local status = Ui.text(list, "")
			Ui.button(list, Locale.t("debug.privateStart"), function()
				task.spawn(function()
					local ok, result = pcall(function()
						return Net.func("PrivateDebug"):InvokeServer(team, bots)
					end)
					status.Text = Locale.t(if ok and result then "debug.applied" else "debug.failed")
				end)
			end)
		end)
	end
	player:GetAttributeChangedSignal("PrivateDebugAccess"):Connect(refresh)
	player:GetAttributeChangedSignal("StudioBattle"):Connect(function()
		if accountStand then
			accountStand:Destroy()
			accountStand = nil
		end
		if entrance then
			entrance:Destroy()
			entrance = nil
		end
		if debugScreen then
			Ui.closePanels(debugScreen)
			debugScreen:Destroy()
			debugScreen = nil
		end
		refresh()
	end)
	refresh()
end

return Debug
