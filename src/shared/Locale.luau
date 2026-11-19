--!strict
-- 画面に出す文字はすべてここを通す（設計書 5：言語。日本語・英語）。
-- ・文言は Strings（画面の文言）と DataStrings（装備・職業などの名前の英語）にある
-- ・{name} のような引数を埋め込む
-- ・サーバーからは { key, args } の形で送り、各プレイヤーの画面でその人の言語にする
-- ・Roblox の LocalizationService 用の翻訳表（LocalizationTable）も同じ内容から作れる（Locale.entries）
-- Roblox の API は使わない（Lune のテストからも読むため）。言語の判定は呼ぶ側で setLanguage する。

local Strings = require("./Strings")
local Config = require("./Config")
local DataStrings = require("./DataStrings")
local Weapons = require("./Data/Weapons")
local Armors = require("./Data/Armors")
local Passives = require("./Data/Passives")
local Jobs = require("./Data/Jobs")
local SkillRules = require("./SkillRules")

export type Lang = "ja" | "en"
export type Message = { key: string, args: { [string]: any }? }

local Locale = {}

local current: Lang = "ja"

Locale.Languages = { "ja", "en" } :: { Lang }

-- Roblox のロケール（"ja-jp"、"en-us" など）から言語を決める。日本語以外は英語
function Locale.fromLocaleId(localeId: string?): Lang
	if localeId and string.sub(string.lower(localeId), 1, 2) == "ja" then
		return "ja"
	end
	return "en"
end

function Locale.setLanguage(lang: Lang)
	current = lang
end

function Locale.preferredLanguage(preference: string?, localeId: string?): Lang
	return if preference == "ja" or preference == "en" then preference else Locale.fromLocaleId(localeId)
end

function Locale.language(): Lang
	return current
end

local function fill(text: string, args: { [string]: any }?): string
	if not args then
		return text
	end
	return (
		string.gsub(text, "{([%w_]+)}", function(name)
			local v = args[name]
			if v == nil then
				return "{" .. name .. "}"
			end
			return if typeof(v) == "number" then string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "") else tostring(v)
		end)
	)
end

-- キーから文字。見つからなければキーをそのまま返す（テストで見つけられるように）
function Locale.t(key: string, args: { [string]: any }?, lang: Lang?): string
	local entry = Strings[key]
	if not entry then
		return key
	end
	local l = lang or current
	local text = entry[l] or entry.ja
	return fill(text, args)
end

function Locale.has(key: string): boolean
	return Strings[key] ~= nil
end

-- データの名前 ---------------------------------------------------------

local function dataText(kind: string, id: string, field: string, jaValue: string?, lang: Lang?): string
	local l = lang or current
	if l == "ja" then
		return jaValue or id
	end
	local group = DataStrings[kind]
	local e = group and group[id]
	local v = e and e[field]
	return v or jaValue or id
end

function Locale.weaponName(id: string, lang: Lang?): string
	local w = Weapons.byId[id]
	return dataText("weapons", id, "name", w and w.name, lang)
end

function Locale.weaponDesc(id: string, lang: Lang?): string
	local w = Weapons.byId[id]
	if w and w.mechanic and w.mct ~= nil then
		return if (lang or current) == "ja" then w.description else (w.englishDescription or w.description)
	end
	return dataText("weapons", id, "desc", w and w.description, lang)
end

function Locale.armorName(id: string, lang: Lang?): string
	local a = Armors.byId[id]
	return dataText("armors", id, "name", a and a.name, lang)
end

function Locale.armorDesc(id: string, lang: Lang?): string
	local a = Armors.byId[id]
	return dataText("armors", id, "desc", a and a.description, lang)
end

-- 武器でも防具でも
function Locale.passiveName(id: string, lang: Lang?): string
	local p = Passives.byId[id]
	return dataText("passives", id, "name", p and p.name, lang)
end
function Locale.passiveDesc(id: string, lang: Lang?): string
	local p = Passives.byId[id]
	return dataText("passives", id, "desc", p and p.description, lang)
end
function Locale.itemName(id: string, lang: Lang?): string
	if Weapons.byId[id] then
		return Locale.weaponName(id, lang)
	end
	if Passives.byId[id] then
		return Locale.passiveName(id, lang)
	end
	return id
end

function Locale.jobName(id: string, lang: Lang?): string
	local j = Jobs.byId[id]
	return dataText("jobs", id, "name", j and j.name, lang)
end

function Locale.jobRole(id: string, lang: Lang?): string
	local j = Jobs.byId[id]
	return dataText("jobs", id, "role", j and j.role, lang)
end

function Locale.jobDesc(id: string, lang: Lang?): string
	local j = Jobs.byId[id]
	return dataText("jobs", id, "desc", j and j.description, lang)
end

function Locale.categoryName(category: string, lang: Lang?): string
	return Locale.t("category." .. category, nil, lang)
end

function Locale.armorTypeName(armorType: string, lang: Lang?): string
	return Locale.t("armorType." .. armorType, nil, lang)
end

-- ギルドの称号（レベルから）
function Locale.guildTitle(level: number, lang: Lang?): string
	local key = "title.1"
	for _, n in { 1, 3, 5, 8, 10 } do
		if level >= n then
			key = "title." .. n
		end
	end
	return Locale.t(key, nil, lang)
end

