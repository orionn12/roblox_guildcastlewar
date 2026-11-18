--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new()
local restricted = require("@lune/process").args[1] == "restricted"
rt.chatAllowed = not restricted
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local p = rt:addPlayer("ChatReader")
local other = rt:addPlayer("OtherReader")
rt:run(1)
local rep = rt.game.ReplicatedStorage
local store = rt.requireInstance(rt.game.ServerScriptService.Common.PlayerStore)
local settings = rt.requireInstance(rep.Shared.Settings)
local ctx = rt:createClient(p, { touch = true })
local ui = rt:require(ctx, rep.ClientCommon.Ui)
ui.setupLanguage()
ui.setupScreen()
rt:require(ctx, rep.ClientCommon.ChatChannels).start()
local overlay = rt:require(ctx, rep.ClientCommon.ChatOverlay)
local clientSettings = rt:require(ctx, rep.ClientCommon.ClientSettings)
rt:run(0.5)
local gui = ctx.playerGui.ChatOverlay
if restricted then
	assert(not gui.ChatComposer.ChatInput.Visible and gui.ChatComposer.QuickChatButton.Visible, "入力権限なしでは自由入力を隠す")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
	print("PASS restricted chat hides free input and retains the standard quick-message button")
	return
end
local log = gui.ReadOnlyChatLog
local chat = rt.game:GetService("TextChatService")
local starter = ctx.values.game:GetService("StarterGui")
local channel = R.Instance.new("TextChannel")
channel.Name, channel.Parent = "PublicTest", chat.TextChannels
channel:SetAttribute("ChatDestination", "public")
local function received(id, text, kind, status)
	channel:SetAttribute("ChatDestination", kind)
	chat.MessageReceived:Fire({
		MessageId = id,
		Text = text,
		TextSource = { UserId = p.UserId },
		TextChannel = channel,
		Status = status or R.Enum.TextChatMessageStatus.Success,
	})
	rt:run(0.01)
end
for i = 1, 8 do
	received(tostring(i), "message" .. i, if i % 2 == 0 then "team" else "public")
end
assert(log.Line1.Text:find("message1", 1, true) and log.Line8.Text:find("message8", 1, true), "全送り先を受信順の最新8行へ")
assert(log.Line2.TextColor3 == R.Color3.fromRGB(110, 240, 135) and log.Line1.TextColor3 == R.Color3.fromRGB(255, 255, 255), "味方緑・全体白")
received("8", "duplicate", "team")
received("pending", "unfiltered", "team", R.Enum.TextChatMessageStatus.Sending)
assert(log.Line8.Text:find("message8", 1, true), "重複・送信前の未フィルター文を表示しない")
rep:SetAttribute("OperationsNoticeJa", "運営のお知らせ")
rep:SetAttribute("OperationsNoticeEn", "Operations announcement")
rt:run(0.3)
-- 11/18ユーザー指示：短いお知らせは1行に詰める（以前は常に2行分を取り、会話と離れて見えた）。
assert(log.Line8.TextColor3 == R.Color3.fromRGB(255, 222, 90) and not log.Line8.TextWrapped, "運営のお知らせも同じ履歴へ黄色の1行で追加")
received("9", "after notice", "public")
assert(log.Line8.Text:find("after notice", 1, true) and log.Line7.TextColor3 == R.Color3.fromRGB(255, 222, 90), "お知らせ後の会話も同じ受信順へ")
assert(log.Line1.Position.X.Offset == 0 and log.Position.Y.Offset >= 8, "ログは純正ボタンから少し離して始める")
for _, object in log:GetDescendants() do
	if object:IsA("GuiObject") then
		assert(
			not object.Selectable and object:IsA("TextLabel") and object.Active,
			"ログは選択/操作不可の文字だけで、背後のクリックを受け止める"
		)
	end
end
assert(not gui:FindFirstChild("OpenNativeChat"), "#408 removes the extra native-chat button")
starter:SetCore("ChatActive", true)
rt:run(0.3)
assert(starter:GetCore("ChatActive") == true and not log.Visible, "追加ボタンで標準チャットを開きログを隠す")
starter:SetCore("ChatActive", false)
rt:run(0.3)
assert(log.Visible, "標準チャットを閉じると受信履歴を戻す")
for _, viewport in { R.Vector2.new(568, 320), R.Vector2.new(844, 390), R.Vector2.new(1920, 1080) } do
	rt.workspace.CurrentCamera.ViewportSize = viewport
	overlay.setMoney("お金 12345")
	rt:run(0.3)
	assert(ctx.playerGui.BattleMoney.ChatMoney.Position.X.Offset == 8, "戦場のお金は純正チャットボタンの右")
	assert(ctx.playerGui.BattleMoney.ChatMoney.Text == "お金 12345", "お金を背景のない文字だけで表示")
