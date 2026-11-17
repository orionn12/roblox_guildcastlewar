--!strict
-- 別のサーバー（ほかのロビー・戦場・ルーム）にいるギルド・同盟のメンバーの文字チャットを、
-- 自分の「Guild」「Alliance」のタブに出す（設計書 4.9・#123）。文はサーバーでフィルタ済み。
local TextChatService = game:GetService("TextChatService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Locale = require(Shared.Locale)

local CrossChat = {}

-- チャット欄はリッチテキストで出すので、記号を文字として出す
local function escape(text: string): string
	return (string.gsub(string.gsub(string.gsub(text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

local function channelFor(kind: string, id: string): TextChannel?
	local channels = TextChatService:FindFirstChild("TextChannels")
	if not channels then
		return nil
	end
	local attr = if kind == "a" then "AllianceId" else "GuildId"
	for _, c in channels:GetChildren() do
		if c:IsA("TextChannel") and ((kind == "t" and c:GetAttribute("ChatDestination") == "team") or (kind ~= "t" and c:GetAttribute(attr) == id)) then
			return c
		end
	end
	return nil
end

-- 画面に出す文（テストからも使う）
function CrossChat.format(data: { [string]: any }): string
	return `<font color="#9fd18b">{escape(Locale.t("chat.remote", { name = tostring(data.n) }))}</font> {escape(tostring(data.t))}`
end

local started = false
function CrossChat.start()
	if started then
		return
	end
	started = true
	Net.event("CrossChat").OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.id) ~= "string" or type(data.t) ~= "string" then
			return
		end
		local channel = channelFor(data.k, data.id)
		if channel then
			require(script.Parent.ChatOverlay).add(tostring(data.n) .. ": " .. data.t, "guild")
			pcall(function()
				channel:DisplaySystemMessage(CrossChat.format(data))
			end)
		end
	end)
end

return CrossChat
