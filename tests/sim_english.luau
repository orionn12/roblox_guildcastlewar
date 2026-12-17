--!strict
-- 英語の最終データと各施設の実際のText/PlaceholderTextを照合する。配置はStudioで別に測る。
local Runtime = require("./sim/Runtime")
local Locale = require("../src/shared/Locale")
local Data = require("../src/shared/DataStrings")
local function japanese(text: string): boolean
	for _, code in utf8.codes(text) do
		if (code >= 0x3040 and code <= 0x30ff) or (code >= 0x3400 and code <= 0x9fff) then
			return true
		end
	end
	return false
end
local function arguments(text: string): string
	local keys = {}
	for key in text:gmatch("{([%w_]+)}") do
		keys[key] = true
	end
	local sorted = {}
	for key in keys do
		table.insert(sorted, key)
	end
	table.sort(sorted)
	return table.concat(sorted, ",")
end
local count = 0
assert(Locale.preferredLanguage("en", "ja-jp") == "en", "保存済みの英語を優先")
assert(Locale.preferredLanguage(nil, "ja-jp") == "ja", "保存値がなければRoblox言語")
for key, entry in Locale.Strings do
	assert(entry.en ~= "" and (key == "settings.lang.ja" or not japanese(entry.en)), "英語の空欄/日本語: " .. key)
	assert(arguments(entry.en) == arguments(entry.ja), "日英の引数: " .. key)
	count += 1
end
for kind, module in { weapons = "Weapons", armors = "Armors", passives = "Passives", jobs = "Jobs" } do
	for id in require("../src/shared/Data/" .. module).byId do
		local entry = Data[kind][id]
		assert(entry and entry.name and entry.desc, "名前/説明の欠落: " .. id)
		for _, value in entry do
			assert(value ~= "" and not japanese(value), "データの日本語: " .. id)
		end
	end
end
for id, weapon in require("../src/shared/Data/Weapons").byId do
	if weapon.englishDescription then
		assert(Data.weapons[id].desc == weapon.englishDescription, "最新の採用説明: " .. id)
	end
end
assert(Locale.actorName("守備兵のようなユーザー名", nil, nil, "en") == "守備兵のようなユーザー名", "ユーザー名を翻訳しない")
assert(Locale.actorName("raw", 7, "mage", "en") == "♟ Soldier 7 (Magician)", "兵士は見る人の言語")
assert(Locale.actorName("raw", 7, "mage", "ja") == "♟ 兵士7（マジシャン）", "日本語の兵士")
assert(Locale.flagName("守備兵団", true, "en", "tmp_B") == "Fortress Garrison", "守備兵団はIDで判別")
assert(Locale.flagName("守備兵団", false, "en", "USER_GUILD") == "守備兵団", "同名のユーザーギルドはそのまま")
assert(Locale.flagName("遠征兵団", false, "en", "USER_GUILD") == "遠征兵団", "ユーザーの遠征兵団という名前は翻訳しない")
assert(Locale.flagName("城塞兵団", false, "en", "USER_GUILD") == "城塞兵団", "ユーザーの城塞兵団という名前は翻訳しない")
assert(Locale.passiveName("dagger_p2", "en") == "Poison Master", "上書き後のパッシブ名")
assert(Locale.jobDesc("warrior", "en"):find("two%-handed"), "旧仕様の盾説明を残さない")

