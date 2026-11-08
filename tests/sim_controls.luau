--!strict
-- 4枠の入力、入力欄との競合、タッチの指の識別を通信内容で確認する。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local E = roblox.Enum
local touch = require("@lune/process").args[1] == "phone"

local function setup(touch)
	local rt = Runtime.new()
	rt:mountProject("battle.project.json")
	local rep = rt.game:GetService("ReplicatedStorage")
	local net = rt.requireInstance(rep.Shared.Net)
	net.setup()
	local player = rt:addPlayer("Controls")
	player:LoadCharacterAsync()
	local ctx = rt:createClient(player, { touch = touch })
	local controls = rt:require(ctx, rep.ClientCommon.Controls)
	local calls = {}
	net.event("UseSkill").OnServerEvent:Connect(function(_, slot, payload)
		table.insert(calls, { slot = slot, payload = payload })
	end)
	controls.start()
	net.event("SkillResult"):FireClient(player, { t = "loadout", actives = { "staff_fireball", "staff_ice", "gstaff_quake", "staff_purify" } })
	rt:run(0.6, 0.05)
	return rt, player, ctx, calls
end

if not touch then
	local rt, player, ctx, calls = setup(false)
	local skillBar = player:FindFirstChild("PlayerGui"):FindFirstChild("SkillBar")
	assert(skillBar and skillBar.DisplayOrder == 4, "SkillBar DisplayOrder is 4 so LobbyUi (DisplayOrder 5) stays above it")
	for _, keys in
		{
			{ E.KeyCode.One, E.KeyCode.Two, E.KeyCode.Three, E.KeyCode.Four },
			{ E.KeyCode.Q, E.KeyCode.E, E.KeyCode.R, E.KeyCode.F },
			{ E.KeyCode.ButtonL1, E.KeyCode.ButtonR1, E.KeyCode.ButtonL2, E.KeyCode.ButtonR2 },
		}
	do
		for slot, key in keys do
			rt:pressKey(key)
			rt:run(0.6, 0.05)
			assert(calls[#calls].slot == slot, "キーと4枠が対応する")
		end
	end
	-- 左・右クリック（離す）で技1・2、長押しで技3・4（2026-10-08 ユーザー指示）
	for slot, button in { E.UserInputType.MouseButton1, E.UserInputType.MouseButton2 } do
		local input = { UserInputType = button, KeyCode = E.KeyCode.Unknown }
		local before = #calls
		ctx.uis.InputBegan:Fire(input, false)
		rt:run(0.1, 0.05)
		assert(#calls == before, "押した瞬間には出さない（長押しかどうかを待つ）")
		ctx.uis.InputEnded:Fire(input, false)
		rt:run(0.6, 0.05)
		assert(calls[#calls].slot == slot, "左・右クリックで技1・2")
		ctx.uis.InputBegan:Fire(input, false)
		rt:run(0.6, 0.05)
		assert(calls[#calls].slot == slot + 2, "左・右の長押しで技3・4")
		local n = #calls
		ctx.uis.InputEnded:Fire(input, false)
		rt:run(0.6, 0.05)
		assert(#calls == n, "長押しで出した後、離しても技1・2は出ない")
	end
	-- マウスの「戻る」サイドボタン（Roblox が出すのは KeyCode.MouseBackButton だけ）→ 技3
	local beforeSide = #calls
	ctx.uis.InputBegan:Fire({ UserInputType = E.UserInputType.None, KeyCode = E.KeyCode.MouseBackButton }, false)
	rt:run(0.6, 0.05)
	assert(#calls == beforeSide, "マウスの戻るボタンでは技を出さない")
	local count = #calls
	rt:pressKey(E.KeyCode.Five)
	ctx.uis.InputBegan:Fire({ UserInputType = E.UserInputType.MouseButton1, KeyCode = E.KeyCode.Unknown }, true)
	ctx.uis.InputEnded:Fire({ UserInputType = E.UserInputType.MouseButton1, KeyCode = E.KeyCode.Unknown }, true)
	rt:run(0.6, 0.05)
	assert(#calls == count, "5枠目とGUIが処理したクリックは発動しない")
	local input = { KeyCode = E.KeyCode.Up, UserInputType = E.UserInputType.Keyboard }
	ctx.uis.InputBegan:Fire(input, false)
	rt:run(0.2, 0.05)
	assert(player.Character.Humanoid:GetAttribute("__simMoveDirection").Z < -0.9, "矢印キーで北へ移動")
	ctx.uis.InputEnded:Fire(input, false)
	rt:run(0.2, 0.05)
	assert(player.Character.Humanoid:GetAttribute("__simMoveDirection").Magnitude == 0, "離すと停止")
	local box = roblox.Instance.new("TextBox")
	box.Parent = player:FindFirstChild("PlayerGui")
	rt:setFocus(box, true)
	rt:pressKey(E.KeyCode.Q)
	ctx.uis.InputBegan:Fire(input, false)
	rt:run(0.6, 0.05)
	assert(#calls == count and player.Character.Humanoid:GetAttribute("__simMoveDirection").Magnitude == 0, "文字入力中は技と矢印移動を抑止")
	rt:setFocus(box, false)
	ctx.uis.TouchEnabled = true
	rt:run(0.2, 0.05)
	assert(player.Character.Humanoid.AutoRotate == false, "タッチ対応PCもマウスの方向を向く")
	assert(#rt.errors == 0, "PC入力の実行エラーなし: " .. tostring(rt.errors[1]))
else
	local rt, player, ctx, calls = setup(true)
	local gui = player:FindFirstChild("PlayerGui")
	local bar = gui:FindFirstChild("SkillBar")
	local button = bar:FindFirstChild("Skill1", true)
	assert(button and not bar:FindFirstChild("Skill5", true), "スマホも4ボタン")
	local finger = { UserInputType = E.UserInputType.Touch, Position = roblox.Vector3.new(600, 300, 0) }
	button.InputBegan:Fire(finger)
	rt:run(0.2, 0.05)
	assert(#calls == 0 and rt.workspace:FindFirstChild("AimLine"), "飛び道具も押している間に照準線を表示")
	do
		-- 2026-10-20 会社：照準の線はその技の射程いっぱいまで伸ばす（射程の6割の位置で止めない）
		local line = rt.workspace:FindFirstChild("AimLine")
		local weapon = rt.requireInstance(rt.game.ReplicatedStorage.Shared.Data.Weapons).byId[player:GetAttribute("__simFirstSkill") or ""]
		if weapon then
			assert(math.abs(line.Size.Z - weapon.range) < 1, "照準の線は射程いっぱい")
		else
			assert(line.Size.Z > 8, "照準の線が出ている")
		end
	end
	local other = { UserInputType = E.UserInputType.Touch, Position = roblox.Vector3.new(50, 100, 0) }
	ctx.uis.InputChanged:Fire(other)
	ctx.uis.InputEnded:Fire(other)
	rt:run(0.2, 0.05)
	assert(#calls == 0, "移動用の別の指を離しても技が出ない")
	finger.Position = roblox.Vector3.new(720, 300, 0)
	ctx.uis.InputChanged:Fire(finger)
	ctx.uis.InputEnded:Fire(finger)
	rt:run(0.6, 0.05)
	assert(#calls == 1 and calls[1].slot == 1 and calls[1].payload.dir.X > 0.9, "同じ指を右へドラッグして離すと右へ発動")
	assert(not rt.workspace:FindFirstChild("AimLine") and not rt.workspace:FindFirstChild("AimIndicator"), "照準を片付ける")
	button.InputBegan:Fire(finger)
	ctx.uis.InputEnded:Fire(finger)
	rt:run(0.6, 0.05)
	assert(#calls == 2, "短いタップでも発動する")
	assert(#rt.errors == 0, "タッチ入力の実行エラーなし")
end
print("✓ 4枠入力・矢印移動・タッチ照準のテスト OK")
