--!strict
local Runtime = require("./sim/Runtime")
local roblox = require("@lune/roblox")
local phone = require("@lune/process").args[1] == "phone"
do
	local rt = Runtime.new()
	rt:mountProject("lobby.project.json")
	rt:runServerScript("Lobby")
	local p = rt:addPlayer("Viewer")
	rt:run(1)
	assert(rt:invokeServer("LobbyRequest", p, "chooseStarter", "warrior").ok, "choose a starter before opening settings")
	assert(rt:invokeServer("LobbyRequest", p, "tutorialDone").ok, "dismiss the tutorial before opening settings")
	local ctx = rt:createClient(p, { touch = phone })
	rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
	rt:run(1)
	local lighting = rt.game:GetService("Lighting")
	local bloom = lighting.WorldBloom
	assert(bloom.Enabled and math.abs(bloom.Intensity - (if phone then 0.1 else 0.24)) < 1e-6, "phone retains weaker bloom after the castle lighting refresh")
	assert(math.abs(lighting.WorldFocus.FarIntensity - (if phone then 0.025 else 0.12)) < 1e-6, "phone has weaker blur")
	local vignette = ctx.playerGui.WorldVignette
	assert(#vignette:GetChildren() == 4 and vignette.Enabled == not phone, "スマホでは左右の暗い帯を出さず、PCの周辺効果は維持")
	local settings = roblox.Instance.new("ProximityPrompt")
	settings:SetAttribute("Opens", "settings")
	ctx.prompt:Fire(settings)
	rt:run(0.1)
	local toggle = ctx.playerGui:FindFirstChild("PostEffectsToggle", true)
	assert(toggle, "setting can disable the effects")
	rt:click(toggle)
	rt:run(1)
	assert(
		not bloom.Enabled and not lighting.WorldWarmth.Enabled and not lighting.WorldFocus.Enabled and not vignette.Enabled,
		"all effects disabled immediately"
	)
	local store = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.PlayerStore)
	assert(store.get(p).settings.postEffects == false, "disabled setting persists")
	assert(not rt.workspace.Lobby:FindFirstChild("NewbieRoute"), "Unwanted floor arrows stay hidden")
	local guide = ctx.playerGui:FindFirstChild("RouteGuideToggle", true)
	assert(guide, "route guide can be disabled")
	rt:click(guide)
	rt:run(1.5)
	assert(not rt.workspace.Lobby:FindFirstChild("NewbieRoute") and not store.get(p).settings.routeGuide, "route disappears and setting persists")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end
print("✓ PC/スマホの画面効果・弱化・設定解除・保存 OK")
