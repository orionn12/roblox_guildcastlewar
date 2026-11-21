--!strict
-- 接続している機器ではなく、いま使っている入力を共有する。PC/スマホに接続したパッドも同じ扱い。
local UIS = game:GetService("UserInputService")
local InputMode = {}
local changed = Instance.new("BindableEvent")
InputMode.Changed = changed.Event
local mode = "keyboard"
local started = false

function InputMode.isPad(inputType: Enum.UserInputType): boolean
	return string.match(inputType.Name, "^Gamepad%d+$") ~= nil
end

local function set(value: string)
	if mode ~= value then
		mode = value
		changed:Fire(value)
	end
end

function InputMode.get(): string
	return mode
end

function InputMode.observe(input: InputObject)
	if InputMode.isPad(input.UserInputType) then
		-- ゼロに戻ったスティックや小さなドリフトで入力機器を奪わない。
		if (input.KeyCode == Enum.KeyCode.Thumbstick1 or input.KeyCode == Enum.KeyCode.Thumbstick2) and input.Position.Magnitude < 0.2 then
			return
		end
		set("gamepad")
	elseif input.UserInputType == Enum.UserInputType.Touch then
		set("touch")
	elseif
		input.UserInputType == Enum.UserInputType.Keyboard
		or input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.MouseButton2
	then
		set("keyboard")
	end
end

function InputMode.start()
	if started then
		return
	end
	started = true
	local function preferred(): boolean
		local ok, value = pcall(function()
			return UIS.PreferredInput
		end)
		if ok and value then
			set(if value == Enum.PreferredInput.Gamepad then "gamepad" elseif value == Enum.PreferredInput.Touch then "touch" else "keyboard")
			return true
		end
		return false
	end
	if not preferred() then
		set(if UIS.GamepadEnabled and not UIS.KeyboardEnabled then "gamepad" elseif UIS.TouchEnabled and not UIS.KeyboardEnabled then "touch" else "keyboard")
	end
	pcall(function()
		UIS:GetPropertyChangedSignal("PreferredInput"):Connect(preferred)
	end)
	UIS.InputBegan:Connect(InputMode.observe)
	UIS.InputChanged:Connect(InputMode.observe)
	pcall(function()
		UIS.GamepadConnected:Connect(function()
			task.defer(function()
				changed:Fire(mode)
			end)
		end)
		UIS.GamepadDisconnected:Connect(function()
			if #UIS:GetConnectedGamepads() == 0 then
				set(if UIS.TouchEnabled and not UIS.KeyboardEnabled then "touch" else "keyboard")
			end
		end)
	end)
end

function InputMode.icon(key: Enum.KeyCode): string
	local ok, value = pcall(function()
		return UIS:GetImageForKeyCode(key)
	end)
	return if ok then value else ""
end

function InputMode.keyString(key: Enum.KeyCode): string
	local ok, value = pcall(function()
		return UIS:GetStringForKeyCode(key)
	end)
	return if ok and typeof(value) == "string" and value ~= "" then value else key.Name
end

InputMode.start()
return InputMode
