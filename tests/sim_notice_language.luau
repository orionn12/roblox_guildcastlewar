--!strict
-- #416：Robloxは日本語。先に届いた黄色ログも保存言語への切替で再翻訳する。
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local process = require("@lune/process")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
if process.args[1] == "before" then
	rt.sources["src/client/common/ChatOverlay.luau"] = process.exec("git", { "show", "971c3c6:src/client/common/ChatOverlay.luau" }).stdout
end
local rep = rt.game.ReplicatedStorage
rep:SetAttribute("OperationsNoticeJa", "運営からの案内")
rep:SetAttribute("OperationsNoticeEn", "Notice from the team")
local net = rt.requireInstance(rep.Shared.Net)
net.setup()
local lobby = R.Instance.new("Folder")
lobby.Name, lobby.Parent = "Lobby", rt.workspace
local p = rt:addPlayer("NoticeLanguage")
local ctx = rt:createClient(p, { locale = "ja-jp", touch = true })
local ui = rt:require(ctx, rep.ClientCommon.Ui)
ui.setupLanguage()
local overlay = rt:require(ctx, rep.ClientCommon.ChatOverlay)
overlay.start()
local locale = rt:require(ctx, rep.Shared.Locale)
local log = ctx.playerGui.ChatOverlay.ReadOnlyChatLog
local function contains(text)
	text = text:gsub("[\r\n]", " ")
	for _, label in log:GetChildren() do
		if label:IsA("TextLabel") and label.Visible and label.Text == text then
			return true
		end
	end
	return false
end
rt:run(0.3)
assert(contains(locale.t("lobby.mission", nil, "ja")), "再現条件：最初に日本語の案内を受信")
net.event("Notify"):FireClient(p, { key = "announce.soon" })
rt:run(0.1)
p:SetAttribute("Settings", '{"language":"en"}')
rt:run(0.3)
assert(contains(locale.t("lobby.mission", nil, "en")), "保存した英語へ案内を再翻訳")
assert(not contains(locale.t("lobby.mission", nil, "ja")), "古い日本語の案内を残さない")
assert(contains(locale.t("announce.soon", nil, "en")), "既に届いた『まもなく出撃』も英語へ")
assert(contains(locale.t("lobby.operationsNotice", { message = "Notice from the team" }, "en")), "運営のお知らせも再翻訳")
overlay.add("Player: 日本語の会話", "public")
local cases = { { key = "announce.time10Sec" }, { key = "result.win" }, { key = "feed.capture", args = { by = "Player", guild = "User Guild" } } }
for _, message in cases do
	net.event("Notify"):FireClient(p, message)
	rt:run(0.05)
	assert(contains(locale.msg(message, "en")), "サーバーのキー通知: " .. message.key)
end
p:SetAttribute("Settings", '{"language":"ja"}')
rt:run(0.3)
for _, message in cases do
	assert(contains(locale.msg(message, "ja")), "過去の通知を日本語へも戻せる: " .. message.key)
end
assert(contains("Player: 日本語の会話"), "プレイヤーの本文は翻訳しない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 保存言語が後着しても黄色ログをキー/引数で再翻訳、出撃・制圧・結果")
