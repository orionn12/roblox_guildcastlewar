--!strict
-- 下書きは本人の設定だけに保存。他人へは必ず標準チャットを通して送信する。
local Shared = game.ReplicatedStorage.Shared
local Config = require(Shared.Config)
local Locale = require(Shared.Locale)
local Ui = require(script.Parent.Ui)
local ClientSettings = require(script.Parent.ClientSettings)
local Panel = {}
function Panel.open(screen: ScreenGui)
	local _, body = Ui.panel(screen, Locale.t("settings.quickPhrases"))
	local list = Ui.scroll(body)
	Ui.list(list, 8)
	Ui.text(list, Locale.t("settings.quickPhrasesHint"), { Size = UDim2.new(1, 0, 0, 64), LayoutOrder = 0, TextSize = 16 })
	local inputs: { TextBox } = {}
	local current = ClientSettings.get()
	for i, key in Config.Communication.QuickPhrases do
		local box = Instance.new("TextBox")
		box.Name = "QuickPhrase" .. i
		box.LayoutOrder, box.Size = i, UDim2.new(1, 0, 0, 48)
		box.BackgroundColor3, box.TextColor3 = Ui.Theme.panel2, Ui.Theme.text
		box.Font, box.TextSize = Ui.Theme.font, 18
		box.ClearTextOnFocus, box.MultiLine, box.TextWrapped = false, false, true
		box.Selectable, box.Active = true, true
		box.PlaceholderText = Locale.t("quick." .. key)
		box.Text = current.quickPhrases[i] or ""
		box.Parent = list
		Ui.corner(box, 8)
		Ui.padding(box, 8)
		inputs[i] = box
	end
	Ui.button(list, Locale.t("settings.quickPhrasesSave"), function()
		local copy = table.clone(ClientSettings.get())
		copy.quickPhrases = {}
		for i, box in inputs do
			copy.quickPhrases[i] = box.Text
		end
		ClientSettings.save(copy)
		for i, box in inputs do
			box.Text = ClientSettings.get().quickPhrases[i]
		end
		Ui.toast("settings.quickPhrasesSaved", "info")
	end, { Name = "SaveQuickPhrases", LayoutOrder = 9, Size = UDim2.new(1, 0, 0, 48) })
	Ui.button(list, Locale.t("settings.quickPhrasesReset"), function()
		for _, box in inputs do
			box.Text = ""
		end
	end, { Name = "ResetQuickPhrases", LayoutOrder = 10, Size = UDim2.new(1, 0, 0, 48) })
end
return Panel
