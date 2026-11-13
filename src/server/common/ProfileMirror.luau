--!strict
-- 公開本文を所属ギルドへ写す。加入時も同期し、失敗時は在室中に最新の本文だけを再試行する。
local Players = game:GetService("Players")
local PlayerStore = require(script.Parent.PlayerStore)
local GuildStore = require(script.Parent.GuildStore)
local ProfileMirror = {}
function ProfileMirror.start()
	local membership: { [Player]: string } = {}
	local pending: { [number]: { ids: { string }, text: string } } = {}
	local working: { [number]: boolean } = {}
	local function queue(userId: number, ids: { string }, text: string)
		pending[userId] = { ids = table.clone(ids), text = text }
		if working[userId] then
			return
		end
		working[userId] = true
		task.spawn(function()
			while pending[userId] do
				local current = pending[userId]
				local player = Players:GetPlayerByUserId(userId)
				if not player or not PlayerStore.get(player) then
					break
				end
				local failed = false
				for _, gid in current.ids do
					if pending[userId] ~= current or not PlayerStore.get(player) then
						break
					end
					local g = GuildStore.get(gid)
					local uid = tostring(userId)
					if g and g.members[uid] and ((g.profileMessages or {})[uid] or "") ~= current.text then
						local ok = GuildStore.setProfileMessage(gid, userId, current.text)
						failed = failed or not ok
					elseif not g then
						failed = true
					end
				end
				if pending[userId] == current then
					if failed then
						task.wait(30)
					else
						pending[userId] = nil
					end
				end
			end
			pending[userId], working[userId] = nil, nil
		end)
	end
	PlayerStore.MessageChanged:Connect(queue)
	PlayerStore.Changed:Connect(function(player: Player, data: PlayerStore.Data)
		local ids = table.clone(data.guildIds)
		if data.guildId ~= "" and not table.find(ids, data.guildId) then
			table.insert(ids, data.guildId)
		end
		table.sort(ids)
		local key = table.concat(ids, ":")
		if membership[player] ~= key then
			membership[player] = key
			queue(player.UserId, ids, PlayerStore.publicProfile(player.UserId).message)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		membership[player] = nil
	end)
end
return ProfileMirror
