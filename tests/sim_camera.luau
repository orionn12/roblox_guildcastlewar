--!strict
-- カメラの追従・ズーム・設定変更・振動なしを、描画位置で確認する。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("battle.project.json")
local replicated = rt.game:GetService("ReplicatedStorage")
rt.requireInstance(replicated.Shared.Net).setup()
local player = rt:addPlayer("Camera")
player:LoadCharacterAsync()
local ctx = rt:createClient(player)
local cameraModule = rt.game:GetService("StarterPlayer").StarterPlayerScripts.BattleClient.CameraController
local controller = rt:require(ctx, cameraModule)
local settings = rt:require(ctx, replicated.ClientCommon.ClientSettings)
local camera = rt.workspace.CurrentCamera
local root = player.Character.HumanoidRootPart
root.Anchored = true
local position = roblox.Vector3.new(0, 5, 0)
root.CFrame = roblox.CFrame.new(position)
controller.start()
rt:run(0.5, 0.05)
local touch = { UserInputType = roblox.Enum.UserInputType.Touch, Position = roblox.Vector3.new(1000, 200, 0) }
ctx.uis.InputBegan:Fire(touch, false)
touch.Position = roblox.Vector3.new(500, 400, 0)
ctx.uis.InputChanged:Fire(touch, false)
ctx.uis.InputEnded:Fire(touch, false)
assert(controller.peekOffset().Magnitude == 0, "touch swipes never start look-around")
local middle = { UserInputType = roblox.Enum.UserInputType.MouseButton3, Position = roblox.Vector3.new(600, 300, 0) }
ctx.uis.InputBegan:Fire(middle, false)
ctx.uis.InputChanged:Fire({ UserInputType = roblox.Enum.UserInputType.MouseMovement, Position = roblox.Vector3.new(500, 300, 0) }, false)
assert(controller.peekOffset().Magnitude > 0, "existing PC middle-button look-around remains")
ctx.uis.InputEnded:Fire(middle, false)
rt:run(4)
local baseDistance = (camera.CFrame.Position - position).Magnitude

controller.zoom(0.3)
rt:run(1, 0.05)
local wheelDistance = (camera.CFrame.Position - position).Magnitude
assert(math.abs(wheelDistance - baseDistance) < 0.01, "距離を変える旧呼び出しは固定カメラに影響しない")
local s = table.clone(settings.get())
s.volume = 0
s.language = "en"
settings.Changed:Fire(s)
rt:run(1, 0.05)
assert(math.abs((camera.CFrame.Position - position).Magnitude - wheelDistance) < 0.01, "音量・言語の変更で距離が戻らない")
s.zoom = 0.8
settings.Changed:Fire(s)
rt:run(1, 0.05)
assert(math.abs((camera.CFrame.Position - position).Magnitude - baseDistance) < 0.01, "旧保存設定でも距離を変えない")

-- 解像度・横縦比にかかわらず表示する世界の縦横寸法は同じ。
for _, size in { roblox.Vector2.new(844, 390), roblox.Vector2.new(1024, 768), roblox.Vector2.new(2560, 1080), roblox.Vector2.new(1920, 1080) } do
	camera.ViewportSize = size
	rt:run(0.1, 0.05)
	local scale = math.tan(math.rad(camera.FieldOfView / 2)) / math.tan(math.rad(25))
	local visibleHeight = math.min(1, (size.X / size.Y) / (16 / 9))
	assert(math.abs(scale * visibleHeight - 1) < 0.0001, "同じ縦の世界範囲")
	local visibleWidth = math.min(1, (16 / 9) / (size.X / size.Y))
	assert(math.abs(scale * (size.X / size.Y) * visibleWidth - 16 / 9) < 0.0001, "同じ横の世界範囲")
	assert(math.abs((camera.CFrame.Position - position).Magnitude - baseDistance) < 0.01, "端末変更でも距離は固定")
