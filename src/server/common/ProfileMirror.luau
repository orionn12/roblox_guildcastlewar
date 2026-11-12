--!strict
-- メンバーの公開メッセージを、所属ギルドの記録へ写す（#374・D-19・11/13 Claude）。
-- 作者がいないときは、この記録の本文（書いたとき・作者のログインのときに通したもの）を一覧に出す。
-- 本文が違うときだけ書く（同じギルドのキーへの書き込みを増やさない）。
local PlayerStore = require(script.Parent.PlayerStore)
local GuildStore = require(script.Parent.GuildStore)

local ProfileMirror = {}

function ProfileMirror.start()
	PlayerStore.MessageChanged:Connect(function(userId: number, guildIds: { string }, text: string)
		task.spawn(function()
			for _, gid in guildIds do
				local g = GuildStore.get(gid)
				local uid = tostring(userId)
				if g and g.members[uid] and ((g.profileMessages or {})[uid] or "") ~= text then
					GuildStore.setProfileMessage(gid, userId, text)
				end
			end
		end)
	end)
end

return ProfileMirror
