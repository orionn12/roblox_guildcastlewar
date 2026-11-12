--!strict
-- プレイヤーが入力した文字は必ずフィルタを通す（設計書 4.9）。
-- チャットは TextChatService が自動でフィルタする。ここはギルド名など、チャット以外の文字用。

local TextService = game:GetService("TextService")

local TextFilter = {}

-- 全員に見せる文字として通す。伏せ字（#）になった場合や失敗した場合は使わせない
function TextFilter.forBroadcast(text: string, fromUserId: number, allowHashes: boolean?): (boolean, string)
	local trimmed = string.gsub(text, "^%s+", "")
	trimmed = string.gsub(trimmed, "%s+$", "")
	if trimmed == "" then
		return false, "filter.empty"
	end
	if string.find(trimmed, "[%c]") then
		return false, "filter.badChars"
	end
	local ok, result = pcall(function()
		local r = TextService:FilterStringAsync(trimmed, fromUserId, Enum.TextFilterContext.PublicChat)
		return r:GetNonChatStringForBroadcastAsync()
	end)
	if not ok then
		return false, "filter.failed"
	end
	local filtered = result :: string
	if not allowHashes and string.find(filtered, "#", 1, true) and not string.find(trimmed, "#", 1, true) then
		return false, "filter.blocked"
	end
	return true, filtered
end

return TextFilter
