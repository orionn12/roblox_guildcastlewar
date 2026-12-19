--!strict
-- 象徴（キープハート）の方向の矢印（設計書 11.8 U-4 の仮決定：初めての人が目的地を見失わないように）。
-- 象徴が画面の外にあるとき、画面の端に矢印と距離を出す。矢印の色は象徴の色（城主のギルド色）。

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locale = require(Shared.Locale)
local ScreenMath = require(Shared.ScreenMath)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))
local Hud = require(script.Parent.Hud)

local SymbolPointer = {}

local MARGIN = 44

local function findSymbol(): BasePart?
	local tagged = CollectionService:GetTagged("Keepheart")
	local p = tagged[1] or workspace:FindFirstChild("Keepheart", true)
	return if p and p:IsA("BasePart") then p else nil
end

function SymbolPointer.start()
	local gui = Ui.screen("SymbolPointer", 2)
	local health = Instance.new("BillboardGui")
	health.Name = "SymbolHealth"
	health.Size = UDim2.fromOffset(if Ui.isGamepad() then 150 else 104, if Ui.isGamepad() then 22 else 13)
	health.SizeOffset = Vector2.new(0, 0.5) -- バーの下の辺を象徴の上端に合わせる（#432）
	-- 11/28ユーザー（#432・#446）：キャラの頭上HPと同じく、結晶の真上（画面の上方向へずらす StudsOffset）に出す。
	-- ワールドの上方向へずらすと、見下ろしのカメラでは結晶から奥へずれて見えるため使わない。
	health.StudsOffset = Vector3.new(0, 3.6, 0)
	health.AlwaysOnTop, health.MaxDistance = true, 110
	health.ResetOnSpawn = false
	health.Active, health.Enabled = false, false
	health.Parent = gui.Parent
	local track = Ui.frame(health, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(24, 24, 32) })
	local fill = Ui.frame(track, { Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(70, 205, 235) })
	local hp = Ui.text(
		track,
		"",
		{ Size = UDim2.fromScale(1, 1), TextSize = if Ui.isGamepad() then 15 else 11, TextXAlignment = Enum.TextXAlignment.Center, ZIndex = 2 }
	)
	local holder = Ui.frame(gui, {
		Name = "Pointer",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(60, 60),
		BackgroundTransparency = 1,
		Visible = false,
	})
	local arrow = Ui.text(holder, "▲", {
		Name = "Arrow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.fromOffset(34, 34),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		Font = Enum.Font.GothamBlack,
		TextStrokeTransparency = 0.2,
	})
	local distance = Ui.text(holder, "", {
		Name = "Distance",
		-- 距離は矢印の横に出す（下に出すと、小さい画面で自分の頭上のHPバーに重なる）
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(1, 0, 0.4, 0),
		Size = UDim2.fromOffset(84, 18),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 13,
		Font = Enum.Font.GothamBold,
		TextStrokeTransparency = 0.3,
	})
	local symbol: BasePart? = nil
	local warned = false
	RunService.RenderStepped:Connect(function()
		local err: any = nil
		local ok = xpcall(function()
			if Hud.phase() ~= "running" and Hud.phase() ~= "countdown" then
				holder.Visible = false
				health.Enabled = false
				return
			end
			if not symbol or not symbol.Parent then
				symbol = findSymbol()
			end
			local c = Players.LocalPlayer.Character
			local root = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			local s = symbol
			local currentHp, maxHp = Hud.symbolHealth()
			if s then
				if health.Adornee ~= s then
					health.Adornee = s
					-- 傾いた結晶の上端（ワールドの上下方向の半分の高さ）から少しだけ上。
					local frame = s.CFrame
					local half = (math.abs(frame.RightVector.Y) * s.Size.X + math.abs(frame.UpVector.Y) * s.Size.Y + math.abs(frame.LookVector.Y) * s.Size.Z)
						/ 2
					health.StudsOffset = Vector3.new(0, half + 0.45, 0)
				end
			end
			health.Enabled = s ~= nil and maxHp > 0
			fill.Size = UDim2.fromScale(Hud.symbolRatio(), 1)
			hp.Text = `{math.ceil(currentHp)} / {math.ceil(maxHp)}`
			if not s or not root then
				holder.Visible = false
				return
			end
			local cam = workspace.CurrentCamera
			local v, onScreen = cam:WorldToViewportPoint(s.Position)
			if onScreen then
				holder.Visible = false
				return
			end
			local size = Ui.viewportSize(cam)
			local x, y, rotation = ScreenMath.edgeArrow(v.X, v.Y, v.Z, size.X, size.Y, MARGIN)
			-- The invite and direction indicator use the same Core UI safe area.
			local inviteGui = gui.Parent and gui.Parent:FindFirstChild("FriendInviteUi")
			local invite = inviteGui and inviteGui:FindFirstChild("InviteFriends")
			if invite and invite:IsA("GuiObject") and invite.Visible then
				local left = invite.AbsolutePosition.X
				local bottom = invite.AbsolutePosition.Y + invite.AbsoluteSize.Y
				if y < bottom + 22 and x + (if x > size.X / 2 then 18 else 114) >= left then
					y = math.min(bottom + 22, size.Y - MARGIN)
				end
			end
			holder.Position = UDim2.fromOffset(x, y)
			arrow.Rotation = rotation
			-- 画面の右半分では矢印の左に、左半分では右に距離を出す（画面の外へはみ出さない）
			local onRight = x > size.X / 2
			distance.AnchorPoint = Vector2.new(if onRight then 1 else 0, 0.5)
			distance.Position = UDim2.new(if onRight then 0 else 1, 0, 0.4, 0)
			distance.TextXAlignment = if onRight then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left

			-- C-42 象徴危機演出：残HPに応じた色変化・赤色点滅パルスと警告表示
			local ratio = Hud.symbolRatio()
			local distM = ScreenMath.meters((s.Position - root.Position).Magnitude)
			if ratio <= 0.2 then
				local now = workspace:GetServerTimeNow()
				local pulse = 0.6 + 0.4 * math.sin(now * 10)
				arrow.TextColor3 = Color3.fromRGB(math.floor(255 * pulse), 40, 40)
				distance.Text = "⚠️ " .. Locale.t("hud.symbolDistance", { m = distM })
			elseif ratio <= 0.5 then
				arrow.TextColor3 = Color3.fromRGB(240, 160, 40)
				distance.Text = Locale.t("hud.symbolDistance", { m = distM })
			else
				arrow.TextColor3 = s.Color
				distance.Text = Locale.t("hud.symbolDistance", { m = distM })
			end
			holder.Visible = true
		end, function(e)
			err = e
		end)
		if not ok then
			-- 失敗は 1 回だけ警告に残す（毎フレーム出さない。テストは [SymbolPointer] の警告を不具合として数える）
			if not warned then
				warned = true
				warn("[SymbolPointer]", err)
			end
			holder.Visible = false
		end
	end)
end

return SymbolPointer
