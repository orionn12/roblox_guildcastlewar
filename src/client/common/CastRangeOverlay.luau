--!strict
-- Keep only the projected range line readable above a blinding veil.
local Players = game:GetService("Players")
local Overlay = {}
function Overlay.new(): { update: (Vector3, number) -> (), destroy: () -> () }
	local gui: ScreenGui? = nil
	local segments: { Frame } = {}
	local function update(center: Vector3, radius: number)
		local character = Players.LocalPlayer.Character
		local affected = character and not character:GetAttribute("TrueSight") and (character:GetAttribute("Blinded") or character:GetAttribute("Darkened"))
		if not affected then
			if gui then
				gui.Enabled = false
			end
			return
		end
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		if not gui then
			local created = Instance.new("ScreenGui")
			created.Name, created.IgnoreGuiInset, created.ResetOnSpawn, created.DisplayOrder = "CastRangeVisibility", true, false, 2
			created.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
			gui = created
			for _ = 1, 32 do
				local line = Instance.new("Frame")
				line.Name = "RangeLine"
				line.AnchorPoint = Vector2.new(0.5, 0.5)
				line.BackgroundColor3 = Color3.fromRGB(185, 225, 255) -- 11/28（#437）：世界の線と同じ薄青
				line.BackgroundTransparency, line.BorderSizePixel = 0.55, 0
				line.Active, line.Selectable = false, false
				line.Parent = created
				table.insert(segments, line)
			end
		end
		local screen = gui :: ScreenGui
		screen.Enabled = true
		for i, line in segments do
			local a, b = (i - 1) * math.pi * 2 / 32, i * math.pi * 2 / 32
			local p = camera:WorldToViewportPoint(center + Vector3.new(math.cos(a) * radius, 0, math.sin(a) * radius))
			local q = camera:WorldToViewportPoint(center + Vector3.new(math.cos(b) * radius, 0, math.sin(b) * radius))
			line.Visible = p.Z > 0 and q.Z > 0
			if line.Visible then
				local dx, dy = q.X - p.X, q.Y - p.Y
				line.Position = UDim2.fromOffset((p.X + q.X) / 2, (p.Y + q.Y) / 2)
				line.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy), 1.25)
				line.Rotation = math.deg(math.atan2(dy, dx))
			end
		end
	end
	return {
		update = update,
		destroy = function()
			if gui then
				gui:Destroy()
				gui = nil
			end
			table.clear(segments)
		end,
	}
end
return Overlay
