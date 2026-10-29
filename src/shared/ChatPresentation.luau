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
	return if kind == "team" then Color3.fromRGB(216, 235, 255) elseif kind == "guild" then Color3.fromRGB(221, 248, 222) else Color3.new(1, 1, 1)
end
return Chat
