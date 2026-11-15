--!strict
-- Only the returning participant's matching result is shown in their own flag room.
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").Shared
local Locale = require(Shared.Locale)
local Layout = require(Shared.LobbyLayout)
local Ui = require(game:GetService("ReplicatedStorage").ClientCommon.Ui)
local Record = {}

function Record.start(source: any)
	local player = Players.LocalPlayer
	local board: BillboardGui? = nil
	local anchor: Part? = nil
	local signature = ""
	local roomCenter: Vector3? = nil
	local function updateVisibility()
		if not board or not roomCenter then
			return
		end
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		board.Enabled = root ~= nil and root:IsA("BasePart") and math.abs(root.Position.X - roomCenter.X) < 35 and math.abs(root.Position.Z - roomCenter.Z) < 22
	end
	local function clear()
		if board then
			board:Destroy()
			board = nil
		end
		if anchor then
			anchor:Destroy()
			anchor = nil
		end
	end
	local function render()
		local profile = source.getProfile()
		local result = profile.lastResult
		local room = player:GetAttribute("PostMatchRoom")
		local valid = player:GetAttribute("PostMatchLobby") == true
			and not player:GetAttribute("StudioBattle")
			and typeof(room) == "number"
			and room % 1 == 0
			and room >= 1
			and room <= 16
			and result
			and result.reason ~= "leftEarly"
			and result.matchId == player:GetAttribute("PostMatchId")
		local key = if valid then Ui.signature({ room, result, Locale.t("result.roomRecord"), Ui.isGamepad(), Ui.isTouch() }) else ""
		if key == signature and (key == "" or (board and board.Parent)) then
			return
		end
		signature = key
		clear()
		if not valid then
			return
		end
		local made = Instance.new("Part")
		made.Name = "PostMatchRecordAnchor"
		made.Size = Vector3.new(1, 1, 1)
		made.Anchored, made.CanCollide, made.CanTouch, made.CanQuery = true, false, false, false
		made.Transparency = 1
		local center = Layout.roomCenter(room :: number)
		roomCenter = center
		made.Position = center + Vector3.new(if center.X < 0 then -13 else 13, 5, -1)
		made.Parent = workspace
		anchor = made
		local gui = Instance.new("BillboardGui")
		gui.Name = "PostMatchRecord"
		gui.ResetOnSpawn = false
		gui.Adornee = made
		gui.Size = UDim2.fromOffset(if Ui.isGamepad() then 460 elseif Ui.isTouch() then 300 else 380, if Ui.isGamepad() then 260 else 210)
		gui.AlwaysOnTop = true
		gui.MaxDistance = 85
		gui.LightInfluence = 0
		gui.Parent = Ui.playerGui()
		board = gui
		updateVisibility()
		local frame = Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.Theme.bg, BackgroundTransparency = 0.08 })
		Ui.corner(frame, 10)
		Ui.stroke(frame, Ui.Theme.accent, 2)
		Ui.padding(frame, 12)
		local fontSize = if Ui.isGamepad() then 26 elseif Ui.isTouch() then 16 else 20
		Ui.text(frame, Locale.t("result.roomRecord"), {
			Name = "RecordTitle",
			Size = UDim2.new(1, 0, 0, 30),
			TextSize = fontSize + 2,
			Font = Ui.Theme.bold,
			TextColor3 = Ui.Theme.accent,
		})
		local text = table.concat({
			Locale.t(if result.draw then "result.draw" elseif result.won then "result.win" else "result.lose"),
			Locale.t("result.owner", { name = result.winnerName or "—" }),
			Locale.t("result.roomContribution", { score = result.contribution or 0, rank = result.rank or "—" }),
			Locale.t("result.statKDA", { kills = result.kills or 0, deaths = result.deaths or 0, assists = result.assists or 0 }),
			Locale.t("result.money", { amount = result.money or 0 }),
		}, "\n")
		Ui.text(frame, text, {
			Name = "RecordSummary",
			Position = UDim2.fromOffset(0, 36),
			Size = UDim2.new(1, 0, 1, -36),
			TextSize = fontSize,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
	end
	source.Changed:Connect(render)
	for _, name in { "PostMatchLobby", "PostMatchRoom", "PostMatchId", "StudioBattle" } do
		player:GetAttributeChangedSignal(name):Connect(render)
	end
	require(game:GetService("ReplicatedStorage").ClientCommon.InputMode).Changed:Connect(render)
	require(game:GetService("ReplicatedStorage").ClientCommon.ClientSettings).Changed:Connect(render)
	local elapsed = 0
	game:GetService("RunService").Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed >= 0.2 then
			elapsed = 0
			updateVisibility()
		end
	end)
	render()
end

return Record
