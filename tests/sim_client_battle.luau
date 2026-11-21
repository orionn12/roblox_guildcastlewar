-- クライアントの統合テスト：lune run tests/sim_client_battle.luau
-- サーバーとクライアント（1人分）を模擬環境で同時に動かし、画面の組み立て・イベントの受信・
-- 入力（キー・ボタン）でエラーが出ないかを確かめる。見た目の良し悪しは Studio で確認する。
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")

local Enum = roblox.Enum
local failures = {}
local function check(cond, msg)
	if not cond then
		table.insert(failures, msg)
	end
end

local function descendants(root, className)
	local list = {}
	for _, d in root:GetDescendants() do
		if d.ClassName == className then
			table.insert(list, d)
		end
	end
	return list
end

local function findText(root, pattern)
	for _, d in root:GetDescendants() do
		if (d.ClassName == "TextLabel" or d.ClassName == "TextButton") and string.find(d.Text, pattern, 1, true) then
			return d
		end
	end
	return nil
end

local function report(rt, name)
	for i, e in rt.errors do
		if i <= 5 then
			print(`[{name}] ERROR:`, e)
		end
	end
	check(#rt.errors == 0, `{name}: 実行時エラー {#rt.errors} 件`)
end

-- 戦場 ----------------------------------------------------------------------
do
	math.randomseed(4242)
	local rt = Runtime.new()
	rt:mountProject("battle.project.json")
	local Config = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Config"))
	-- 城の拡張で歩行確認が長くなる。結果検査の前に試合を終わらせない。
	Config.Match.DurationSeconds = 180
	rt:runServerScript("Battle")
	rt:run(1)
	local ctx
	local alice = rt:addPlayer("Alice", function(p)
		ctx = rt:createClient(p)
	end)
	rt:runClientScript(ctx, "StarterPlayerScripts.BattleClient")
	rt:run(15)

	local gui = ctx.playerGui
	for _, name in { "Hud", "SkillBar", "Minimap" } do
		check(gui:FindFirstChild(name) ~= nil, `戦場: {name} の画面がない`)
	end
	local skillBar = gui:FindFirstChild("SkillBar")
	local skills = 0
	if skillBar then
		for _, d in skillBar:GetDescendants() do
			if d.ClassName == "TextButton" and string.sub(d.Name, 1, 5) == "Skill" then
				skills += 1
			end
		end
	end
	check(skills == 4, `戦場: 技ボタンが 4 つない（{skills}）`)
	-- 初戦の説明は実際に閉じてから戦闘操作へ進む。窓の背後へキーを通さない。
	local help = gui:FindFirstChild("HelpModal", true)
	check(help ~= nil, "戦場: 初めての大戦で操作ガイドが最初に開かない")
	if help then
		local closeHelp = findText(help, "閉じる")
		check(closeHelp ~= nil, "戦場: 初戦の説明を閉じられる")
		if closeHelp then
			rt:click(closeHelp)
			rt:run(0.2)
		end
	end
	-- PC：技ボタンにマウスを乗せると説明が出る
	local skill1 = skillBar and skillBar:FindFirstChild("Skill1", true)
	if skill1 then
		skill1.MouseEnter:Fire()
		rt:run(0.1)
		local tip = skillBar:FindFirstChild("SkillTooltip", true)
		if tip then
			local viewport = rt.workspace.CurrentCamera.ViewportSize
			local half = tip.Size.X.Offset / 2
			check(tip.TextSize >= 20, "PC skill description is readable")
			check(tip.Position.X.Offset - half >= 8 and tip.Position.X.Offset + half <= viewport.X - 8, "Enlarged tooltip stays within both screen edges")
		end
		check(tip ~= nil and tip.Visible and string.find(tip.Text, "CT", 1, true) ~= nil, "戦場: 技の説明が出ない")
		skill1.MouseLeave:Fire()
		rt:run(0.1)
		check(tip == nil or not tip.Visible, "戦場: 技の説明が消えない")
	end
	-- 定型文チャット：💬 → 「集まれ！」。味方にだけ届き、告知欄に出る。続けて押しても 2 秒は送られない
	local quickGui = gui:FindFirstChild("QuickChat")
	local quickButton = gui:FindFirstChild("QuickChatButton", true)
	check(quickButton ~= nil, "戦場: 定型文チャットのボタンがない")
	if quickButton then
		local before = #rt.chatSends
		for _ = 1, 2 do
			rt:click(quickButton)
			rt:run(0.2)
			local menu = quickGui:FindFirstChild("QuickMenu")
			local first = menu and menu:FindFirstChild("Quick1")
			check(first ~= nil, "戦場: 定型文の一覧が開かない")
			if first then
				rt:click(first)
				rt:run(0.3)
			end
		end
		check(#rt.chatSends - before == 1, `戦場: 定型文の送信回数が制限されていない（{#rt.chatSends - before}）`)
		local sent = rt.chatSends[#rt.chatSends]
		check(
			sent and sent.channel:GetAttribute("ChatDestination") == "team" and sent.text == "集まれ！",
			"戦場: 定型文を標準の味方チャットへ送る"
		)
	end
	-- 頭上のギルド札（味方は◆、敵は×）
	-- （模擬環境では DescendantAdded が発火しないため、後から出た bot の札の印までは確かめられない）
	local allyTags, tagsTotal = 0, 0
	local iconsOk = false
	for _, d in rt.workspace:GetDescendants() do
		if d.ClassName == "BillboardGui" and d.Name == "GuildTag" then
			tagsTotal += 1
			local side = d:FindFirstChild("Plate") and d.Plate:FindFirstChild("Side")
			if side and side.Text == "◆" then
				allyTags += 1
			end
			local jobLabel = d:FindFirstChild("Plate") and d.Plate:FindFirstChild("Job")
			local markLabel = d:FindFirstChild("Plate") and d.Plate:FindFirstChild("Mark")
			local plate = d:FindFirstChild("Plate")
			-- ギルドの画像＝そのギルドの図柄と色（#180）。画像を登録していれば MarkImage
			local guildImage = (markLabel and markLabel:FindFirstChild("MarkBack") and markLabel.Text ~= "") or (plate and plate:FindFirstChild("MarkImage"))
			if jobLabel and (jobLabel.Text ~= "" or jobLabel:FindFirstChild("MageMark")) and guildImage then
				iconsOk = true
				check(not jobLabel:FindFirstChild("Illustration"), "戦場: 職業のマークが描かれない立体の絵になっていない")
				check(
					markLabel and not markLabel:FindFirstChild("Illustration"),
					"戦場: ギルドの画像が全ギルド共通の盾の絵になっていない"
				)
				check(plate and not plate:FindFirstChild("GuildName"), "戦場: 頭上に重複するギルド名がない")
				-- 11/21ユーザー指摘：旗が右へ寄ってHPゲージ・キャラと左右がそろわない
				check(d.Size.X.Offset == d.Size.Y.Offset, `戦場: 頭上の札は旗と同じ真四角（{d.Size.X.Offset}×{d.Size.Y.Offset}）`)
				check(markLabel.AnchorPoint.X == 0.5 and markLabel.Position.X.Scale == 0.5, "戦場: 旗は札の左右の中央")
				check(
					jobLabel.AnchorPoint.X == 1 and jobLabel.AnchorPoint.Y == 1 and math.abs(jobLabel.Size.X.Scale - 0.55) < 1e-4,
					"戦場: 職業の印は旗の右下の角・大きさは従来どおり"
				)
			end
		end
	end
	check(allyTags >= 1, "戦場: 自分の頭上のギルド札に味方の印がない")
	check(tagsTotal >= 2, `戦場: 敵（練習兵）にもギルド札が付いていない（{tagsTotal}）`)
	check(iconsOk, "戦場: 頭上にギルドマークと職業マークが表示されている")

	-- 城の中を歩く（スタート無敵エリアを出て城内へ進み、ミニマップを描く）
	local MapGeometry = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("MapGeometry"))
	local dims = {
		width = Config.Map.Width,
		height = Config.Map.Height,
		cellSize = Config.Map.CellSize,
		startDepth = Config.Map.StartDepth,
		plazaDepth = Config.Map.PlazaDepth,
	}
	-- 移動の見張りに掛からない速さ（0.3 秒に 4 スタッド）で少しずつ動かす
	for _, cell in { { 1, 1 }, { 2, 2 }, { 3, 3 }, { 4, 4 } } do
		local x, z = MapGeometry.cellCenter(dims, cell[1], cell[2])
		for _ = 1, 40 do
			local c = alice.Character
			local root = c and c:FindFirstChild("HumanoidRootPart")
			if not root then
				break
			end
			local pos = root.CFrame.Position
			local to = roblox.Vector3.new(x, pos.Y, z)
			local d = to - pos
			if d.Magnitude < 1 then
				break
			end
			local step = if d.Magnitude > 4 then d.Unit * 4 else d
			root.CFrame = roblox.CFrame.new(pos + step)
			rt:run(0.3, 0.1)
		end
	end

	-- 象徴の前へ移動して技をキーで使う・ピン・ボタンを押す
	local match = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Battle"):FindFirstChild("MatchService"))
	local _, built = match.getMap()
	local combat = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("CombatService"))
	combat.graceMovement(alice.Character, 30)
	alice.Character:PivotTo(roblox.CFrame.lookAt(built.symbolPosition + roblox.Vector3.new(0, 0, 5), built.symbolPosition))

	local keys = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four }
	local requestedSlots = {}
	rt.game:GetService("ReplicatedStorage").Remotes.UseSkill.OnServerEvent:Connect(function(sender, slot)
		if sender == alice then
			requestedSlots[slot] = true
		end
	end)
	local sawPinPointer = false
	for i = 1, 120 do
		rt:pressKey(keys[(i % #keys) + 1])
		if i % 20 == 0 then
			rt:pressKey(Enum.KeyCode.G)
			rt:run(0.2, 0.1)
			local minimapGui = gui:FindFirstChild("Minimap")
			if minimapGui and minimapGui:FindFirstChild("PinPointer", true) then
				sawPinPointer = true
			end
		end
		if i % 15 == 0 and skillBar then
			local b = skillBar:FindFirstChild("Skill1", true)
			if b then
				local began = b.InputBegan
				began:Fire({ UserInputType = Enum.UserInputType.MouseButton1, Position = roblox.Vector3.new(0, 0, 0) })
			end
		end
		rt:run(0.5, 0.1)
	end
	-- C-42 オフスクリーンピンポインターの生成確認
	check(sawPinPointer, "戦場: 味方のピンのポインターを生成する")

	-- C-47 カメラコントローラーのスムーズズーム・カメラシェイクの検証
	local CameraController = rt:require(
		ctx,
		rt.game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts"):FindFirstChild("BattleClient"):FindFirstChild("CameraController")
	)
	CameraController.zoom(0.2)
	rt:run(0.5, 0.1)

	-- C-49 味方ギルドメンバーヘルスフレーム（AllyFrames）の検証
	local myGuild = alice:GetAttribute("GuildId")
	local charlie = rt:addPlayer("Charlie")
	charlie:LoadCharacterAsync()
	charlie:SetAttribute("GuildId", myGuild)
	charlie:SetAttribute("Job", "healer")
	rt:run(0.5, 0.1)
	local allyFrame = gui.Hud:FindFirstChild("AllyFrames", true)
	check(allyFrame ~= nil and allyFrame.Visible, "戦場: 味方ヘルスフレーム（AllyFrames）が表示されていない")
	check(findText(allyFrame, "Charlie") ~= nil, "戦場: 味方フレームに Charlie の名前がない")
	for _, item in { { "warrior", "⚔️" }, { "scout", "🗡️" }, { "archer", "🏹" }, { "mage", "🔮" }, { "healer", "💚" } } do
		charlie:SetAttribute("Job", item[1])
		rt:run(0.5, 0.1)
		check(findText(allyFrame, item[2]) ~= nil, `戦場: {item[1]} の職業アイコンが戦士になっている`)
	end

	-- C-55 味方フレームのタップによる注視テスト
	local charlieLabel = findText(allyFrame, "Charlie")
	local charlieCard = charlieLabel and charlieLabel.Parent
	local tapBtn = charlieCard and charlieCard:FindFirstChildOfClass("TextButton")
	check(tapBtn ~= nil, "戦場: 味方カードにタップ用ボタンがない")
	if tapBtn then
		rt:click(tapBtn)
		rt:run(0.2)
		check(findText(ctx.playerGui, "注視") ~= nil, "戦場: 味方タップ時の注視トーストが出ていない")
	end

	-- C-63 味方死亡時の復活待機カウントダウン表示テスト
	local hum = charlie.Character and charlie.Character:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.Health = 0
		charlie:SetAttribute("RespawnAt", rt.workspace:GetServerTimeNow() + 8)
		rt:run(0.5, 0.1)
		check(findText(allyFrame, "復活まで") ~= nil, "戦場: 味方死亡時の復活待機秒数カウントダウンが表示されていない")
		charlie:SetAttribute("RespawnAt", nil)
	end

	-- 味方の並びが変わった後のタップ：押した枠にいま出ている味方を見る（枠を作ったときの味方ではない）
	charlie:SetAttribute("GuildId", "OTHER_GUILD")
	local dana = rt:addPlayer("Dana")
	dana:LoadCharacterAsync()
	dana:SetAttribute("GuildId", myGuild)
	rt:run(0.5, 0.1)
	local danaLabel = findText(allyFrame, "Dana")
	local danaBtn = danaLabel and danaLabel.Parent and danaLabel.Parent:FindFirstChildOfClass("TextButton")
	check(danaBtn ~= nil, "戦場: 入れ替わった味方（Dana）のカードがない")
	if danaBtn then
		rt:click(danaBtn)
		rt:run(0.2)
		local focusedDana = false
		for _, d in ctx.playerGui:GetDescendants() do
			if d.ClassName == "TextLabel" and string.find(d.Text, "注視", 1, true) and string.find(d.Text, "Dana", 1, true) then
				focusedDana = true
			end
		end
		check(focusedDana, "戦場: 入れ替わった後のタップで、いま出ている味方（Dana）を注視していない")
	end
	charlie:SetAttribute("GuildId", myGuild)
	rt:run(0.5, 0.1)

	-- C-65 象徴の危機の知らせ（サーバーの Feed の toast）が、画面に文言として出る
	local Net = rt.requireInstance(rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared"):FindFirstChild("Net"))
	local deadline = rt.workspace:GetServerTimeNow() + 30
	Net.event("SkillResult"):FireClient(alice, { t = "cooldown", slot = 1, readyAt = deadline, castUntil = deadline })
	Net.event("Fx")
		:FireAllClients({ t = "cast", model = alice.Character, pos = built.symbolPosition, radius = 8, duration = 30, guild = alice:GetAttribute("GuildId") })
	rt:run(0.1)
	local castingBar = skillBar:FindFirstChild("CastBar", true)
	check(castingBar and castingBar.Visible, "cast progress appears during casting")
	check(alice.Character:FindFirstChild("CastProgress", true) ~= nil, "world cast progress appears")
	Net.event("SkillResult"):FireClient(alice, { t = "castInterrupted" })
	Net.event("Fx"):FireAllClients({ t = "castInterrupted", model = alice.Character })
	rt:run(0.1)
	check(castingBar and not castingBar.Visible, "interruption immediately hides cast progress")
	check(alice.Character:FindFirstChild("CastProgress", true) == nil, "interruption removes the world cast progress")
	Net.event("Feed"):FireClient(alice, { t = "toast", message = "skill.cooldown", kind = "error" })
	rt:run(0.2)
	check(findText(ctx.playerGui, "クールタイム中") ~= nil, "戦場: 象徴の危機の知らせ（toast）が画面に出ない")

	-- 自分の撃破かどうかは ID で見分ける：表示名が同じ別の人の撃破で「撃破！」を出さない
	do
		local bannerLabel = gui.Hud:FindFirstChild("Banner", true)
		check(bannerLabel ~= nil, "戦場: バナーの部品（Banner）がない")
		if bannerLabel then
			bannerLabel.Text = ""
			Net.event("Feed"):FireClient(alice, {
				t = "kill",
				killer = alice.DisplayName,
				killerId = alice.UserId + 100000,
				victim = "Someone",
				streak = 1,
				victimStreak = 0,
				assists = 0,
			})
			rt:run(0.2)
			check(bannerLabel.Text == "", `戦場: 同じ表示名の別の人の撃破で自分の撃破のバナーが出た（{bannerLabel.Text}）`)
			Net.event("Feed"):FireClient(alice, {
				t = "kill",
				killer = alice.DisplayName,
				killerId = alice.UserId,
				victim = "Someone",
				streak = 1,
				victimStreak = 0,
				assists = 0,
			})
			rt:run(0.2)
			check(string.find(bannerLabel.Text, "撃破", 1, true) ~= nil, `戦場: 自分の撃破でバナーが出ない（{bannerLabel.Text}）`)
		end
	end

	-- C-53 城主防衛進行度ゲージ（HoldBar）の確認
	local holdBar = gui.Hud:FindFirstChild("HoldBar", true)
	check(holdBar == nil, "removed defense meter stays absent")

	-- C-59: キルフィード敵味方識別表示の検証
	local feedList = gui:FindFirstChild("Hud") and gui.Hud:FindFirstChild("FeedList", true)
	check(feedList ~= nil, "戦場: キルフィード枠（FeedList）が存在する")
	local minimap = gui:FindFirstChild("Minimap")
	local cells = if minimap then #descendants(minimap, "Frame") else 0
	check(cells > 10, `戦場: ミニマップが描かれていない（{cells}）`)
	check(minimap:FindFirstChild("MinimapZoomButton", true) == nil, "removed zoom button stays absent")
	check(minimap:FindFirstChild("MinimapLegendButton", true) == nil, "removed legend button stays absent")

	-- 残り時間と城主は画面の一番上の帯の右端（2026-10-08 ユーザー指示）。象徴のHPは HUD に出さない
	do
		local top = gui:FindFirstChild("HudTop")
		check(top ~= nil, "戦場: 上の帯の画面（HudTop）がない")
		local status = top and top:FindFirstChild("MatchStatus")
		check(status ~= nil and status.AnchorPoint.X == 1 and status.Position.X.Scale == 1, "戦場: 残り時間のパネルが右端にない")
		local timer = status and status:FindFirstChild("Timer")
		check(
			timer ~= nil and string.match(timer.Text, "^%d+:%d%d$") ~= nil,
			`戦場: 残り時間が「分:秒」で出ていない（{timer and timer.Text}）`
		)
		check(status ~= nil and findText(status, "城主") ~= nil, "戦場: 城主の表示が残り時間のパネルにない")
		local hud = gui:FindFirstChild("Hud")
		local symbolOnHud = false
		for _, d in (if hud then hud:GetDescendants() else {}) do
			if d:IsA("TextLabel") and string.match(d.Text, "象徴%s*%d+%s*/%s*%d+") then
				symbolOnHud = true
			end
		end
		check(not symbolOnHud, "戦場: 画面に象徴のHPが残っている")
		-- 自分の HP は自分のキャラの頭の上（2026-10-08 ユーザー指示）
		local selfHp = gui:FindFirstChild("SelfHpBar")
		check(
			selfHp ~= nil and selfHp.Adornee ~= nil and selfHp.Adornee:IsDescendantOf(alice.Character),
			"戦場: 自分の HP がキャラの頭の上にない"
		)
		check(selfHp ~= nil and findText(selfHp, "/") ~= nil, "戦場: 自分の HP の数字がない")
		local skillBar2 = gui:FindFirstChild("SkillBar")
		local s1 = skillBar2 and skillBar2:FindFirstChild("Skill1", true)
		check(s1 ~= nil and s1.AnchorPoint.X == 1 and s1.Position.X.Scale == 1, "戦場: 技ボタンが右下にない")
	end
	-- C-67: 操作ガイドボタン（HelpButton）とモーダル開閉の検証
	local helpBtn = gui:FindFirstChild("HudTop") and gui.HudTop:FindFirstChild("HelpButton", true)
	check(helpBtn ~= nil, "戦場: 操作ガイドボタン（HelpButton）が存在しない")
	if helpBtn then
		-- 初回表示は技の検査前に確認・閉鎖済み。ここでは再度の開閉を確認する。
		rt:click(helpBtn)
		rt:run(0.2)
		local helpModal = gui:FindFirstChild("Hud") and gui.Hud:FindFirstChild("HelpModal", true)
		check(helpModal ~= nil, "戦場: 操作ガイドモーダル（HelpModal）が開かない")
		check(findText(helpModal, "操作ガイド") ~= nil, "戦場: 操作ガイドモーダルにタイトルがない")
		rt:click(helpBtn)
		rt:run(0.2)
		local closedModal = gui:FindFirstChild("Hud") and gui.Hud:FindFirstChild("HelpModal", true)
		check(closedModal == nil, "戦場: 操作ガイドモーダルが閉じない")
	end

	-- C-69: 定型文チャット（QuickChat）ボタンとメニュー送信の検証
	local qcBtn = ctx.playerGui:FindFirstChild("QuickChatButton", true)
	check(qcBtn ~= nil, "戦場: 定型文チャットボタン（QuickChatButton）が存在しない")
	if qcBtn then
		rt:click(qcBtn)
		rt:run(0.2)
		local menu = ctx.playerGui:FindFirstChild("QuickMenu", true)
		check(menu ~= nil, "戦場: 定型文メニュー（QuickMenu）が開かない")
		local q1 = menu and menu:FindFirstChild("Quick1", true)
		check(q1 ~= nil, "戦場: 定型文1ボタン（Quick1）が存在しない")
		if q1 then
			rt:click(q1)
			rt:run(0.2)
			local closedMenu = ctx.playerGui:FindFirstChild("QuickMenu", true)
			check(closedMenu == nil, "戦場: 定型文送信後にメニューが閉じない")
		end
	end

	-- C-75: 象徴破壊演出（CaptureFlash）の検証
	local captureFlash = gui:FindFirstChild("Hud") and gui.Hud:FindFirstChild("CaptureFlash", true) :: Frame?
	check(captureFlash ~= nil, "戦場: 全画面象徴破壊フラッシュ（CaptureFlash）が存在しない")
	if captureFlash then
		check(captureFlash.ZIndex >= 40, "戦場: CaptureFlashのZIndexが不足している")
	end

	-- C-77: 倒れた時の生存味方観戦バー（SpectateBar）の検証
	local spectateBar = gui:FindFirstChild("Hud") and gui.Hud:FindFirstChild("SpectateBar", true) :: Frame?
	check(spectateBar ~= nil, "戦場: 観戦バー（SpectateBar）が存在しない")
	if spectateBar then
		local prevBtn = spectateBar:FindFirstChild("SpectatePrevBtn", true) :: TextButton?
		local nextBtn = spectateBar:FindFirstChild("SpectateNextBtn", true) :: TextButton?
		local textLabel = spectateBar:FindFirstChild("SpectateText", true) :: TextLabel?
		check(prevBtn == nil, "戦場: 不要な前の味方ボタンが残っている")
		check(nextBtn == nil, "戦場: 不要な次の味方ボタンが残っている")
		check(textLabel ~= nil, "戦場: 観戦バーに観戦先テキスト（SpectateText）がない")

		-- 死亡時の観戦バー表示と味方切り替え検証
		-- 11/20 基本HP300：守備兵に倒される時刻がずれ、この検査の途中で復活して体が入れ替わることがあった。
		-- 生きているAliceから始める（倒されていれば、サーバーの復活を待つ。最大60秒）。
		for _ = 1, 600 do
			local current = alice.Character and alice.Character:FindFirstChildOfClass("Humanoid")
			if current and current.Health > 0 then
				break
			end
			rt:run(0.1, 0.1)
		end
		local aHum = alice.Character and alice.Character:FindFirstChildOfClass("Humanoid")
		if aHum and textLabel then
			-- Keep two live allies for this isolated spectator-input check.
			for _, ally in { charlie, dana } do
				ally:SetAttribute("GuildId", myGuild)
				ally:LoadCharacterAsync()
				ally:SetAttribute("RespawnAt", 0)
			end
			local oldHealth = aHum.Health
			aHum.Health = 0
			alice:SetAttribute("RespawnAt", rt.workspace:GetServerTimeNow() + 10)
			rt:run(0.2, 0.1)
			check(spectateBar.Visible == true, "戦場: 死亡時に観戦バーが表示されない")
			check(
				string.find(textLabel.Text, "Charlie") ~= nil or string.find(textLabel.Text, "Dana") ~= nil,
				"戦場: 観戦バーに対象が表示されていない"
			)
			-- 職業は名前で出す（文言のキーのまま「job.mage」などと出さない）
			check(string.find(textLabel.Text, "job.", 1, true) == nil, `戦場: 観戦バーの職業が文言のキーのまま（{textLabel.Text}）`)
			local first = textLabel.Text
			-- 見ていない方の味方が倒れても、見ている味方はそのまま
			local watching = if string.find(first, "Charlie", 1, true) then "Charlie" else "Dana"
			local other = if watching == "Charlie" then dana else charlie
			local otherHum = other.Character and other.Character:FindFirstChildOfClass("Humanoid")
			if otherHum then
				local keep = otherHum.Health
				otherHum.Health = 0
				rt:run(0.2, 0.1)
				check(
					string.find(textLabel.Text, watching, 1, true) ~= nil,
					`戦場: ほかの味方が倒れたら観戦先が替わった（{textLabel.Text}）`
				)
				-- 前の死亡の復活が先に来て体が入れ替わっていたら、戻す必要はない（新しい体は満タン）。
				if otherHum.Parent then
					otherHum.Health = keep
				end
				rt:run(0.2, 0.1)
			end
			-- 復活復帰
			if aHum.Parent then
				aHum.Health = oldHealth
			end
			alice:SetAttribute("RespawnAt", 0)
			rt:run(0.2, 0.1)
			check(spectateBar.Visible == false, "戦場: 復活後に観戦バーが非表示に戻らない")
		end
	end

	-- 試合終了まで。結果の画面が出たかを見張る
	local sawResult = false
	for _ = 1, 360 do
		rt:run(0.5, 0.1)
		if findText(ctx.playerGui, "お金 +") then
			sawResult = true
			break
		end
	end
	check(sawResult, "戦場: 結果の画面が出ていない")
	rt:run(0.5, 0.1)
	local roomResult = gui:FindFirstChild("RoomResultButton", true)
	check(roomResult ~= nil, "Studio offers an explicit result preview after the return")
	if roomResult then
		rt:click(roomResult)
		rt:run(0.1)
	end
	check(findText(ctx.playerGui, "全員の成績") ~= nil, "戦場: 結果に全員の成績表がない")
	check(findText(ctx.playerGui, "活躍した人") ~= nil, "戦場: 結果に活躍した人のランキングがない（#110）")
	check(findText(ctx.playerGui, "表彰") == nil, "戦場: 結果に表彰タイトルがない")
	check(findText(ctx.playerGui, "MVP") == nil, "removed MVP award stays absent")
	-- C-57: リザルト詳細スタッツタブの検証
	local detailsTab = findText(ctx.playerGui, "詳細スタッツ")
	check(detailsTab ~= nil, "戦場: 結果画面に詳細スタッツタブがない")
	if detailsTab then
		rt:click(detailsTab)
		rt:run(0.2)
		check(findText(ctx.playerGui, "戦闘スタッツ内訳") ~= nil, "戦場: 詳細スタッツタブに戦闘スタッツ内訳がない")
		check(findText(ctx.playerGui, "K/D/A") ~= nil, "戦場: 詳細スタッツ表にK/D/A列がない")
		local summaryTab = findText(ctx.playerGui, "概要")
		if summaryTab then
			rt:click(summaryTab)
			rt:run(0.2)
			check(findText(ctx.playerGui, "全員の成績") ~= nil, "summary tab displays battle records")
		end
	end

	-- C-71: 結果画面のクイック帰還ボタンと閉じる・再表示ボタンの検証
	local leaveResultBtn = ctx.playerGui:FindFirstChild("LeaveResultBtn", true)
	check(leaveResultBtn ~= nil, "戦場: 結果画面にクイックロビー帰還ボタン（LeaveResultBtn）がない")
	local closeResultBtn = ctx.playerGui:FindFirstChild("CloseResultBtn", true)
	check(closeResultBtn ~= nil, "戦場: 結果画面に閉じるボタン（CloseResultBtn）がない")
	local reopenResultBtn = ctx.playerGui:FindFirstChild("ReopenResultBtn", true) :: TextButton?
	check(
		reopenResultBtn ~= nil and not reopenResultBtn.Visible,
		"戦場: 再表示ボタン（ReopenResultBtn）が初期状態で非表示になっていない"
	)
	if closeResultBtn and reopenResultBtn then
		rt:click(closeResultBtn)
		rt:run(0.2)
		check(reopenResultBtn.Visible == true, "戦場: 結果画面を閉じた後に再表示ボタンが表示されない")
		rt:click(reopenResultBtn)
		rt:run(0.2)
		check(reopenResultBtn.Visible == false, "戦場: 結果画面再表示後に再表示ボタンが非表示に戻らない")
	end
	local skillEvents = 0
	for _, f in rt:remoteFired("SkillResult") do
		if f.args[1].t == "cooldown" and f.to == alice then
			skillEvents += 1
		end
	end
	check(skillEvents > 0, `戦場: キー入力の技がサーバーで発動していない（{skillEvents}）`)
	for slot = 1, 4 do
		check(requestedSlots[slot] == true, `skill key {slot} reaches its server slot`)
	end
	check(requestedSlots[5] == nil and requestedSlots[6] == nil, "removed sixth skill is never requested")

	-- 見回し（試合の後の雑談ルームで。試合の時間の進みに影響しないよう最後に）：右ボタンでドラッグすると見ている位置がずれ、離すと少し後にキャラへ戻る
	do
		local cam = rt.workspace.CurrentCamera
		rt:run(0.3, 0.05)
		local before = cam.CFrame.Position
		local uis = rt.clientUis
		local press = { UserInputType = Enum.UserInputType.MouseButton3, Position = roblox.Vector3.new(640, 360, 0) }
		uis.InputBegan:Fire(press, false)
		uis.InputChanged:Fire({ UserInputType = Enum.UserInputType.MouseMovement, Position = roblox.Vector3.new(520, 360, 0) })
		rt:run(0.3, 0.05)
		local moved = cam.CFrame.Position
		-- 画面上の動きどおりに地面がずれる（カメラが近いので 120 ピクセルは約3スタッド。2026-10-22）
		check(moved.X - before.X > 1.5, `戦場: 右ドラッグで見ている位置が右へずれない（{math.floor(moved.X - before.X)}）`)
		uis.InputEnded:Fire(press)
		rt:run(2.2, 0.05)
		local back = cam.CFrame.Position
		check(math.abs(back.X - before.X) < 1, `戦場: 見回しを離した後にキャラへ戻らない（{math.floor(back.X - before.X)}）`)
	end

	-- 罠は自分のチームにだけ見える（設計書 4.4・#109）：サーバーは透明で置き、自分のチームの罠だけ画面で見える
	do
		local CollectionService = rt.services.CollectionService
		local function trap(guildId)
			local t = roblox.Instance.new("Part")
			t.Name = "Trap"
			t.Transparency = 1
			t:SetAttribute("Kind", "trap")
			t:SetAttribute("GuildId", guildId)
			t.Parent = rt.workspace
			CollectionService:AddTag(t, "Placeable")
			return t
		end
		local mine = trap(alice:GetAttribute("GuildId"))
		local enemy = trap("SOME_ENEMY_GUILD")
		rt:run(0.3, 0.05)
		check(mine.Transparency < 0.5, `戦場: 自分のチームの罠が見えない（{mine.Transparency}）`)
		check(enemy.Transparency == 1, `戦場: 敵の罠が見えている（{enemy.Transparency}）`)
		mine:Destroy()
		enemy:Destroy()
	end
	report(rt, "戦場")
	print(`戦場クライアント：技の発動 {skillEvents} 回、ミニマップの枠 {cells}、画面 {#gui:GetChildren()}`)
end

if #failures > 0 then
	print("\n✗ " .. table.concat(failures, "\n✗ "))
	process.exit(1)
end
print("\n✓ 戦場クライアントの統合テスト OK")
