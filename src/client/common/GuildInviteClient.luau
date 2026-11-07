--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Locale = require(Shared.Locale)
local Ui = require(script.Parent.Ui)
local Client = {}
local started = false
local player = Players.LocalPlayer
local tags: { [Player]: BillboardGui } = {}
local syncNames: { [BillboardGui]: (boolean) -> () } = {}
local queue: { any } = {}
local showing = false
local function useSingleName(tag: BillboardGui, model: Model)
	local humanoid = model:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") or not tag.Parent then
		return
	end
	local original = humanoid.NameDisplayDistance
	local suppressed = false
	local function sync(enabled: boolean)
		if enabled then
			-- サーバーが距離を更新した場合も、後で戻す値はその最新値にする。
			if humanoid.NameDisplayDistance ~= 0 then
				original = humanoid.NameDisplayDistance
				humanoid.NameDisplayDistance = 0
			end
			suppressed = true
		elseif suppressed then
			suppressed = false
			if humanoid.NameDisplayDistance == 0 then
				humanoid.NameDisplayDistance = original
			end
		end
	end
	syncNames[tag] = sync
	tag.Destroying:Connect(function()
		syncNames[tag] = nil
		if humanoid.Parent then
			sync(false)
		end
	end)
	sync(tag.Enabled)
end
local function social(p: Player): boolean
	return workspace:FindFirstChild("Lobby") ~= nil or p:GetAttribute("SocialRoom") == true
end
local function request(action: string, payload: any)
	local ok, r = pcall(function()
		return Net.func("GuildInvite"):InvokeServer(action, payload)
	end)
	if ok and r then
		Ui.toast(r.message, if r.ok then "info" else "error")
	else
		Ui.toast({ key = "common.network" }, "error")
	end
end
local showOffer: () -> ()
showOffer = function()
	if showing or #queue == 0 then
		return
	end
	showing = true
	local offer = table.remove(queue, 1)
	local gui = Ui.screen("GuildInviteOfferUi", 65)
	local answered = false
	local _, body, close = Ui.panel(gui, Locale.t("invite.title"), function()
		if not answered then
			task.spawn(request, "answer", { token = offer.token, accept = false })
		end
		showing = false
		gui:Destroy()
		task.defer(showOffer)
	end)
	local list = Ui.scroll(body)
	Ui.list(list, 12)
	Ui.text(
		list,
		Locale.t("invite.offer", { name = offer.actorName, guild = offer.guildName }),
		{ TextWrapped = true, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }
	)
	Ui.text(
		list,
		Locale.t("invite.approvalNote"),
		{ TextWrapped = true, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 14, LayoutOrder = 2 }
	)
	Ui.button(list, Locale.t("invite.accept"), function()
		answered = true
		close()
		task.spawn(request, "answer", { token = offer.token, accept = true })
	end, { Name = "GuildInviteAccept", Size = UDim2.new(1, 0, 0, 44), LayoutOrder = 3 })
	Ui.button(list, Locale.t("invite.decline"), close, { Name = "GuildInviteDecline", Size = UDim2.new(1, 0, 0, 44), LayoutOrder = 4 })
end
local function destroyTag(other: Player)
	local tag = tags[other]
	if not tag then
		return
	end
	tags[other] = nil
	local sync = syncNames[tag]
	syncNames[tag] = nil
	if sync then
		sync(false)
	end
	tag:Destroy()
end
local function attach(other: Player, model: Model)
	if other == player then
		return
	end
	local head = model:WaitForChild("Head", 10)
	if not head or other.Character ~= model or not other.Parent then
		return
	end
	destroyTag(other)
	local tag = Instance.new("BillboardGui")
	tag.Name = "InviteHead_" .. other.UserId
	tag.Adornee = head :: BasePart
	tag.Size = UDim2.fromOffset(144, 36)
	tag.StudsOffsetWorldSpace = Vector3.new(0, 3.5, 0)
	tag.MaxDistance = 60
	tag.AlwaysOnTop = false
	tag.Active = true
	tag.Enabled = social(player) and social(other)
	tag.Parent = Ui.playerGui()
	tags[other] = tag
	task.spawn(useSingleName, tag, model)
	-- 11/3：小さい「▾」はゲームの字体になく「□」に化けた（実機）。字体にある「▼」を使う。
	Ui.button(tag, other.DisplayName .. " ▼", function()
		if not social(player) or not social(other) then
			return
		end
		local gui = Ui.screen("GuildInviteTargetUi", 55)
		local _, body, close = Ui.panel(gui, other.DisplayName, function()
			gui:Destroy()
		end)
		Ui.list(body, 12)
		Ui.button(body, Locale.t("invite.send"), function()
			close()
			task.spawn(request, "send", other.UserId)
		end, { Name = "GuildInviteSend", Size = UDim2.new(1, 0, 0, 44), LayoutOrder = 1 })
	end, { Name = "InviteHeadButton", Size = UDim2.fromScale(1, 1), TextSize = 13, BackgroundTransparency = 0.2 })
end
local function join(other: Player)
	if other == player then
		return
	end
	other.CharacterAdded:Connect(function(model)
		task.spawn(attach, other, model)
	end)
	if other.Character then
		task.spawn(attach, other, other.Character)
	end
end
function Client.start()
	if started then
		return
	end
	started = true
	Net.event("GuildInviteOffer").OnClientEvent:Connect(function(offer)
		if social(player) and type(offer) == "table" and type(offer.token) == "string" and #queue < 3 then
			table.insert(queue, offer)
			showOffer()
		end
	end)
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(destroyTag)
	for _, other in Players:GetPlayers() do
		join(other)
	end
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < 0.25 then
			return
		end
		elapsed = 0
		for other, tag in tags do
			if not other.Parent or not tag.Parent or not tag.Adornee or not tag.Adornee.Parent then
				destroyTag(other)
				continue
			end
			tag.Enabled = social(player) and social(other)
			local sync = syncNames[tag]
			if sync then
				sync(tag.Enabled)
			end
		end
	end)
end
return Client