-- フラッグの表示名（ギルド未所属の臨時フラッグは「〜の臨時旗」）
function Locale.flagName(name: string, temporary: boolean?, lang: Lang?, guildId: string?): string
	if guildId == "CASTLE_GUARD" then
		return Locale.t("guard.guildName", nil, lang)
	end
	-- 臨時ギルド A〜E（設計書 4.11）は「臨時ギルドA」
	if temporary and string.match(name, "^[A-E]$") then
		return Locale.t("flag.tempGuild", { letter = name }, lang)
	end
	if temporary then
		return Locale.t("flag.tempName", { name = name }, lang)
	end
	return name
end

-- 人が付けた名前は翻訳しない。守備兵の表示だけ、サーバーの番号と職業IDから組み立てる。
function Locale.actorName(name: string, number: number?, job: string?, lang: Lang?): string
	if number and job then
		return Locale.t("guard.name", { n = number, job = Locale.jobName(job, lang) }, lang)
	end
	return name
end

-- サーバーからのメッセージ（キーか { key, args }）。引数のうち job / item は名前に置き換える
function Locale.msg(m: any, lang: Lang?): string
	if typeof(m) == "string" then
		return if Locale.has(m) then Locale.t(m, nil, lang) else m
	end
	if typeof(m) ~= "table" or typeof(m.key) ~= "string" then
		return ""
	end
	local args = if typeof(m.args) == "table" then table.clone(m.args) else nil
	if args then
		if typeof(args.job) == "string" then
			args.job = Locale.jobName(args.job, lang)
		end
		if typeof(args.achievement) == "string" then
			-- 実績（称号）の ID → 名前
			args.name = Locale.t("ach." .. args.achievement, nil, lang)
		end
		if typeof(args.item) == "string" then
			args.item = Locale.itemName(string.gsub(args.item, "^job:", ""), lang)
			if string.sub(m.args.item, 1, 4) == "job:" or string.sub(m.args.item, 1, 4) == "job_" then
				args.item = Locale.jobName(string.sub(m.args.item, 5), lang)
			end
		end
	end
	return Locale.t(m.key, args, lang)
end

-- LocalizationService の翻訳表の行（Key, Source, Values）
function Locale.entries(): { { Key: string, Source: string, Values: { [string]: string } } }
	local list = {}
	local keys = {}
	for k in Strings do
		table.insert(keys, k)
	end
	table.sort(keys)
	for _, k in keys do
		local e = Strings[k]
		table.insert(list, { Key = k, Source = e.ja, Values = { ja = e.ja, en = e.en } })
	end
	return list
end

Locale.Strings = Strings

-- 武器（技）の説明：種類・威力・待ち時間・詠唱・状態異常・攻城の倍率と説明文（ロビーの装備画面と戦場の技ボタンで共通）
function Locale.weaponDetail(id: string, lang: Lang?): string
	local w = Weapons.byId[id]
	if not w then
		return ""
	end
	local m = w.mechanic
	local kind = if m == "healing"
			or m == "sanctuary"
			or m == "purify"
		then "recovery"
		elseif m == "quick" or m == "link" or m == "bless" or m == "guard" or m == "fast" then "ally"
		elseif m == "explosion" then "single"
		elseif m == "water" then "line"
		elseif m == "thunder" then "ground"
		else w.kind
	local mode = SkillRules.mode(w)
	local parts = {
		Locale.t("kind." .. (if mode == "legacy" then kind else mode), nil, lang),
		Locale.t("combat." .. (w.damageType or "physical_melee"), nil, lang),
		Locale.t("combat." .. (w.element or "none"), nil, lang),
	}
	if w.damage > 0 then
		table.insert(parts, Locale.t("detail.power", { n = w.damage }, lang))
	end
	local healing = if m then Config.CompanyCombat.Heal[m] else nil
	if healing then
		table.insert(parts, Locale.t("detail.healing", { n = healing }, lang))
	end
	table.insert(parts, Locale.t("detail.cooldown", { n = w.cooldown }, lang))
	if (w.mct or 0) > 0 then
		table.insert(parts, Locale.t("detail.mct", { n = w.mct }, lang))
	elseif m == "tornado" then
		table.insert(parts, Locale.t("detail.physicalGauge", nil, lang))
	end
	if w.castTime > 0 then
		table.insert(parts, Locale.t("detail.cast", { n = w.castTime }, lang))
	end
	if w.status then
		table.insert(parts, Locale.t("detail.status", { name = Locale.t("effect." .. w.status.kind, nil, lang), sec = w.status.duration }, lang))
	end
	if w.siege then
		table.insert(parts, Locale.t("detail.siege", { n = w.siege }, lang))
	end
	return table.concat(parts, " / ") .. "\n" .. Locale.weaponDesc(id, lang)
end
-- 技の種類と属性（例：物理近距離 / 風）
function Locale.weaponCombat(id: string, lang: Lang?): string
	local w = Weapons.byId[id]
	if not w then
		return ""
	end
	return Locale.t("combat." .. (w.damageType or "physical_melee"), nil, lang) .. " / " .. Locale.t("combat." .. (w.element or "none"), nil, lang)
end
function Locale.itemDetail(id: string, lang: Lang?): string
	if Weapons.byId[id] then
		return Locale.weaponDetail(id, lang)
	end
	return Locale.passiveDesc(id, lang)
end
function Locale.itemSystem(id: string, lang: Lang?): string
	local item = Weapons.byId[id] or Passives.byId[id]
	if not item or not item.system then
		return ""
	end
	return Locale.t("system." .. item.system, nil, lang)
end

return Locale