end
local moved = position + roblox.Vector3.new(10, 0, 0)
root.CFrame = roblox.CFrame.new(moved)
rt:run(0.05, 0.05)
assert(camera.Focus.Position.X > 0 and camera.Focus.Position.X < 10, "短距離移動は瞬間移動せず補間する")
rt:run(1, 0.05)
assert((camera.Focus.Position - moved).Magnitude < 0.01, "追従はキャラクター位置へ収束する")
local far = moved + roblox.Vector3.new(200, 0, 0)
root.CFrame = roblox.CFrame.new(far)
rt:run(0.05, 0.05)
assert((camera.Focus.Position - far).Magnitude < 0.01, "長距離転送はすぐ追従する")

local stable = camera.CFrame.Position
rt:run(0.6, 0.05)
assert((camera.CFrame.Position - stable).Magnitude < 0.01, "stationary camera remains stable without shake")
local wall = roblox.Instance.new("Part")
wall.Name, wall.Anchored, wall.Size = "Wall", true, roblox.Vector3.new(12, 50, 2)
wall.CFrame = roblox.CFrame.new(far + roblox.Vector3.new(0, 20, 8))
wall.Parent = rt.workspace
rt.services.CollectionService.GetTagged = function(_, tag)
	return if tag == "CastleWall" then { wall } else {}
end
local decoration = roblox.Instance.new("Part")
decoration.Name, decoration.CanQuery, decoration.Parent = "StoneCoping", false, wall
rt:run(0.5, 0.05)
assert(
	math.abs(wall.LocalTransparencyModifier - 0.7) < 0.001 and math.abs(decoration.LocalTransparencyModifier - 0.7) < 0.001,
	"壁と装飾を一緒に透過する"
)
root.CFrame = roblox.CFrame.new(far + roblox.Vector3.new(200, 0, 0))
rt:run(0.5, 0.05)
assert(wall.LocalTransparencyModifier == 0 and decoration.LocalTransparencyModifier == 0, "通過後に壁と装飾の透過を戻す")
rt.services.CollectionService.GetTagged = function(_, tag)
	return if tag == "CameraOccluder" then { wall } else {}
end
root.CFrame = roblox.CFrame.new(far)
rt:run(0.5, 0.05)
assert(math.abs(wall.LocalTransparencyModifier - 0.7) < 0.001, "ルームの壁/梁もカメラを遮るとき透過")
root.CFrame = roblox.CFrame.new(far + roblox.Vector3.new(200, 0, 0))
rt:run(0.5, 0.05)
assert(wall.LocalTransparencyModifier == 0, "ルームの遮蔽物も通過後に復帰")
wall:SetAttribute("CameraCutaway", true)
local room = roblox.Instance.new("Folder")
room:SetAttribute("CameraCutawayRoom", true)
room.Parent = rt.workspace
wall.Parent = room
local beam = roblox.Instance.new("Part")
beam:SetAttribute("CameraCutaway", true)
beam.CFrame = roblox.CFrame.new(far + roblox.Vector3.new(40, 20, 0))
beam.Parent = room
root.CFrame = roblox.CFrame.new(far)
rt:run(0.5, 0.05)
assert(wall.LocalTransparencyModifier == 1, "室内天井はキャラクターを遮る間だけ切り開く")
assert(beam.LocalTransparencyModifier == 1, "同じ部屋の梁もまとめて切り開く")
root.CFrame = roblox.CFrame.new(far + roblox.Vector3.new(200, 0, 0))
rt:run(0.5, 0.05)
assert(wall.LocalTransparencyModifier == 0, "部屋を離れると天井も元に戻る")
assert(beam.LocalTransparencyModifier == 0, "部屋を離れると梁も元に戻る")
root.CFrame = roblox.CFrame.new(far)
rt:run(0.5, 0.05)
room:Destroy()
rt.services.CollectionService.GetTagged = function()
	return {}
end
rt:run(0.5, 0.05)
assert(#rt.errors == 0, "部屋を再構築しても透過中の旧天井/梁を参照しない: " .. table.concat(rt.errors, "\n"))
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS カメラ：追従・長距離転送・ズーム・設定独立・振動なし")
