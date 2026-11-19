--!strict
-- ルーム（設計書 4.13・#122）：ギルドルームへ入る、プライベートルームを4桁のキーで作る・入る、作った人は追い出せる。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))

local State = require(script.Parent.State)

local RoomPanel = {}

local T = Ui.Theme
local L = Locale.t

function RoomPanel.open(screen: ScreenGui)
	local conn: RBXScriptConnection? = nil
	local _, body = Ui.panel(screen, L("room.title"), function()
		if conn then
			conn:Disconnect()
		end
	end)
	local list = Ui.scroll(body)
	Ui.list(list, 8)

	local function render()
		Ui.clear(list)
		local p = State.getProfile()
		local room = p.room
		-- いまいるルーム
		if room then
			local where = if room.kind == "guild"
				then L("room.hereGuild", { name = room.guildName or "" })
				elseif room.kind == "party" then L("room.hereParty", { name = room.teamName or "" })
				else L("room.herePrivate", { pin = room.pin or "" })
			Ui.text(list, where, { Name = "RoomHere", Font = T.bold, TextSize = 16, TextColor3 = T.accent, LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 26) })
			local record = room.guildRecord
			if room.kind == "guild" and record then
				Ui.text(list, L("room.recordWins", { n = record.wins }), { Name = "RoomWins", LayoutOrder = 1 })
				Ui.text(list, L("room.recordCaptures", { n = record.captures }), { Name = "RoomCaptures", LayoutOrder = 1 })
				Ui.text(list, L(if record.rank then "room.recordRank" else "room.recordUnranked", { n = record.rank }), { Name = "RoomRank", LayoutOrder = 1 })
			end
			Ui.text(list, L("room.members", { n = #(room.members or {}) }), { TextSize = 13, TextColor3 = T.subtext, LayoutOrder = 2 })
			for i, m in room.members or {} do
				local row = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = T.panel, LayoutOrder = 2 + i })
				Ui.corner(row, 6)
				Ui.text(row, m.name, { Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -110, 1, 0), TextSize = 14 })
				if room.isOwner and m.userId ~= p.userId then
					Ui.button(row, L("room.kick"), function()
						Ui.confirm({ key = "room.kickConfirm", args = { name = m.name } }, "room.kick", "common.cancel", function()
							State.request("roomKick", { userId = m.userId })
						end)
					end, {
						Name = "RoomKick",
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.new(1, -4, 0.5, 0),
						Size = UDim2.fromOffset(96, 24),
						TextSize = 12,
						BackgroundColor3 = T.bad,
					})
				end
			end
			Ui.button(list, L("room.backToLobby"), function()
				State.request("roomLeave")
			end, { Name = "RoomLeave", Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = T.accent2, LayoutOrder = 100 })
		end
		-- ギルドルーム
		Ui.text(list, L("room.guildTitle"), { Font = T.bold, TextSize = 15, LayoutOrder = 200, Size = UDim2.new(1, 0, 0, if Ui.isGamepad() then 34 else 24) })
		Ui.text(
			list,
			L("room.guildNote"),
			{ TextSize = 13, TextColor3 = T.subtext, LayoutOrder = 201, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }
		)
		Ui.button(list, L("room.guildButton"), function()
			State.request("guildRoom")
		end, { Name = "GuildRoomButton", Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = T.accent, TextColor3 = T.bg, LayoutOrder = 202 })
		-- プライベートルーム
		Ui.text(list, L("room.privateTitle"), { Font = T.bold, TextSize = 15, LayoutOrder = 300, Size = UDim2.new(1, 0, 0, if Ui.isGamepad() then 34 else 24) })
		Ui.text(
			list,
			L("room.privateNote"),
			{ TextSize = 13, TextColor3 = T.subtext, LayoutOrder = 301, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }
		)
		local row = Ui.frame(list, { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, LayoutOrder = 302 })
		local box = Instance.new("TextBox")
		box.Name = "RoomPin"
		box.PlaceholderText = L("room.pinPlaceholder")
		box.Text = ""
		box.ClearTextOnFocus = false
		box.Size = UDim2.new(0.45, 0, 1, 0)
		box.Font = T.bold
		box.TextSize = 20
		box.TextColor3 = T.text
		box.BackgroundColor3 = T.panel2
		box.Parent = row
		Ui.corner(box, 6)
		box:GetPropertyChangedSignal("Text"):Connect(function()
			-- 数字だけ・4桁まで
			local digits = string.sub(string.gsub(box.Text, "%D", ""), 1, 4)
			if digits ~= box.Text then
				box.Text = digits
			end
		end)
		Ui.button(row, L("room.pinButton"), function()
			State.request("privateRoom", { pin = box.Text })
		end, {
			Name = "PrivateRoomButton",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(0.52, 0, 1, 0),
			BackgroundColor3 = T.accent2,
		})
	end
	local refresh = Ui.refresher(list, function()
		local p = State.getProfile()
		return Ui.signature(p.room)
	end, render)
	refresh()
	conn = State.Changed:Connect(function(what)
		if what == "profile" then
			refresh()
		end
	end)
end

return RoomPanel
