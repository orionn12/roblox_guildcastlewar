-- クライアントの統合テスト：lune run tests/sim_client_lobby.luau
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

-- ロビー --------------------------------------------------------------------
do
	math.randomseed(99)
	local rt = Runtime.new()
	rt:mountProject("lobby.project.json")
	rt:runServerScript("Lobby")
	rt:run(1)
	local ctx
	local bob = rt:addPlayer("Bob", function(p)
		ctx = rt:createClient(p)
	end)
	rt:runClientScript(ctx, "StarterPlayerScripts.LobbyClient")
	rt:run(5)
	local gui = ctx.playerGui
	local ui = gui:FindFirstChild("LobbyUi")
	check(ui ~= nil, "ロビー: 画面がない")
	-- 最初の職業選び（5 職）→ マジシャンを押す
	check(ui ~= nil and findText(ui, "最初の職業を選ぼう") ~= nil, "ロビー: 最初の職業選びが出ていない")
	check(ui ~= nil and findText(ui, "×") == nil, "ロビー: 必須の初期職業選択を閉じて行き詰まらない")
	local mage = ui and findText(ui, "マジシャン")
	check(mage ~= nil, "ロビー: 職業の候補にマジシャンがない")
	if mage then
		rt:click(mage.Parent)
		rt:run(2)
	end
	local chosen = rt:invokeServer("LobbyRequest", bob, "getState")
	check(chosen and chosen.profile.starterChosen and chosen.profile.job == "mage", "ロビー: 画面から最初の職業を選べていない")
	local gift = ui and ui:FindFirstChild("GiftAccept", true)
	check(gift ~= nil, "ロビー: ようこその前に新規特典を表示")
	if gift then
		rt:click(gift)
		rt:run(0.5)
	end
	check(ui ~= nil and findText(ui, "ようこそ") ~= nil, "ロビー: 初回の案内が出ていない")
	-- 初回案内からそのまま戦場の参加先へ進む。
	local start = ui and findText(ui, "戦場への参加先を選ぶ")
	check(start ~= nil, "ロビー: 初回案内に戦場への導線がある")
	if start then
		rt:click(start)
		rt:run(1)
	end
	check(ui and ui:FindFirstChild("SortieButton", true) ~= nil, "ロビー: 初回案内の後に出撃できる掲示板が開く")

	-- 施設を順に開いて、中のボタンを片っ端から押す（閉じるボタン以外）
	local prompt = roblox.Instance.new("ProximityPrompt")
	local clicked = 0
	for round = 1, 2 do
		for _, opens in { "board", "loadout", "gacha", "exchange", "guild", "profile" } do
			prompt:SetAttribute("Opens", opens)
			ctx.prompt:Fire(prompt)
			rt:run(1)
			local shade = ui and ui:FindFirstChild("Shade")
			check(shade ~= nil, `ロビー: {opens} の窓が開かない`)
			if shade then
				local buttons = {}
				for _, d in shade:GetDescendants() do
					if d.ClassName == "TextButton" and d.Text ~= "×" and d.Text ~= "" then
						table.insert(buttons, d)
					end
				end
				for i, b in buttons do
					if i <= 12 then
						local ok = pcall(function()
							return b.Parent
						end)
						if ok and b.Parent then
							rt:click(b)
							clicked += 1
							rt:run(0.4)
						end
					end
				end
			end
			_ = round
		end
	end
	-- ギルドを作る（入力欄に書いて「作る」）
	prompt:SetAttribute("Opens", "guild")
	ctx.prompt:Fire(prompt)
	rt:run(1)
	local createTab = ui and ui:FindFirstChild("GuildTab_create", true)
	if createTab then
		rt:click(createTab)
		rt:run(0.3)
	end
	local shade = ui and ui:FindFirstChild("Shade")
	if shade then
		local nameBox = nil
		for _, b in descendants(shade, "TextBox") do
			if string.find(b.PlaceholderText, "ギルド名", 1, true) then
				nameBox = b
			end
		end
		check(nameBox ~= nil, "ロビー: ギルド名の入力欄がない")
		if nameBox then
			nameBox.Text = "シミュ団"
			local make = shade:FindFirstChild("CreateGuildButton", true)
			if make then
				rt:click(make)
				local yes = ctx.playerGui:FindFirstChild("ConfirmYes", true)
				check(yes ~= nil, "ロビー: 作成前に確認が出る")
				if yes then
					rt:click(yes)
				end
				rt:run(2)
				local accept = ui:FindFirstChild("GiftAccept", true)
				if accept then
					rt:click(accept)
				end
				rt:run(0.5)
			end
		end
	end
	local toasts = ctx.playerGui:FindFirstChild("Toasts")
	if toasts then
		for _, d in toasts:GetDescendants() do
			if d.ClassName == "TextLabel" then
				print("toast:", d.Text)
			end
		end
	end
	local state = rt:invokeServer("LobbyRequest", bob, "getState")
	check(state and state.profile and state.profile.guild ~= nil, "ロビー: 画面からギルドを作れていない")
	if state and state.profile and state.profile.guild then
		rt:run(2.1)
		check(
			rt:invokeServer("LobbyRequest", bob, "setGuildRecruitment", { guildId = state.profile.guild.id, published = true, text = "募集中" }).ok,
			"ロビー: 募集を明示的に公開できる"
		)
	end
	-- 掲示板：フラッグに入ると開始条件の進み具合が出る
	rt:run(2.1)
	check(rt:invokeServer("LobbyRequest", bob, "raiseFlag").ok, "ロビー: 開始条件の確認前に部屋へ参加できる")
	rt:run(4)
	local bp = roblox.Instance.new("ProximityPrompt")
	bp:SetAttribute("Opens", "board")
	ctx.prompt:Fire(bp)
	rt:run(1)
	check(ui ~= nil and ui:FindFirstChild("SortieButton", true) ~= nil, "ロビー: 無所属にも出撃ボタンがある")
	check(
		ui ~= nil and findText(ui, "出撃まで あと") == nil and findText(ui, "部屋を開く") == nil,
		"ロビー: 旧募集待ちと秒読みを撤去"
	)
	-- ギルド画面：入力中は描き直さない・打ちかけの文字を残す・加入申請が来たら表示を更新する
	do
		local gp = roblox.Instance.new("ProximityPrompt")
		gp:SetAttribute("Opens", "guild")
		ctx.prompt:Fire(gp)
		rt:run(1)
		local mineTab = ui and findText(ui, "所属ギルド")
		if mineTab then
			rt:click(mineTab)
			rt:run(0.5)
		end
		local box = ui and ui:FindFirstChild("NoticeBox", true)
		check(box ~= nil, "ロビー: ギルドのお知らせの入力欄がない")
		if box then
			rt:setFocus(box, true)
			box.Text = "打ちかけのお知らせ"
			local myCode = rt:invokeServer("LobbyRequest", bob, "getState").profile.guild.id
			local carl = rt:addPlayer("Carl")
			rt:run(2)
			rt:run(0.3)
			rt:invokeServer("LobbyRequest", carl, "chooseStarter", "warrior")
			rt:run(0.3)
			rt:invokeServer("LobbyRequest", carl, "joinGuild", myCode)
			rt:run(2)
			check(box.Parent ~= nil and box.Text == "打ちかけのお知らせ", "ロビー: 入力中に描き直されて文字が消えた")
			rt:setFocus(box, false)
			rt:run(1)
			local box2 = ui:FindFirstChild("NoticeBox", true)
			check(box2 ~= nil and box2.Text == "打ちかけのお知らせ", "ロビー: 描き直したあと打ちかけの文字が残っていない")
			check(findText(ui, "加入の申請") ~= nil, "ロビー: 新しい加入申請が画面に出ない")
			-- C-50: ギルドメンバーのオンライン状態表示の検証
			check(findText(ui, "🟢 オンライン") ~= nil, "ロビー: ギルドメンバーのオンライン表示がない")

			-- C-72: ギルドマーク編集画面のライブエンブレムプレビュー・選択ハイライトの検証
			local markPreview = ui:FindFirstChild("MarkPreviewFrame", true)
			check(markPreview ~= nil, "ロビー: ギルドマーク編集にライブプレビュー枠（MarkPreviewFrame）がない")
			local emblemIcon = markPreview and markPreview:FindFirstChild("EmblemIcon", true)
			check(emblemIcon ~= nil, "ロビー: ライブプレビュー枠にエンブレムアイコン（EmblemIcon）がない")
			local markDesc = markPreview and markPreview:FindFirstChild("MarkDesc", true)
			check(markDesc ~= nil, "ロビー: ライブプレビュー枠に図柄説明（MarkDesc）がない")

			local symBtn2 = ui:FindFirstChild("SymbolBtn_2", true)
			check(symBtn2 ~= nil, "ロビー: 図柄2（剣）の選択ボタンがない")
			if symBtn2 and emblemIcon then
				rt:click(symBtn2)
				rt:run(0.2)
				check(emblemIcon.Text == "⚔️", "ロビー: 図柄ボタン選択時にエンブレムアイコンが即時切り替わらない")
				check(findText(markPreview, "剣") ~= nil, "ロビー: 図柄選択時に図柄名称（剣）が詳細説明に反映されない")
			end
		end
	end
	-- C-52: デイリーボーナス受取可能表示の検証
	do
		local bp = roblox.Instance.new("ProximityPrompt")
		bp:SetAttribute("Opens", "board")
		ctx.prompt:Fire(bp)
		rt:run(1)
		check(findText(ui, "🎁 ボーナス") ~= nil, "ロビー: 掲示板にボーナス枠がない")
		check(findText(ui, "初出撃ボーナス") ~= nil, "ロビー: 掲示板に初出撃ボーナスの案内がない")
		check(findText(ui, "🎁") ~= nil, "ロビー: 下部バーまたは掲示板にデイリーボーナスのギフトアイコンがない")
	end
	-- C-56: 掲示板の手動更新ボタンの検証
	do
		local refreshBtn = ui and findText(ui, "🔄 最新情報に更新")
		check(refreshBtn ~= nil, "ロビー: 掲示板に最新情報に更新ボタンがない")
		if refreshBtn then
			rt:click(refreshBtn)
			rt:run(0.1)
			check(findText(ui, "更新中…") ~= nil, "ロビー: 更新ボタン押下時に更新中表示にならない")
			rt:run(1.1)
			check(findText(ui, "🔄 最新情報に更新") ~= nil, "ロビー: クールダウン後に更新ボタン表示に戻らない")
		end

		-- ギルド募集掲示板の更新ボタン検証
		local gp = roblox.Instance.new("ProximityPrompt")
		gp:SetAttribute("Opens", "guild")
		ctx.prompt:Fire(gp)
		rt:run(1)
		local boardTab = ui and ui:FindFirstChild("GuildTab_board", true)
		if boardTab then
			rt:click(boardTab)
			rt:run(0.5)
			local gRefresh = findText(ui, "🔄 更新")
			check(gRefresh ~= nil, "ロビー: ギルド募集掲示板に更新ボタンがない")
			if gRefresh then
				rt:click(gRefresh)
				rt:run(0.5)
			end
			-- C-76: 募集掲示板のコード表示・所属中バッジまたは申請ボタンの検証
			check(findText(ui, "コード:") ~= nil, "ロビー: 募集掲示板カードにギルドコード表示がない")
			local memberBadge = ui and ui:FindFirstChild("MemberBadge", true)
			local reqBtn = ui and ui:FindFirstChild("RequestJoinBtn", true)
			check(memberBadge ~= nil or reqBtn ~= nil, "ロビー: 募集掲示板に所属中バッジまたは申請ボタンがない")
		end
	end
	-- C-58: ギルドお知らせ更新インジケーター（📢）の検証
	do
		local myGid = rt:invokeServer("LobbyRequest", bob, "getState").profile.guild.id
		rt:invokeServer("LobbyRequest", bob, "setGuildNotice", { guildId = myGid, notice = "大事なお知らせです！" })
		rt:run(1.5)
		check(ui:FindFirstChild("UnreadBadge", true).Visible, "ロビー: ギルドお知らせ更新時に下部バーに 📢 バッジが表示されない")
		local gp = roblox.Instance.new("ProximityPrompt")
		gp:SetAttribute("Opens", "guild")
		ctx.prompt:Fire(gp)
		rt:run(1.5)
		check(not ui:FindFirstChild("UnreadBadge", true).Visible, "ロビー: ギルド画面を開いた後に 📢 バッジが消えていない")
	end
	-- C-61: 実績画面のスタッツサマリーカードの検証
	do
		local pp = roblox.Instance.new("ProximityPrompt")
		pp:SetAttribute("Opens", "profile")
		ctx.prompt:Fire(pp)
		rt:run(1)
		local statsGrid = ui and ui:FindFirstChild("StatsGrid", true)
		check(statsGrid ~= nil, "ロビー: 実績画面に戦績サマリーグリッド（StatsGrid）がない")
		check(findText(ui, "出撃数") ~= nil, "ロビー: 実績画面に出撃数カードがない")
		check(findText(ui, "勝率") ~= nil, "ロビー: 実績画面に勝率表示がない")

		-- C-66: 実績・図鑑の達成率プログレスバーの検証
		local achBar = ui and ui:FindFirstChild("AchProgressBar", true)
		check(achBar == nil, "ロビー: 実績画面に実績達成率バー（AchProgressBar）がない")
		check(findText(ui, "実績達成率") == nil, "ロビー: 実績画面に実績達成率の文字がない")
		local catBar = ui and ui:FindFirstChild("CatalogProgressBar", true)
		check(catBar == nil, "ロビー: 実績画面に図鑑収集率バー（CatalogProgressBar）がない")
		check(findText(ui, "図鑑収集率") == nil, "ロビー: 実績画面に図鑑収集率の文字がない")
	end
	-- 関係のない変化（設定の保存でプロフィールが送り直される）では、開いている画面を描き直さない
	do
		local lp = roblox.Instance.new("ProximityPrompt")
		lp:SetAttribute("Opens", "loadout")
		ctx.prompt:Fire(lp)
		rt:run(1)
		local shade = ui and ui:FindFirstChild("Shade")
		local firstButton = nil
		if shade then
			for _, d in shade:GetDescendants() do
				if d.ClassName == "TextButton" and d.Text ~= "×" then
					firstButton = d
					break
				end
			end
		end
		check(firstButton ~= nil, "ロビー: 装備画面のボタンがない")
		-- 10/11指示：比較カードの代わりに3セットと技の編集を中心にする。
		for setIndex = 1, 3 do
			local button = findText(ui, `セット {setIndex}`)
			check(button ~= nil and button:IsA("TextButton"), `ロビー: セット{setIndex}の選択ボタンがない`)
		end

		-- C-74: 装備変更ピッカーにおける能力差分・選択中バッジの検証
		local slotBtn = findText(ui, "[1]")
		if slotBtn then
			rt:click(slotBtn)
			rt:run(0.5)
			check(findText(ui, "に付けるもの") ~= nil, "ロビー: 装備ピッカーが開かない")
			local rows, disabled = 0, 0
			for _, row in ui:GetDescendants() do
				if string.sub(row.Name, 1, 9) == "SkillRow_" then
					rows += 1
					local button = row:FindFirstChildWhichIsA("TextButton")
					local detail = row:FindFirstChildWhichIsA("TextLabel")
					check(button ~= nil and detail ~= nil and detail.Position.X.Scale > 0, "ロビー: 技の横に説明がない")
					if button and not button.Selectable then
						disabled += 1
						check(
							not button.AutoButtonColor and button.TextColor3 == roblox.Color3.fromRGB(130, 130, 130),
							"ロビー: 使用不可の技が灰色ではない"
						)
					end
				end
			end
			check(rows > 0 and disabled > 0, "ロビー: 技一覧または使用不可の表示がない")
			check(findText(ui, "【選択中】") ~= nil, "ロビー: 装備ピッカー内に選択中バッジが表示されない")
			-- 「選択中」の印が付くのは、サーバー上でいまスロット 1 に付いているもの（比べる相手も同じ）
			local shared = rt.game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
			local LocaleMod = rt.requireInstance(shared:FindFirstChild("Locale"))
			local state = rt:invokeServer("LobbyRequest", bob, "getState")
			local set = state.profile.equipmentSets[state.profile.activeSet]
			local lo = if set and set.loadout then set.loadout else state.profile.loadout
			local names = {}
			if lo.actives[1] and lo.actives[1] ~= "" then
				table.insert(names, LocaleMod.weaponName(lo.actives[1]))
			end
			if lo.passives[1] and lo.passives[1] ~= "" then
				table.insert(names, LocaleMod.armorName(lo.passives[1]))
			end
			local badgeText = nil
			for _, d in ui:GetDescendants() do
				if d.ClassName == "TextButton" and string.find(d.Text, "【選択中】", 1, true) then
					badgeText = d.Text
				end
			end
			local matches = false
			for _, n in names do
				if badgeText and string.find(badgeText, n, 1, true) then
					matches = true
				end
			end
			check(
				matches,
				`ロビー: 「選択中」の印が、いま付けているもの（{table.concat(names, "・")}）以外に付いている（{badgeText}）`
			)
			local backBtn = findText(ui, "戻る")
			if backBtn then
				rt:click(backBtn)
				rt:run(0.2)
			end
		end

		local before = #rt:remoteFired("LobbyState")
		rt:fireServer("SaveSettings", bob, { zoom = 1, buttonScale = 1, volume = 0.5, language = "auto" })
		rt:run(1)
		check(#rt:remoteFired("LobbyState") > before, "ロビー: 設定の保存でプロフィールが送られていない（テストの前提）")
		check(firstButton ~= nil and firstButton.Parent ~= nil, "ロビー: 関係のない変化で装備画面が描き直された")
	end

	-- C-78: ガチャ演出強化（GachaResultCard, NewBadge/PointBadge, ★3祝賀バナー）の検証
	do
		local PlayerStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
		local pdata = PlayerStore.get(bob)
		if pdata then
			pdata.gold.free = math.max(pdata.gold.free, 2000)
		end
		local gachaPrompt = roblox.Instance.new("ProximityPrompt")
		gachaPrompt:SetAttribute("Opens", "gacha")
		ctx.prompt:Fire(gachaPrompt)
		rt:run(1)
		local shade = ui and ui:FindFirstChild("Shade")
		local pull1 = nil
		if shade then
			for _, button in descendants(shade, "TextButton") do
				if button.Text:match("^1回引く") then
					pull1 = button
					break
				end
			end
		end
		check(pull1 ~= nil, "Single draw button must exist")
		if pull1 then
			rt:click(pull1)
			rt:run(1)
			local resultCard = shade and shade:FindFirstChild("GachaResultRow", true)
			check(resultCard ~= nil, "ロビー: ガチャ結果カード（GachaResultCard）が生成されていない")
			check(shade:FindFirstChild("GachaCelebrationBanner", true) == nil, "removed rarity celebration stays absent")
			check(shade:FindFirstChild("GachaResultCard", true) == nil, "removed card effect stays absent")
			-- 受け取りの演出（2026-10-08）：札が1枚出て「受け取る」で閉じる。レア別の表示はない
			rt:run(2)
			local reveal = ui:FindFirstChild("GachaReveal")
			check(reveal ~= nil, "ロビー: ガチャの受け取り演出が出ない")
			if reveal then
				local cards = 0
				for _, d in reveal:GetDescendants() do
					if d.Name == "GachaCard" then
						cards += 1
					end
				end
				check(cards == 1, `ロビー: 1回引きの札が1枚でない（{cards}）`)
				check(findText(reveal, "★") == nil, "ロビー: 受け取り演出に★の表示がある")
				local receive = reveal:FindFirstChild("GachaReceive", true)
				check(receive ~= nil, "ロビー: 受け取るボタンがない")
				if receive then
					rt:click(receive)
					rt:run(0.3)
				end
				check(ui:FindFirstChild("GachaReveal") == nil, "ロビー: 受け取るで演出が閉じない")
			end
		end

		-- 11連引きの検証
		local pull10 = shade and findText(shade, "11回引く")
		if pull10 then
			rt:click(pull10)
			rt:run(1)
			local countCards = 0
			if shade then
				for _, d in shade:GetDescendants() do
					if d.Name == "GachaResultRow" then
						countCards += 1
					end
				end
			end
			check(countCards == 11, `ロビー: 11連ガチャの結果カード数が11個になっていない（{countCards}）`)
			-- 11連：押すと最後まで飛ばして、11枚そろう
			local reveal = ui:FindFirstChild("GachaReveal")
			check(reveal ~= nil, "ロビー: 11連の受け取り演出が出ない")
			if reveal then
				rt:run(1)
				rt:click(reveal)
				rt:run(0.5)
				local cards = 0
				for _, d in reveal:GetDescendants() do
					if d.Name == "GachaCard" then
						cards += 1
					end
				end
				check(cards == 11, `ロビー: 11連の札が11枚でない（{cards}）`)
				local receive = reveal:FindFirstChild("GachaReceive", true)
				if receive then
					rt:click(receive)
					rt:run(0.3)
				end
			end
		end
		local closeBtn = shade and findText(shade, "×")
		if closeBtn then
			rt:click(closeBtn)
			rt:run(0.5)
		end
	end
	-- 設定（⚙）：カメラの距離を 1 段上げると保存される。言語を English にすると、開き直した画面が英語になる
	local topUi = gui:FindFirstChild("LobbyTopUi")
	local gear = topUi and topUi:FindFirstChild("SettingsButton", true)
	check(gear ~= nil, "ロビー: 設定のボタンがない")
	if gear then
		rt:click(gear)
		rt:run(0.5)
		check(ui:FindFirstChild("zoomUp", true) == nil, "固定カメラの距離設定は出さない")
		local up = ui:FindFirstChild("buttonScaleUp", true)
		check(up ~= nil, "ロビー: 設定の画面が開かない")
		if up then
			rt:click(up)
			rt:run(1)
		end
		local saved = rt:invokeServer("LobbyRequest", bob, "getState")
		local PlayerStore = rt.requireInstance(rt.game:GetService("ServerScriptService"):FindFirstChild("Common"):FindFirstChild("PlayerStore"))
		local data = PlayerStore.get(bob)
		check(
			data and math.abs(data.settings.buttonScale - 1.1) < 1e-6,
			`ロビー: カメラの距離が保存されない（{data and data.settings.zoom}）`
		)
		check(type(bob:GetAttribute("Settings")) == "string", "ロビー: 設定が属性で届いていない")
		_ = saved
		-- 続けて何度も押しても、最後の値が保存される
		for _ = 1, 6 do
			local up2 = ui:FindFirstChild("volumeUp", true)
			if up2 then
				rt:click(up2)
			end
			rt:run(0.05)
		end
		rt:run(1)
		check(
			data and PlayerStore.get(bob).settings.volume == 1,
			`ロビー: 続けて押した設定の最後の値が保存されない（{PlayerStore.get(bob).settings.volume}）`
		)
		local en = ui:FindFirstChild("Lang_en", true)
		if en then
			rt:click(en)
			rt:run(1)
			-- C-68: 言語即時切り替えによるタイトル・下部バーの即時反映検証
			check(findText(ui, "Settings") ~= nil, "ロビー: 言語切り替え時に設定パネルのタイトルが即時英語化されない")
			check(
				findText(ui, "Equipment") ~= nil and findText(ui, "Gacha") ~= nil,
				"ロビー: 言語切り替え時に下部バーが即時英語化されない"
			)
		end
		local p2 = roblox.Instance.new("ProximityPrompt")
		p2:SetAttribute("Opens", "board")
		ctx.prompt:Fire(p2)
		rt:run(1)
		check(findText(ui, "Board") ~= nil or findText(ui, "Flags") ~= nil, "ロビー: 言語を English にしても英語にならない")
		-- 日本語に戻す（後の確認のため）
		local gear2 = topUi and topUi:FindFirstChild("SettingsButton", true)
		if gear2 then
			rt:click(gear2)
			rt:run(0.5)
			local ja = ui:FindFirstChild("Lang_ja", true)
			if ja then
				rt:click(ja)
				rt:run(1)
			end
		end
	end
	-- 会社決定：複数所属でも敵対確認なしで主ギルドの部屋に参加する
	do
		local function sreq(p, action, payload)
			rt:run(0.3)
			return rt:invokeServer("LobbyRequest", p, action, payload)
		end
		local ann = rt:addPlayer("Ann")
		rt:run(2)
		sreq(ann, "chooseStarter", "warrior")
		sreq(ann, "createGuild", { name = "敵対確認団", color = 3 })
		local codeB = sreq(ann, "getState").profile.guild.id
		sreq(bob, "leaveFlag")
		sreq(bob, "joinGuild", codeB)
		sreq(ann, "decideRequest", { userId = bob.UserId, accept = true, guildId = codeB })
		sreq(ann, "raiseFlag")
		rt:run(4)
		local bp2 = roblox.Instance.new("ProximityPrompt")
		bp2:SetAttribute("Opens", "board")
		ctx.prompt:Fire(bp2)
		rt:run(1)
		local open = ui and ui:FindFirstChild("SortieButton", true)
		check(open ~= nil, "ロビー: 出撃ボタンがない")
		if open then
			rt:click(open)
			rt:run(1)
		end
		local confirmGui = ctx.playerGui:FindFirstChild("Confirm")
		local yes = confirmGui and confirmGui:FindFirstChild("ConfirmYes", true)
		check(yes == nil, "ロビー: 撤去した敵対確認が再表示されない")
		local st = sreq(bob, "getState")
		check(st and st.board and st.board.myFlag ~= nil and st.board.myFlag ~= codeB, "ロビー: 確認なしで自分の主ギルドの部屋を開ける")
		sreq(bob, "leaveFlag")

		-- ギルドを抜ける：名前を出して確かめる。「やめる」なら抜けない、「抜ける」で表示中のギルドを抜ける
		sreq(bob, "switchGuild", codeB)
		local gp = roblox.Instance.new("ProximityPrompt")
		gp:SetAttribute("Opens", "guild")
		ctx.prompt:Fire(gp)
		rt:run(1)
		local myTab = ui and findText(ui, "所属ギルド")
		if myTab then
			rt:click(myTab)
			rt:run(1)
		end
		local function guildCount()
			return #(sreq(bob, "getState").profile.guildIds or {})
		end
		local beforeUnguilded = guildCount()
		local unguildedButton = ui and findText(ui, "無所属で出撃")
		check(unguildedButton ~= nil, "ロビー: 無所属で出撃ボタンがある")
		if unguildedButton then
			rt:click(unguildedButton)
			rt:run(3)
		end
		check(
			sreq(bob, "getState").profile.guildId == "" and guildCount() == beforeUnguilded,
			"ロビー: ボタン操作で所属を残して無所属を選べる"
		)
		sreq(bob, "switchGuild", codeB)
		rt:run(1)
		-- 複数所属なので、上の切り替えで「敵対確認団」を表示する
		for _, d in (ui and ui:GetDescendants() or {}) do
			if d.ClassName == "TextButton" and string.find(d.Text, "敵対確認団", 1, true) then
				rt:click(d)
				rt:run(1)
				break
			end
		end
		local before = guildCount()
		local leaveBtn = ui and ui:FindFirstChild("LeaveButton", true)
		check(leaveBtn ~= nil, "ロビー: ギルドを抜けるボタンがない")
		if leaveBtn then
			rt:click(leaveBtn)
			rt:run(0.5)
			local ask = ctx.playerGui:FindFirstChild("Confirm")
			check(ask ~= nil and findText(ask, "敵対確認団") ~= nil, "ロビー: 抜けるときの確認に、抜けるギルドの名前が出ない")
			local no = ask and ask:FindFirstChild("ConfirmNo", true)
			if no then
				rt:click(no)
				rt:run(1)
			end
			check(guildCount() == before, "ロビー: 確認で「やめる」を押したのに抜けた")
			rt:click(leaveBtn)
			rt:run(0.5)
			local ask2 = ctx.playerGui:FindFirstChild("Confirm")
			local yes2 = ask2 and ask2:FindFirstChild("ConfirmYes", true)
			if yes2 then
				rt:click(yes2)
				rt:run(1)
			end
			local after = sreq(bob, "getState").profile
			check(
				#after.guildIds == before - 1 and not table.find(after.guildIds, codeB),
				"ロビー: 確認で「抜ける」を押すと、表示中のギルド（敵対確認団）を抜ける"
			)
		end
	end
	-- フラッグ入口
	local entrance = roblox.Instance.new("ProximityPrompt")
	entrance:SetAttribute("Entrance", 1)
	ctx.prompt:Fire(entrance)
	rt:run(2)
	report(rt, "ロビー")
	print(`ロビークライアント：押したボタン {clicked} 個、お知らせ {#rt:remoteFired("Notify")} 件`)
end

if #failures > 0 then
	print("\n✗ " .. table.concat(failures, "\n✗ "))
	process.exit(1)
end
print("\n✓ ロビークライアントの統合テスト OK")
