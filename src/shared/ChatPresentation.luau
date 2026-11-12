--!strict
-- #355：表示順と吹き出しの色を実画面・管理者のテスト設備で共用する。
local Chat = {}
Chat.Order = { "public", "team", "guild" }
function Chat.kind(channel: Instance?): string?
	if not channel then
		return nil
	end
	if channel:GetAttribute("GuildId") then
		return "guild"
	end
	local mode = channel:GetAttribute("ChatDestination")
	return if mode == "public" or mode == "team" then mode else nil
end
function Chat.color(kind: string?): Color3
	-- 11/13 実機A/B：画面の暖色の補正（WorldWarmth）で、薄い青が灰色・薄い緑が黄色っぽく見え、全体の白と見分けにくかった。
	-- 補正のあとでも青・緑に見えるよう、少しだけ色を濃くする（どちらも「薄い」色のまま）。
	return if kind == "team" then Color3.fromRGB(186, 216, 255) elseif kind == "guild" then Color3.fromRGB(196, 242, 196) else Color3.new(1, 1, 1)
end
return Chat
