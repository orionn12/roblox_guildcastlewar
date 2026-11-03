--!strict
local Players = game:GetService("Players")
local Rep = game:GetService("ReplicatedStorage")
local Layout = require(Rep.Shared.AdminLayout)
local Net = require(Rep.Shared.Net)
local Locale = require(Rep.Shared.Locale)
local Weapons = require(Rep.Shared.Data.Weapons)
local Ui = require(Rep.ClientCommon.Ui)
local Room = {}
function Room.start()
	local player = Players.LocalPlayer
	local scene: Folder? = nil
	local gui = Ui.screen("AdminRoomTools", 24)
	local function request(action: string, mode: any?, zone: any?): any
		local ok, result = pcall(function()
			return Net.func("AdminRoom"):InvokeServer(action, mode, zone)
		end)
		return if ok then result else false
	end
	local function refresh()
		if scene then
			scene:Destroy()
			scene = nil
		end
		Ui.closePanels(gui)
		if player:GetAttribute("PrivateDebugAccess") ~= true or player:GetAttribute("StudioBattle") then
			return
		end
		local folder = Instance.new("Folder")
		folder.Name, folder.Parent = "AdminRoomLocal", workspace
		scene = folder
		local function piece(name: string, size: Vector3, position: Vector3, color: Color3): Part
			local p = Instance.new("Part")
			p.Name, p.Size, p.CFrame, p.Anchored = name, size, CFrame.new(position), true
			p.Color, p.Material, p.Parent = color, Enum.Material.Slate, folder
			return p
		end
		piece("Floor", Vector3.new(Layout.Size.X, 0.3, Layout.Size.Z), Layout.Center, Color3.fromRGB(104, 113, 122))
		piece("Carpet", Vector3.new(20, 0.12, 100), Layout.Center + Vector3.new(0, 0.25, 0), Color3.fromRGB(100, 27, 40))
		for _, side in { -1, 1 } do
			piece("Wall", Vector3.new(2, 36, Layout.Size.Z), Layout.Center + Vector3.new(side * Layout.Size.X / 2, 18, 0), Color3.fromRGB(104, 108, 112))
			piece("Wall", Vector3.new(Layout.Size.X, 36, 2), Layout.Center + Vector3.new(0, 18, side * Layout.Size.Z / 2), Color3.fromRGB(104, 108, 112))
			piece("Desk", Vector3.new(28, 3, 8), Layout.Center + Vector3.new(side * 28, 1.5, -30), Color3.fromRGB(82, 50, 33))
		end
		require(Rep.ClientCommon.ShowcaseScene).build(folder, gui)
		local function station(name: string, pos: Vector3, callback: () -> ())
			local p = piece(name, Vector3.new(5, 3, 3), pos, Color3.fromRGB(85, 62, 45))
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText, prompt.ObjectText = Locale.t(name), Locale.t("admin.title")
			prompt.KeyboardKeyCode, prompt.GamepadKeyCode = Enum.KeyCode.E, Enum.KeyCode.ButtonX
			prompt.RequiresLineOfSight, prompt.MaxActivationDistance, prompt.Parent = false, 12, p
			prompt.Triggered:Connect(callback)
			local bb = Instance.new("BillboardGui")
			bb.Size, bb.StudsOffsetWorldSpace, bb.AlwaysOnTop, bb.MaxDistance = UDim2.fromOffset(220, 40), Vector3.new(0, 6.5, 0), true, 70
			bb.Parent = p
			Ui.text(bb, Locale.t(name), { Size = UDim2.fromScale(1, 1), TextSize = 22, TextXAlignment = Enum.TextXAlignment.Center })
			-- 近づいて ProximityPrompt（「X 大広間へ戻る」など）が出ている間は頭上の名札を隠し、表示が重ならないようにする（8.10③）
			prompt.PromptShown:Connect(function()
				bb.Enabled = false
			end)
			prompt.PromptHidden:Connect(function()
				bb.Enabled = true
			end)
			if name == "admin.enter" then
				p.Name, p.Material, p.Color = "AdminWarpPortal", Enum.Material.Neon, Color3.fromRGB(208, 163, 74)
				p.CanCollide = false
				p.CastShadow = false
				bb.MaxDistance, bb.Size, bb.StudsOffsetWorldSpace = 180, UDim2.fromOffset(320, 58), Vector3.new(0, 7.5, 0)
			end
		end
		local lobby = workspace:FindFirstChild("Lobby")
		local door = Layout.doorFor(if lobby then lobby:GetAttribute("RoomKind") else nil)
		if not (lobby and lobby:GetAttribute("RoomKind")) then
			station("admin.enter", door, function()
				request("enter")
			end)
		end
		station("admin.exit", Layout.Center + Vector3.new(0, 2, -60), function()
			if request("exit") then
				Ui.closePanels(gui)
			end
		end)
		station("admin.visuals", Layout.Center + Vector3.new(28, 2, -24), function()
			require(Rep.ClientCommon.VisualPreview).open(gui)
		end)
		station("ops.inbox", Layout.Center + Vector3.new(42, 2, -24), function()
			require(Rep.ClientCommon.OperationsPanel).inbox(gui)
		end)
		station("ops.statistics", Layout.Center + Vector3.new(-28, 2, -36), function()
			require(Rep.ClientCommon.OperationsPanel).statistics(gui)
		end)
		local board = piece("StatisticsBoard", Vector3.new(16, 7, 0.5), Layout.Center + Vector3.new(-28, 6, -39), Color3.fromRGB(16, 24, 22))
		local face = Instance.new("SurfaceGui")
		face.Face, face.Parent = Enum.NormalId.Back, board
		local title = Instance.new("TextLabel")
		title.Size, title.BackgroundTransparency, title.TextScaled = UDim2.fromScale(1, 1), 1, true
		title.Text, title.TextColor3, title.Parent = Locale.t("ops.statistics"), Color3.fromRGB(120, 240, 170), face
		station("ops.showcase", Layout.Center + Vector3.new(-42, 2, -24), function()
			require(Rep.ClientCommon.OperationsPanel).showcase(gui, function(id)
				request("showcase", id)
			end)
		end)
		station("admin.skills", Layout.Practice + Vector3.new(24, 2, -12), function()
			Ui.closePanels(gui)
			local _, body = Ui.panel(gui, Locale.t("admin.skills"))
			local list = Ui.scroll(body)
			Ui.list(list, 6)
			for _, skill in Weapons.list do
				Ui.button(list, Locale.itemName(skill.id), function()
					if request("skill", skill.id) then
						Ui.closePanels(gui)
					end
				end)
			end
		end)
		station("admin.chat", Layout.Chat, function()
			Ui.closePanels(gui)
			local _, body = Ui.panel(gui, Locale.t("admin.chat"))
			local list = Ui.scroll(body)
			Ui.list(list, 8)
			Ui.text(list, Locale.t("adminChat.note"), { Size = UDim2.new(1, 0, 0, 80) })
			local zoneIndex = 0
			local zoneButton: TextButton
			zoneButton = Ui.button(list, Locale.t("adminChat.hall"), function()
				zoneIndex = (zoneIndex + 1) % 17
				zoneButton.Text = if zoneIndex == 0 then Locale.t("adminChat.hall") else Locale.t("adminChat.room", { n = zoneIndex })
			end)
			local status = Ui.text(list, "", { Size = UDim2.new(1, 0, 0, 200) })
			for _, mode in require(Rep.Shared.ChatPresentation).Order do
				Ui.text(
					list,
					Locale.t("chat.channel." .. mode),
					{ BackgroundTransparency = 0, BackgroundColor3 = require(Rep.Shared.ChatPresentation).color(mode), TextColor3 = Color3.fromRGB(24, 32, 40) }
				)
				Ui.button(list, Locale.t("chat.channel." .. mode), function()
					local rows = request("chat", mode, if zoneIndex == 0 then "hall" else "room" .. zoneIndex)
					local lines = {}
					if typeof(rows) == "table" then
						for _, row in rows do
							table.insert(lines, Locale.t(row.key) .. " : " .. Locale.t(if row.delivered then "adminChat.yes" else "adminChat.no"))
						end
					end
					status.Text = table.concat(lines, "\n")
				end)
			end
		end)
	end
	player:GetAttributeChangedSignal("PrivateDebugAccess"):Connect(refresh)
	player:GetAttributeChangedSignal("StudioBattle"):Connect(refresh)
	refresh()
end
return Room
