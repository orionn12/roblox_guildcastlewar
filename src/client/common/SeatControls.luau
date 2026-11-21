--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Input = game:GetService("UserInputService")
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
	local prompts = game:GetService("ProximityPromptService")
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
	local function disableJump(character: Model)
		local h = character:WaitForChild("Humanoid", 10)
		if h and h:IsA("Humanoid") then
			h:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		end
	end
	player.CharacterAdded:Connect(disableJump)
	if player.Character then
		task.spawn(disableJump, player.Character)
	end
	local controls: any = nil
	task.spawn(function()
		local scripts = player:FindFirstChild("PlayerScripts")
		local module = if scripts then scripts:FindFirstChild("PlayerModule") else nil
		if module and module:IsA("ModuleScript") then
			local ok, controller = pcall(function()
				return (require(module) :: any):GetControls()
			end)
			if ok then
				controls = controller
			end
		end
	end)
	local move = Vector3.zero
	Input.InputChanged:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			move = input.Position
		end
	end)
	local lastStand = -math.huge
	local last = ""
	local promptPressBlocked = false
	local function updatePrompts()
		prompts.Enabled = not promptPressBlocked and not seated() and not Ui.inputBlocked() and Input:GetFocusedTextBox() == nil
	end
	CAS:BindActionAtPriority("GuildPromptGuard", function(_, state)
		-- Aの決定と同じ押下で入口まで反応させない。GUIの決定自体には通す。
		if state == Enum.UserInputState.Begin then
			promptPressBlocked = not prompts.Enabled or seated() or Ui.inputBlocked() or Input:GetFocusedTextBox() ~= nil
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			-- 確定で窓が閉じても、同じAを離した時の入口発火まで防ぐ。
			task.defer(function()
				promptPressBlocked = false
			end)
		end
		updatePrompts()
		return Enum.ContextActionResult.Pass
	end, false, Enum.ContextActionPriority.High.Value + 35, Enum.KeyCode.ButtonA)
	RunService.Heartbeat:Connect(function()
		updatePrompts()
		local h = if player.Character then player.Character:FindFirstChildOfClass("Humanoid") else nil
		local moving = (h and h.MoveDirection.Magnitude > 0.05) or (controls and controls:GetMoveVector().Magnitude > 0.05)
		if seated() and not Ui.inputBlocked() and (moving or move.Magnitude > 0.15) and os.clock() - lastStand > 0.5 then
			lastStand = os.clock()
			stand()
		end
		button.Visible = seated() and not Ui.inputBlocked()
		local touchGui = Ui.playerGui():FindFirstChild("TouchGui")
		local jump = if touchGui then touchGui:FindFirstChild("JumpButton", true) :: GuiObject? else nil
		if jump then
			jump.Visible = false
		end
		local key = if InputMode.get() == "gamepad" then "seat.pad" elseif InputMode.get() == "touch" then "seat.stand" else "seat.keyboard"
		local label = require(script.Parent.PadHints).text(key)
		if label ~= last then
			last = label
			button.Text = label
		end
		require(script.Parent.PadHints).render(button, key, if InputMode.get() == "gamepad" then { Enum.KeyCode.ButtonA } else nil)
	end)
	Input.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if
			table.find(
				{ Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Up, Enum.KeyCode.Down, Enum.KeyCode.Left, Enum.KeyCode.Right },
				input.KeyCode
			)
		then
			stand()
		end
	end)
	CAS:BindActionAtPriority("GuildNoJump", function()
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 40, Enum.PlayerActions.CharacterJump)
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
