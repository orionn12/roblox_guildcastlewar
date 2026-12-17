--!strict
-- ゲーム内の窓の選択範囲、復帰先、入力ロックを一か所で管理する。
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local CAS = game:GetService("ContextActionService")
local InputMode = require(script.Parent.InputMode)
local Navigation = {}
type Modal = { root: GuiObject, close: (() -> ())?, previous: GuiObject? }
local modals: { Modal } = {}
local browsing = false
local started = false

local function visible(object: Instance): boolean
	if not object.Parent then
		return false
	end
	local p: Instance? = object
	while p and not p:IsA("PlayerGui") do
		if p:IsA("GuiObject") and not p.Visible then
			return false
		end
		if p:IsA("ScreenGui") and not p.Enabled then
			return false
		end
		p = p.Parent
	end
	return p ~= nil
end

local function top(): Modal?
	for i = #modals, 1, -1 do
		local ok, parent = pcall(function()
			return modals[i].root.Parent
		end)
		if not ok or not parent then
			table.remove(modals, i)
		end
	end
	local best: Modal? = nil
	local bestOrder, bestZ = -math.huge, -math.huge
	for i = #modals, 1, -1 do
		local m = modals[i]
		if visible(m.root) then
			local screen = m.root:FindFirstAncestorWhichIsA("ScreenGui")
			local order = if screen then (screen :: ScreenGui).DisplayOrder else 0
			local z = m.root.ZIndex
			if order > bestOrder or (order == bestOrder and z > bestZ) then
				best, bestOrder, bestZ = m, order, z
			end
		end
	end
	return best
end

local function eligible(d: Instance): boolean
	local ok, result = pcall(function()
		return d:IsA("GuiObject") and d.Selectable and (d:IsA("GuiButton") or d:IsA("TextBox")) and visible(d)
	end)
	return ok and result
end

local function first(scope: Instance): GuiObject?
	local candidates: { GuiObject } = {}
	if eligible(scope) then
		table.insert(candidates, scope :: GuiObject)
	end
	for _, d in scope:GetDescendants() do
		if eligible(d) then
			table.insert(candidates, d :: GuiObject)
		end
	end
	table.sort(candidates, function(a, b)
		local function rank(o: GuiObject): number
			-- 確認の既定は「いいえ」。ロビーは掲示板から始める。
			if o.Name == "ConfirmNo" or o.Name == "Bar_board" then
				return -10000
			end
			if o.Name == "GachaReceive" then
				return -9000
			end
			if o.Name == "SortieButton" then
				return -9500
			end
			if o.Name == "PanelClose" or o.Name == "CloseResultBtn" then
				return 10000
			end
			return o.LayoutOrder
		end
		if rank(a) ~= rank(b) then
			return rank(a) < rank(b)
		end
		local function position(o: GuiObject): Vector2
			local ok, value = pcall(function()
				return o.AbsolutePosition
			end)
			return if ok then value else Vector2.zero
		end
		local pa, pb = position(a), position(b)
		if pa.Y ~= pb.Y then
			return pa.Y < pb.Y
		end
		return pa.X < pb.X
	end)
	return candidates[1]
end

local function recover()
	if InputMode.get() ~= "gamepad" then
		return
	end
	local m = top()
	if not m and not browsing then
		return
	end
	local selected = GuiService.SelectedObject
	if selected and eligible(selected) and (not m or selected:IsDescendantOf(m.root) or selected == m.root) then
		return
	end
	GuiService.SelectedObject = first(if m then m.root else Players.LocalPlayer:WaitForChild("PlayerGui"))
end

function Navigation.finishTextInput(box: TextBox)
	local selected = GuiService.SelectedObject
	if selected == nil or selected == box then
		browsing = false
		if selected == box then
			GuiService.SelectedObject = nil
		end
		recover()
	end
end

