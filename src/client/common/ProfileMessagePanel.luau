--!strict
-- メニューの設定から開く自分の公開メッセージ。表示には保存済み/フィルター済みの本文だけ使う。
local Shared = game:GetService("ReplicatedStorage").Shared
local Ui = require(script.Parent.Ui)
local Locale = require(Shared.Locale)
local Net = require(Shared.Net)
local Panel = {}
function Panel.open(screen: ScreenGui)
	local _, body = Ui.panel(screen, Locale.t("profile.messageTitle"))
	local list = Ui.scroll(body)
	Ui.list(list, 10)
	Ui.text(list, Locale.t("profile.messageHint"), { Size = UDim2.new(1, 0, 0, 60), LayoutOrder = 1, TextSize = 14 })
	local box = Instance.new("TextBox")
	box.Name, box.Size, box.LayoutOrder = "ProfileMessageInput", UDim2.new(1, 0, 0, 60), 2
	box.BackgroundColor3, box.TextColor3, box.Font, box.TextSize = Ui.Theme.panel2, Ui.Theme.text, Ui.Theme.font, 16
	box.ClearTextOnFocus, box.TextWrapped, box.MultiLine = false, true, false
	box.Text = game:GetService("Players").LocalPlayer:GetAttribute("ProfileMessage") or ""
	box.Parent = list
	Ui.corner(box, 8)
	Ui.padding(box, 8)
	local status = Ui.text(list, "", { Name = "ProfileMessageStatus", LayoutOrder = 4, Size = UDim2.new(1, 0, 0, 50), TextSize = 14 })
	local busy = false
	Ui.button(list, Locale.t("profile.messageSave"), function()
		if busy then
			return
		end
		busy = true
		local ok, result = pcall(function()
			return Net.func("PlayerMessage"):InvokeServer("set", box.Text)
		end)
		busy = false
		if not status.Parent then
			return
		end
		if ok and type(result) == "table" then
			status.Text = Locale.t(result.key or "common.error")
			if result.ok then
				box.Text = result.text or ""
			end
		else
			status.Text = Locale.t("common.network")
		end
	end, { Name = "ProfileMessageSave", LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = Ui.Theme.accent2 })
end
return Panel
