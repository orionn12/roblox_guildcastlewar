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
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS メッセージ2区分の送信・管理者の分類表示・旧記録互換")
