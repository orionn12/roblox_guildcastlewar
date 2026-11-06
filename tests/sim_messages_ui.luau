--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local net = rt.requireInstance(shared.Net)
net.setup()
local rows, sent = {}, {}
for i = 1, 52 do
	table.insert(rows, { kind = "bug", text = "feedback-" .. i, at = rt.baseTime })
end
table.insert(rows, { kind = "inquiry", text = "inquiry-only", at = rt.baseTime })
net.func("Operations").OnServerInvoke = function(_, action, payload)
	if action == "submit" then
		table.insert(sent, payload)
		return { ok = true }
	end
	return { ok = true, feedback = rows, profileIssues = {}, temporary = false }
end
local player = rt:addPlayer("MessageAdmin")
local ctx = rt:createClient(player)
local panel = rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.OperationsPanel)
local screen = roblox.Instance.new("ScreenGui")
screen.Parent = player:FindFirstChild("PlayerGui")
local function find(name)
	local item = screen:FindFirstChild(name, true)
	assert(item, "missing UI: " .. name)
	return item
end
local function hasText(text)
	for _, item in screen:GetDescendants() do
		if item:IsA("TextLabel") and item.Text:find(text, 1, true) then
			return true
		end
	end
	return false
end
panel.feedback(screen)
rt:click(find("MessageInquiry"))
find("OperationsInput").Text = "question"
rt:click(find("FeedbackSend"))
assert(sent[1].kind == "inquiry" and sent[1].text == "question", "inquiry tab submits the inquiry category")
panel.feedback(screen)
find("OperationsInput").Text = "suggestion"
rt:click(find("FeedbackSend"))
assert(sent[2].kind == "bug", "feedback tab keeps the legacy categories")
panel.inbox(screen)
assert(not find("InboxFeedback").Active and find("InboxInquiry").Active, "default inbox marks feedback tab as selected")
assert(hasText("feedback-1") and not hasText("inquiry-only"), "default inbox excludes inquiries")
rt:click(find("InboxInquiry"))
assert(find("InboxFeedback").Active and not find("InboxInquiry").Active, "inquiry inbox marks inquiry tab as selected")
assert(hasText("inquiry-only") and not hasText("feedback-1"), "inquiry inbox excludes old feedback")
rt:click(find("InboxFeedback"))
assert(not find("InboxFeedback").Active and find("InboxInquiry").Active, "switching categories restores feedback tab selection")
assert(hasText("feedback-1") and not hasText("inquiry-only"), "switching categories restores the first feedback page")

-- #362・8.6：本物の OperationsService / OperationsStore を通して、一般利用者が送った問い合わせ・意見を「別の管理者」の受信箱UIで読めることと、案内文に外部連絡先がないことを確認する
local locale = rt.requireInstance(shared.Locale)
for _, lang in { "ja", "en" } do
	local kickMsg = locale.t("kick.invalidProfile", nil, lang)
	assert(type(kickMsg) == "string" and #kickMsg > 0, "kick.invalidProfile exists for " .. lang)
	assert(not kickMsg:find("http", 1, true) and not kickMsg:find("@", 1, true), "kick.invalidProfile has no external contact URL/handle")
end

rt.requireInstance(rt.game.ServerScriptService.Common.OperationsService).start()

local sender = rt:addPlayer("SenderUser")
local senderCtx = rt:createClient(sender)
local senderPanel = rt:require(senderCtx, rt.game.ReplicatedStorage.ClientCommon.OperationsPanel)
local senderScreen = roblox.Instance.new("ScreenGui")
senderScreen.Parent = sender:FindFirstChild("PlayerGui")

senderPanel.feedback(senderScreen, true)
senderScreen:FindFirstChild("OperationsInput", true).Text = "real-inquiry-from-sender"
rt:click(senderScreen:FindFirstChild("FeedbackSend", true))
rt:run(11)
senderPanel.feedback(senderScreen, false)
senderScreen:FindFirstChild("OperationsInput", true).Text = "real-bug-from-sender"
rt:click(senderScreen:FindFirstChild("FeedbackSend", true))
rt:run(1)

for _, adminId in { 3898935579, 3844597244 } do
	local otherAdmin = rt:addPlayer("Admin_" .. adminId, function(p)
		p.UserId = adminId
	end)
	local adminCtx = rt:createClient(otherAdmin)
	local adminPanel = rt:require(adminCtx, rt.game.ReplicatedStorage.ClientCommon.OperationsPanel)
	local adminScreen = roblox.Instance.new("ScreenGui")
	adminScreen.Parent = otherAdmin:FindFirstChild("PlayerGui")
	local function adminHasText(t: string): boolean
		for _, item in adminScreen:GetDescendants() do
			if item:IsA("TextLabel") and item.Text:find(t, 1, true) then
				return true
			end
		end
		return false
	end
	rt:run(1)
	adminPanel.inbox(adminScreen)
	assert(
		adminHasText("real-bug-from-sender") and not adminHasText("real-inquiry-from-sender"),
		"別管理者のご意見タブに保存済みの意見が表示される"
	)
	rt:click(adminScreen:FindFirstChild("InboxInquiry", true))
	assert(
		adminHasText("real-inquiry-from-sender") and not adminHasText("real-bug-from-sender"),
		"別管理者の問い合わせタブに保存済みの問い合わせが表示される"
	)
end

assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS メッセージ2区分の送信・別管理者による保存済み受信一覧の確認・外部連絡先なし案内文・旧記録互換")
