--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
local shared = rt.game.ReplicatedStorage.Shared
local net = rt.requireInstance(shared.Net)
local locale = rt.requireInstance(shared.Locale)
net.setup()
local rows, sent, offsets = {}, {}, {}
for i = 1, 52 do
	table.insert(rows, { kind = "bug", text = "feedback-" .. i, at = rt.baseTime })
end
table.insert(rows, { kind = "inquiry", text = "inquiry-only", at = rt.baseTime })
net.func("Operations").OnServerInvoke = function(_, action, payload)
	if action == "submit" then
		table.insert(sent, payload)
		return { ok = true }
	end
	table.insert(offsets, payload)
	return {
		ok = true,
		feedback = rows,
		profileIssues = {},
		temporary = false,
		offset = if type(payload) == "number" then payload else 0,
		days = if payload == "all" then 40 else 7,
		all = payload == "all",
		from = "2026/11/01",
		to = "2026/11/07",
	}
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
-- 11/8 ユーザー決定（8.6）：メッセージは「意見・要望」の1つだけ。問い合わせの区分はなく、個別の返信をしないと書いてある
panel.feedback(screen)
assert(not screen:FindFirstChild("MessageInquiry", true) and not screen:FindFirstChild("MessageFeedback", true), "区分の切り替えはない")
assert(find("FeedbackNoReply").Text:find("個別の返信はしていません", 1, true), "個別の返信はしないと書いてある")
find("OperationsInput").Text = "suggestion"
rt:click(find("FeedbackSend"))
assert(sent[1].kind == "bug" and sent[1].text == "suggestion", "意見・要望の種類で送る")
for _ = 1, 3 do
	rt:click(find("FeedbackKind"))
end
assert(not find("FeedbackKind").Text:find("問い合わせ", 1, true), "種類の切り替えにも問い合わせはない")
panel.inbox(screen)
assert(not screen:FindFirstChild("InboxInquiry", true) and not screen:FindFirstChild("InboxFeedback", true), "受信箱にも区分のタブはない")
assert(hasText("feedback-1") and not hasText("feedback-51"), "1ページ目は50件まで")
local nextButton
for _, item in screen:GetDescendants() do
	if item:IsA("TextButton") and item.Text == locale.t("ops.next") then
		nextButton = item
	end
end
assert(nextButton, "2ページ目へのボタン")
assert(find("InboxRange").Text:find("2026/11/01", 1, true), "表示している7日の日付が出る")
assert(not screen:FindFirstChild("InboxNewer", true), "いちばん新しい7日には「新しい7日へ」は出ない")
rt:click(nextButton)
assert(
	hasText("feedback-52") and hasText("inquiry-only") and hasText("問い合わせ（旧）"),
	"以前の問い合わせも、旧の表示つきで同じ一覧に出る"
)

rt:click(find("InboxOlder"))
assert(offsets[#offsets] == 7, "さらに前の7日を読む")
rt:click(find("InboxOlder"))
assert(offsets[#offsets] == 14, "制限なくさかのぼれる")
rt:click(find("InboxNewer"))
assert(offsets[#offsets] == 7, "新しい7日へ戻れる")
rt:click(find("InboxAll"))
assert(offsets[#offsets] == "all", "すべての日を一度に読む")
assert(find("InboxRange").Text:find("40日分", 1, true) and not screen:FindFirstChild("InboxOlder", true), "すべての日の表示")
rt:click(find("InboxNewer"))
assert(offsets[#offsets] == 0, "すべての日から、いちばん新しい7日へ戻れる")

-- #362・8.6：本物の OperationsService / OperationsStore を通して、一般利用者が送った意見を「別の管理者」の受信箱UIで読めることと、案内文に外部連絡先がないことを確認する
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

senderPanel.feedback(senderScreen)
senderScreen:FindFirstChild("OperationsInput", true).Text = "real-bug-from-sender"
rt:click(senderScreen:FindFirstChild("FeedbackSend", true))
rt:run(1)
-- 古いクライアントが「問い合わせ」を送っても、サーバーは受け付けない
rt:run(11)
local legacy = rt:invokeServer("Operations", sender, "submit", { kind = "inquiry", text = "legacy-inquiry" })
assert(legacy and not legacy.ok, "問い合わせの区分はサーバーでも受け付けない")
-- 名前を引けない人（Robloxから情報が返らない）はUserIdだけを出す
local quiet = rt:addPlayer("QuietUser")
rt:run(11)
assert(rt:invokeServer("Operations", quiet, "submit", { kind = "other", text = "quiet-message" }).ok, "2人目も送れる")
-- 受信箱を開いたときだけ、UserIdから名前を引く（保存はしない。8.6）
local senderLookups = 0
rt.services.UserService = {
	GetUserInfosByUserIdsAsync = function(_, ids)
		local infos = {}
		for _, id in ids do
			if id == sender.UserId then
				senderLookups += 1
				table.insert(infos, { Id = id, Username = "SenderUser", DisplayName = "送信者さん" })
			end
		end
		return infos
	end,
}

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
	assert(adminHasText("real-bug-from-sender"), "別管理者の受信箱に保存済みの意見が表示される")
	assert(
		adminHasText("送った人：送信者さん（@SenderUser・UserId " .. sender.UserId .. "）"),
		"送った人の表示名・ユーザー名・UserIdが出る"
	)
	assert(adminHasText("送った人：UserId " .. quiet.UserId), "名前を引けない人はUserIdだけ")
	assert(not adminHasText("legacy-inquiry"), "受け付けなかった問い合わせは保存されない")
end

assert(senderLookups == 1, "引けた名前は覚えておき、2人目の管理者が開いても引き直さない")
rt.requireInstance(rt.game.ServerScriptService.Common.OperationsService).clearUserCache(sender.UserId)
local thirdAdmin = rt:addPlayer("Admin_9704392268", function(p)
	p.UserId = 9704392268
end)
local thirdCtx = rt:createClient(thirdAdmin)
local thirdPanel = rt:require(thirdCtx, rt.game.ReplicatedStorage.ClientCommon.OperationsPanel)
local thirdScreen = roblox.Instance.new("ScreenGui")
thirdScreen.Parent = thirdAdmin:FindFirstChild("PlayerGui")
thirdPanel.inbox(thirdScreen)
assert(senderLookups == 2, "clearUserCache 実行後は10分キャッシュが即時破棄され再取得される")
local saved = rt.requireInstance(rt.game.ServerScriptService.Common.OperationsStore).snapshot()
assert(saved.ok and #saved.feedback >= 2, "保存された意見を読める")
for _, row in saved.feedback do
	assert(row.senderName == nil and row.senderDisplayName == nil, "名前は保存しない（受信箱を開いたときだけ引く）")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print(
	"PASS メッセージは意見・要望の1区分（返信しない案内・問い合わせ拒否）・別管理者の受信一覧と送った人の名前（保存しない）・外部連絡先なし案内文・旧記録互換"
)
