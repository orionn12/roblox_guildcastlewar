--!strict
local Players = game:GetService("Players")
local Chat = game:GetService("TextChatService")
local Input = game:GetService("UserInputService")
local CAS = game:GetService("ContextActionService")
local StarterGui = game:GetService("StarterGui")
local Shared = game:GetService("ReplicatedStorage").Shared
local Locale = require(Shared.Locale)
local Config = require(Shared.Config)
local Ui = require(script.Parent.Ui)
local Controls = require(script.Parent.Controls)
local Destination = require(script.Parent.ChatDestination)
local Composer = {}
function Composer.start(gui: ScreenGui)
	local row = Ui.frame(gui, { Name = "ChatComposer", AnchorPoint = Vector2.new(0.5, 1), BackgroundTransparency = 1 })
	local box = Instance.new("TextBox")
	box.Name, box.ClearTextOnFocus, box.MultiLine = "ChatInput", false, false
	box.Text, box.RichText, box.TextSize = "", false, 16
	box.BackgroundColor3, box.BackgroundTransparency = Ui.Theme.bg, 0.18
	box.TextColor3, box.PlaceholderColor3 = Ui.Theme.text, Ui.Theme.subtext
	box.TextXAlignment, box.Font = Enum.TextXAlignment.Left, Ui.Theme.font
	box.Size, box.Parent = UDim2.new(1, -100, 1, 0), row
	Ui.corner(box, 8)
	Ui.padding(box, 6)
	-- 11/18ユーザー指示：文字の始まりを枠より少し右へ寄せる。
	local inset = box:FindFirstChildOfClass("UIPadding")
	if inset then
		inset.PaddingLeft = UDim.new(0, 14)
	end
	local target = Ui.button(row, "", Destination.cycle, {
		Name = "ChatTarget",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -50, 0, 0),
		Size = UDim2.fromOffset(44, 44),
		TextSize = 13,
		TextWrapped = true,
	})
	local border = Ui.stroke(target, Color3.new(1, 1, 1), 1)
	require(script.Parent.QuickChat).start(row)
	local allowed = false
	task.spawn(function()
		local ok, can = pcall(function()
			return Chat:CanUserChatAsync(Players.LocalPlayer.UserId)
		end)
		allowed = ok and can == true
	end)
	local sending = false
	local submitted = false
	box.Focused:Connect(function()
		submitted = false
	end)
	local function send()
		if not allowed or sending or submitted or not box.Text:match("%S") then
			return
		end
		local channel = Destination.target()
		if not channel then
			Ui.toast("common.network", "error")
			return
		end
		local text = box.Text
		submitted = true
		sending = true
		task.spawn(function()
			local ok, message = pcall(function()
				return channel:SendAsync(text)
			end)
			sending = false
			if ok and (not message or message.Status == Enum.TextChatMessageStatus.Success or message.Status == Enum.TextChatMessageStatus.Sending) then
				if box.Text == text then
					box.Text = ""
				end
			else
				Ui.toast("common.network", "error")
			end
		end)
	end
	local function finishEditing()
		if box:IsFocused() then
			box:ReleaseFocus(false)
		end
		require(script.Parent.GamepadNavigation).finishTextInput(box)
		task.defer(function()
			if not box:IsFocused() then
				require(script.Parent.GamepadNavigation).finishTextInput(box)
			end
		end)
	end
	box.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			send()
		end
		finishEditing()
	end)
	-- 画面キーボードの確定は、FocusLostのEnter判定と別に届く端末がある。
	box.ReturnPressedFromOnScreenKeyboard:Connect(function()
		send()
		finishEditing()
	end)
	local hint = Ui.text(row, "", {
		Name = "ChatGamepadHint",
		Position = UDim2.fromOffset(0, -38),
		Size = UDim2.new(1, -100, 0, 36),
		TextSize = 18,
		Active = false,
		Selectable = false,
		TextWrapped = false,
	})
	CAS:BindActionAtPriority("GuildChatCompose", function(_, state)
		-- Xは入力だけ。確定イベントで送信し、取消で残った文も次のXで編集できる。
		if not allowed or not row.Visible or Ui.inputBlocked(box) or Input:GetFocusedTextBox() then
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin then
			box:CaptureFocus()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 25, Enum.KeyCode.ButtonX)
	Input.InputBegan:Connect(function(input, processed)
		-- PC＋パッドでは画面キーボードが開かず、BだけではFocusLostが来ない。
		-- 入力中はprocessedでも受け取り、自分の欄だけを取り消す（本文は保持）。
		if input.KeyCode == Enum.KeyCode.ButtonB and box:IsFocused() then
			finishEditing()
			return
		end
		if processed or not allowed or not row.Visible or Ui.inputBlocked() or Input:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.Return then
			box:CaptureFocus()
		end
	end)
	task.spawn(function()
		while row.Parent do
			local size = Ui.viewportSize(workspace.CurrentCamera)
			local tuning = Config.Presentation.ChatRow
			-- 左下の操作の説明と重ならないよう、説明の右から始める（11/18ユーザー指示：欄を小さく）。
			local left = if Ui.isTouch() then math.min(120, size.X * 0.22) else 24
			local guide = Ui.playerGui():FindFirstChild("ControllerMenuHint", true) :: TextLabel?
			if guide and guide.Visible and guide.AnchorPoint.Y == 1 then
				left = math.max(left, guide.Position.X.Offset + guide.Size.X.Offset + 8)
			end
			local right = math.max(Controls.touchClusterWidth() + 12, if Ui.isTouch() then 174 else 250)
			local facilities = Ui.playerGui():FindFirstChild("LobbyBar", true) :: Frame?
			if facilities and facilities.Visible and not Players.LocalPlayer:GetAttribute("StudioBattle") then
				right = math.max(right, facilities.Size.X.Offset + 24)
			end
			local width = math.min(tuning.MaxWidth, size.X - left - right)
			local height = if Ui.isGamepad() then 48 elseif Ui.isTouch() then 38 else 40
			row.Position = UDim2.new(0, left + (size.X - left - right) / 2, 1, -12)
			row.Size = UDim2.fromOffset(math.max(144, width), height)
			local channel = Destination.target()
			local kind = Destination.kind(channel)
			target.Text = if kind then Locale.t("chat.channel." .. kind) else (if channel then channel.Name else "…")
			local color = if kind == "public" or kind == nil then Color3.new(1, 1, 1) else Color3.fromRGB(110, 240, 135)
			target.TextColor3, border.Color = color, color
			-- 11/18ユーザー指示：入力欄は案内の文字を出さず空白のままにする。
			require(script.Parent.PadHints).render(hint, "chat.padComposeSend", { Enum.KeyCode.ButtonX })
			hint.Visible = allowed and Ui.isGamepad()
			box.PlaceholderText = ""
			box.Visible = allowed
			box.TextSize = if Ui.isGamepad() then 22 elseif Ui.isTouch() then 14 else 18
			box.Size = UDim2.new(1, -100, 1, 0)
			target.Size = UDim2.fromOffset(44, height)
			local ok, active = pcall(function()
				return StarterGui:GetCore("ChatActive")
			end)
			row.Visible = not (ok and active == true)
			if not allowed then
				row.Size = UDim2.fromOffset(94, height)
			end
			task.wait(0.2)
		end
	end)
end
return Composer