local screens = 0
for _, device in { require("@lune/process").args[1] or "pc" } do
	local rt = Runtime.new()
	rt:mountProject("lobby.project.json")
	local rep = rt.game.ReplicatedStorage
	local net = rt.requireInstance(rep.Shared.Net)
	net.setup()
	local catalog = {}
	for id, item in rt.requireInstance(rep.Shared.SystemCatalog) do
		table.insert(catalog, { id = id, kind = item.kind, cost = 100 })
	end
	net.func("LobbyRequest").OnServerInvoke = function(_, action)
		if action == "exchangeInfo" then
			return { ok = true, catalog = catalog }
		end
		return { ok = true, entries = {} }
	end
	net.func("QuickPhraseSettings").OnServerInvoke = function()
		return {}
	end
	local p = rt:addPlayer("EnglishReview")
	local ctx = rt:createClient(p, { locale = "en-us", touch = device == "phone", gamepad = device == "pad" })
	local ui = rt:require(ctx, rep.ClientCommon.Ui)
	ui.setupLanguage()
	ui.isTouch = function()
		return device == "phone"
	end
	ui.isGamepad = function()
		return device == "pad"
	end
	local lobby = rt.game.StarterPlayer.StarterPlayerScripts.LobbyClient
	local state = rt:require(ctx, lobby.State)
	local items = {}
	for id in rt.requireInstance(rep.Shared.SystemCatalog) do
		items[id] = true
	end
	state.profile = {
		userId = p.UserId,
		gold = { free = 2219, paid = 0 },
		points = 130,
		job = "warrior",
		activeSet = 1,
		items = items,
		loadout = rt.requireInstance(rep.Shared.Data.Jobs).starterKits.warrior,
		quests = { { id = "daily", key = "quest.dailyMatch", progress = 1, target = 5, reward = 100 } },
	}
	for _, panel in
		{
			"LoadoutPanel",
			"GachaPanel",
			"ExchangePanel",
			"GuildPanel",
			"RoomPanel",
			"ProfilePanel",
			"quests",
			"ranking",
			"SettingsPanel",
			"QuickPhrasePanel",
			"ProfileMessagePanel",
			"feedback",
		}
	do
		local screen = ui.screen("EnglishReview")
		if panel == "quests" or panel == "ranking" then
			rt:require(ctx, lobby.JournalPanel).open(screen, panel)
		elseif panel == "feedback" then
			rt:require(ctx, rep.ClientCommon.OperationsPanel).feedback(screen)
		elseif lobby:FindFirstChild(panel) then
			rt:require(ctx, lobby[panel]).open(screen)
		else
			rt:require(ctx, rep.ClientCommon[panel]).open(screen)
		end
		rt:run(0.2)
		for _, text in screen:GetDescendants() do
			if text:IsA("TextLabel") or text:IsA("TextButton") or text:IsA("TextBox") then
				assert(text.Text == "日本語" or not japanese(text.Text), device .. "/" .. panel .. ": " .. text.Text)
				if text:IsA("TextBox") then
					assert(not japanese(text.PlaceholderText), panel .. ": " .. text.PlaceholderText)
				end
			end
		end
		ui.closePanels(screen)
		screen:Destroy()
		screens += 1
	end
	p:LoadCharacterAsync()
	rt:require(ctx, rep.BattleClientModules.Hud).start()
	net.event("BattleState"):FireClient(p, {
		phase = "running",
		endsAt = rt.workspace:GetServerTimeNow() + 100,
		owner = "tmp_B",
		ownerName = "守備兵団",
		guilds = { { id = "tmp_B", name = "守備兵団", points = 100 } },
	})
	net.event("Feed"):FireClient(p, {
		t = "kill",
		killer = "守備兵7（マジシャン）",
		killerGuardNumber = 7,
		killerGuardJob = "mage",
		killerGuildId = "tmp_B",
		killerGuildName = "守備兵団",
		killerJob = "mage",
		killerSkill = "staff_fireball",
		victim = p.Name,
		victimId = p.UserId,
		assists = 0,
	})
	net.event("Feed"):FireClient(p, { t = "respawn", at = rt.workspace:GetServerTimeNow() + 30, sets = { { index = 1, job = "warrior" } }, activeSet = 1 })
	rt:run(0.2)
	local foundGuard = false
	for _, text in ctx.playerGui:GetDescendants() do
		if text:IsA("TextLabel") or text:IsA("TextButton") then
			assert(not japanese(text.Text), "戦場の動的表示: " .. text.Text)
			if text.Text:find("♟ Soldier 7 (Magician)", 1, true) then
				foundGuard = true
			end
		end
	end
	assert(foundGuard, "死亡原因に守備兵の英語名を表示")
	assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
end
print(`PASS 英語 {count}キー・全装備/職業・{screens}施設状態・ユーザー名保護`)
