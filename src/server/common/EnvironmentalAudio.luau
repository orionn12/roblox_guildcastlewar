--!strict
-- Free Pro Sound Effects water loop. Emit from the water, never from the overhead camera.
local Audio = {}
Audio.WaterId = 9120606523 -- Water Stream 1 (SFX), free Creator Store, checked 2026-10-10.

function Audio.water(surface: BasePart, span: number?)
	if surface:FindFirstChild("WaterAudio_1") then
		return
	end
	local length = math.max(0, span or 0)
	local count = math.clamp(math.ceil(length / 75), 1, 6)
	for i = 1, count do
		local emitter = Instance.new("Attachment")
		emitter.Name = "WaterAudio_" .. i
		emitter.Position = Vector3.new(((i - 0.5) / count - 0.5) * length, 0, 0)
		emitter.Parent = surface
		local sound = Instance.new("Sound")
		sound.Name = "WaterAmbience"
		sound.SoundId = "rbxassetid://" .. Audio.WaterId
		sound:SetAttribute("EnvironmentalAudio", true)
		sound:SetAttribute("BaseVolume", 0.06)
		sound:SetAttribute("SourceStoreUrl", "https://create.roblox.com/store/asset/" .. Audio.WaterId)
		sound.Looped, sound.Playing = true, true
		sound.Volume = 0 -- Each client applies its own music setting.
		sound.RollOffMode = Enum.RollOffMode.LinearSquare
		sound.RollOffMinDistance, sound.RollOffMaxDistance = 5, 50
		sound.Parent = emitter
	end
end

return Audio