end
p:SetAttribute("StudioBattle", true)
ctx.uis.TouchEnabled = false
ctx.uis.GamepadEnabled = true
rt:run(0.3)
assert(log.Position.Y.Offset + log.Size.Y.Offset < 274, "大画面の8行ログが味方一覧へ重ならない")
-- #408: native tabs and both compact send paths share one destination.
local row = gui.ChatComposer
local public = R.Instance.new("TextChannel")
public.Name, public.Parent = "AllTest", chat.TextChannels
public:SetAttribute("ChatDestination", "public")
chat.ChatInputBarConfiguration.TargetTextChannel = channel
channel:SetAttribute("ChatDestination", "team")
rt:click(row.ChatTarget)
rt:run(0.3)
assert(chat.ChatInputBarConfiguration.TargetTextChannel:GetAttribute("ChatDestination") == "public", "square selects All")
chat.ChatInputBarConfiguration.TargetTextChannel = channel
rt:run(0.3)
assert(row.ChatTarget.Text == "味方", "native target change is reflected in square")
row.ChatInput.Text = "右の入口へ集合"
row.ChatInput.FocusLost:Fire(true)
rt:run(0.3)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
assert(row.ChatInput.Visible, "chat permission allowed")
assert(
	rt.chatSends[1].channel == channel and rt.chatSends[1].text == "右の入口へ集合" and row.ChatInput.Text == "",
	"Enter/keyboard confirmation sends via current native channel"
)
row.ChatInput.Text = "未送信"
row.ChatInput.FocusLost:Fire(false)
rt:run(0.3)
assert(#rt.chatSends == 1 and row.ChatInput.Text == "未送信", "focus loss without confirmation does not send")
rt.chatSends = {}
starter:SetCore("ChatActive", true)
rt:run(0.3)
assert(not row.Visible, "native chat hides the entire compact row")
starter:SetCore("ChatActive", false)
rt:run(0.3)
rt:pressKey(R.Enum.KeyCode.ButtonL3)
assert(row.ChatInput:IsFocused(), "L3 focuses the single-line input")
rt:setFocus(row.ChatInput, false)
rt:run(0.3)
rt.chatSends = {}
local editorScreen = ui.screen("QuickPhraseEditorTest")
rt:require(ctx, rep.ClientCommon.QuickPhrasePanel).open(editorScreen)
local input = editorScreen:FindFirstChild("QuickPhrase1", true)
assert(input.Selectable and input.Active, "定型文の入力欄はコントローラーから選択できる")
input.Text = "右の入口から攻めよう！"
rt:click(editorScreen:FindFirstChild("SaveQuickPhrases", true))
rt:run(1)
assert(clientSettings.get().quickPhrases[1] == input.Text and store.get(p).settings.quickPhrases[1] == input.Text, "自分の定型文をサーバーへ保存")
local publicSettings = require("@lune/serde").decode("json", p:GetAttribute("Settings"))
assert(publicSettings.quickPhrases == nil, "下書きは全員に複製される属性へ含めない")
local private = rt:invokeServer("QuickPhraseSettings", other)
assert(private[1] == "", "他人の取得は本人の設定だけ")
channel:SetAttribute("ChatDestination", "team")
chat.ChatInputBarConfiguration.TargetTextChannel = channel
rt:require(ctx, rep.BattleClientModules.QuickChat).start()
rt:click(gui.ChatComposer.QuickChatButton)
rt:run(0.05)
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
rt:click(ctx.playerGui.QuickChat.QuickMenu.Quick1)
rt:run(0.1)
assert(
	#rt.chatSends == 1 and rt.chatSends[1].text == input.Text and rt.chatSends[1].channel == channel,
	"編集した文も標準の味方チャットへ送る"
)
assert(starter:GetCore("ChatActive") ~= true, "定型文を送っても純正チャットを勝手に開かない")
rt:click(editorScreen:FindFirstChild("ResetQuickPhrases", true))
rt:run(0.05)
assert(input.Text == "" and store.get(p).settings.quickPhrases[1] ~= "", "標準へ戻す操作は保存前の下書きだけを変える")
local clean = settings.sanitize({ quickPhrases = { string.rep("あ", 100), "\n hello\t", 12, "\255" } })
assert(settings.cleanQuickPhrases({ "右の入口へ集まろう" })[1] == "右の入口へ集まろう", "漢字・ひらがなをそのまま保存する")
assert(
	utf8.len(clean.quickPhrases[1]) == 80 and clean.quickPhrases[2] == "hello" and clean.quickPhrases[3] == "" and clean.quickPhrases[4] == "",
	"文字数・型・制御文字・不正UTF8を整理"
)
assert(#settings.sanitize(nil).quickPhrases == 8, "旧データにも8枠の標準値")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 共通チャット8行・一行入力/送り先連動・色・お知らせ・表示専用・純正開閉・定型文保存と本人限定配送")
