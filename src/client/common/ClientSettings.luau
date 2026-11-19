--!strict
-- 設定（設計書 11.8 U-1）のクライアント側。サーバーが Player の属性 "Settings"（JSON）で渡す値を読み、
-- 変わったら Changed で知らせる。保存は save（サーバーへ送る）。

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Settings = require(Shared.Settings)
local Net = require(Shared.Net)
local Locale = require(Shared.Locale)

local ClientSettings = {}

local current: Settings.Settings = Settings.default()
local changed = Instance.new("BindableEvent")
ClientSettings.Changed = changed.Event -- (settings)
local started = false

function ClientSettings.get(): Settings.Settings
	return current
end

local function same(a: Settings.Settings, b: Settings.Settings): boolean
	return a.zoom == b.zoom
		and a.buttonScale == b.buttonScale
		and a.volume == b.volume
		and a.music == b.music
		and a.language == b.language
		and a.postEffects == b.postEffects
		and table.concat(a.buttonOrder, ",") == table.concat(b.buttonOrder, ",")
		and table.concat(a.quickPhrases, "\0") == table.concat(b.quickPhrases, "\0")
end

-- 11/19 ユーザー実機：Changed の受け手の呼ばれる順はRobloxでは決まっていない。文字を付け直す受け手が
-- 言語の切り替えより先に動くと、日本語のまま残った。言語は Changed を出す前にここで切り替えておく。
local function applyLanguage(s: Settings.Settings)
	if s.language == "ja" or s.language == "en" then
		Locale.setLanguage(s.language)
		return
	end
	local ok, localeId = pcall(function()
		return game:GetService("LocalizationService").RobloxLocaleId
	end)
	Locale.setLanguage(Locale.fromLocaleId(if ok then localeId else nil))
end

local function fire()
	applyLanguage(current)
	changed:Fire(current)
end

local function read()
	local json = Players.LocalPlayer:GetAttribute("Settings")
	if typeof(json) ~= "string" then
		return
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(json)
	end)
	local s = Settings.sanitize(if ok then decoded else nil)
	s.quickPhrases = current.quickPhrases
	if not same(s, current) then
		current = s
		fire()
	end
end

function ClientSettings.start()
	if started then
		return
	end
	started = true
	local function private(phrases: any)
		if typeof(phrases) ~= "table" then
			return
		end
		local copy = table.clone(current)
		copy.quickPhrases = Settings.cleanQuickPhrases(phrases)
		if not same(copy, current) then
			current = copy
			fire()
		end
	end
	Net.event("PrivateSettings").OnClientEvent:Connect(private)
	task.spawn(function()
		local ok, phrases = pcall(function()
			return Net.func("QuickPhraseSettings"):InvokeServer()
		end)
		if ok then
			private(phrases)
		end
	end)
	read()
	Players.LocalPlayer:GetAttributeChangedSignal("Settings"):Connect(read)
end

-- 画面ですぐ反映し、サーバーに保存を頼む。
-- 続けて押したときは、押し終わってから最後の値だけを送る（サーバーの回数制限で最後の値が落ちないように）
local SAVE_DELAY = 0.4
local saveToken = 0

function ClientSettings.save(s: Settings.Settings)
	s = Settings.sanitize(s)
	if same(s, current) then
		return
	end
	current = s
	fire()
	saveToken += 1
	local token = saveToken
	task.delay(SAVE_DELAY, function()
		if token == saveToken then
			Net.event("SaveSettings"):FireServer(current)
		end
	end)
end

return ClientSettings
