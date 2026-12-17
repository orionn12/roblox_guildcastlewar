--!strict
-- 本番戦場とStudio内プレビューが同じクライアントを使う。
local Bootstrap = {}
local started = false
function Bootstrap.start()
	if started then
		return
	end
	started = true
	local common = game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon")
	require(common.TravelScreen).start()
	require(common.Music).start("battle")
	require(common.Fx).start()
	require(script.Parent.CameraController).start()
	require(script.Parent.Minimap).start()
	require(script.Parent.Hud).start()
	require(script.Parent.GuildTags).start()
	require(script.Parent.QuickChat).start()
	require(script.Parent.ChatSetup).start()
	require(script.Parent.SymbolPointer).start()
	require(script.Parent.SymbolShatter).start()
	local controls = require(common.Controls)
	controls.start()
	controls.setEnabled(true)
	require(script.Parent.DebugPanel).start()
end
return Bootstrap