function Navigation.blocked(ignoreSelection: GuiObject?): boolean
	local selected = GuiService.SelectedObject
	return top() ~= nil
		or (browsing and (ignoreSelection == nil or selected ~= ignoreSelection))
		or (selected ~= nil and selected ~= ignoreSelection and eligible(selected))
		or UIS:GetFocusedTextBox() ~= nil
		or GuiService.MenuIsOpen == true
end

-- 復活などで選択窓が消えたら、その窓の選択だけを終了する。
function Navigation.releaseSelection(root: GuiObject)
	local ok, parent = pcall(function()
		return root.Parent
	end)
	if not ok or not parent then
		return
	end
	local selected = GuiService.SelectedObject
	if selected == nil or selected == root or selected:IsDescendantOf(root) then
		GuiService.SelectedObject = nil
		if top() == nil then
			browsing = false
		end
		recover()
	end
end

function Navigation.modal(root: GuiObject, close: (() -> ())?)
	local m: Modal = { root = root, close = close, previous = GuiService.SelectedObject }
	table.insert(modals, m)
	root.SelectionGroup = true
	root.SelectionBehaviorUp = Enum.SelectionBehavior.Stop
	root.SelectionBehaviorDown = Enum.SelectionBehavior.Stop
	root.SelectionBehaviorLeft = Enum.SelectionBehavior.Stop
	root.SelectionBehaviorRight = Enum.SelectionBehavior.Stop
	root.Destroying:Connect(function()
		local wasTop = top() == m
		local i = table.find(modals, m)
		if i then
			table.remove(modals, i)
		end
		if wasTop then
			-- 別入力へ切り替えて閲覧を終えた場合、背後の古い選択で移動をロックしない。
			-- 下の窓が残る場合は、その選択への復帰を維持する。
			GuiService.SelectedObject = if (browsing or top() ~= nil) and m.previous and eligible(m.previous) then m.previous else nil
			recover()
		end
	end)
	task.defer(recover)
end

function Navigation.start()
	if started then
		return
	end
	started = true
	GuiService.GuiNavigationEnabled = true
	GuiService.AutoSelectGuiEnabled = true
	CAS:BindActionAtPriority("GuildMenuNavigation", function(_, state, input)
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Sink
		end
		InputMode.observe(input)
		if UIS:GetFocusedTextBox() or GuiService.MenuIsOpen then
			return Enum.ContextActionResult.Pass
		end
		local m = top()
		if input.KeyCode == Enum.KeyCode.ButtonB then
			if m then
				if m.close then
					m.close()
				end
			elseif browsing then
				browsing = false
				GuiService.SelectedObject = nil
			else
				return Enum.ContextActionResult.Pass
			end
		else
			if not m then
				browsing = not browsing
			end
			if browsing or m then
				recover()
			else
				GuiService.SelectedObject = nil
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 20, Enum.KeyCode.ButtonY, Enum.KeyCode.ButtonB)
	-- 窓を開いた直後の最初の方向ボタン（2026-10-20 会社の報告：最初は左しか効かず、一度押せば下でも動ける）。
	-- 何も選ばれていない、または窓の外が選ばれているときは、どの方向でも窓の最初の項目を選ぶ
	CAS:BindActionAtPriority("GuildMenuFirstDirection", function(_, state, input)
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		local m = top()
		if not m and not browsing then
			return Enum.ContextActionResult.Pass
		end
		local selected = GuiService.SelectedObject
		if selected and eligible(selected) and (not m or selected:IsDescendantOf(m.root) or selected == m.root) then
			return Enum.ContextActionResult.Pass
		end
		InputMode.observe(input)
		GuiService.SelectedObject = first(if m then m.root else Players.LocalPlayer:WaitForChild("PlayerGui"))
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 19, Enum.KeyCode.DPadUp, Enum.KeyCode.DPadDown, Enum.KeyCode.DPadLeft, Enum.KeyCode.DPadRight)
	InputMode.Changed:Connect(function(mode)
		if mode ~= "gamepad" then
			browsing = false
			GuiService.SelectedObject = nil
		else
			recover()
		end
	end)
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed >= 0.12 then
			elapsed = 0
			recover()
		end
	end)
end

return Navigation
