--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CAS = game:GetService("ContextActionService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Locale = require(Shared.Locale)
local Ui = require(script.Parent.Ui)
local InputMode = require(script.Parent.InputMode)
local Controls = {}
local started = false

function Controls.start()
	if started then
		return
	end
	started = true
	local player = Players.LocalPlayer
	local function seated(): boolean
		local h = if player.Character then player.Character:FindFirstChildOfClass("Humanoid") else nil
		return h ~= nil and h.Health > 0 and h.Sit
	end
	local function stand()
		if seated() and not Ui.inputBlocked() then
			Net.event("StandUp"):FireServer()
		end
	end
	local screen = Ui.screen("SeatControls", 8)
	local button = Ui.button(screen, Locale.t("seat.stand"), stand, {
		Name = "StandUpButton",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -24, 0.6, 0),
		Size = UDim2.fromOffset(180, 60),
		Visible = false,
		Selectable = false,
	})
	local last = ""
	RunService.Heartbeat:Connect(function()
		button.Visible = seated() and not Ui.inputBlocked()
		local key = if InputMode.get() == "gamepad" then "seat.pad" elseif InputMode.get() == "touch" then "seat.stand" else "seat.keyboard"
		local label = Locale.t(key)
		if label ~= last then
			last = label
			button.Text = label
		end
	end)
	CAS:BindActionAtPriority("GuildStandUp", function(_, state, input)
		if not seated() or Ui.inputBlocked() then
			return Enum.ContextActionResult.Pass
		end
		InputMode.observe(input)
		if state == Enum.UserInputState.Begin then
			stand()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 30, Enum.KeyCode.ButtonA, Enum.KeyCode.Space)
end

return Controls
