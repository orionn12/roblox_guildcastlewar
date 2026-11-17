--!strict
-- プレイヤーごとの設定（設計書 11.8 U-1 の仮決定）。保存はサーバー（PlayerStore）、反映はクライアント。
--  zoom        … 旧保存データとの互換用。会社決定で1へ固定し、画面には出さない
--  buttonScale … 技ボタンの大きさ
--  volume      … 効果音の大きさ（0 で消音）
--  music       … 音楽（BGM・環境音）の大きさ（0 で消音）
--  language    … "auto"（Roblox の言語設定に従う）/ "ja" / "en"
-- 左利き用の配置は作らない：移動スティックは Roblox 標準で左側に固定のため

--  buttonOrder … 技ボタンへの割り当て（2026-10-20 会社）。ボタン i で装備の技 buttonOrder[i] を出す
export type Settings = {
	zoom: number,
	buttonScale: number,
	volume: number,
	music: number,
	language: string,
	postEffects: boolean,
	routeGuide: boolean,
	buttonOrder: { number },
	quickPhrases: { string },
}

local Settings = {}

Settings.Ranges = {
	zoom = { min = 1, max = 1, step = 1 },
	buttonScale = { min = 0.8, max = 1.3, step = 0.1 },
	volume = { min = 0, max = 1, step = 0.25 },
	music = { min = 0, max = 1, step = 0.25 },
}
Settings.Languages = { "auto", "ja", "en" }

function Settings.default(): Settings
	return {
		zoom = 1,
		buttonScale = 1,
		volume = 0.5,
		music = 0.5,
		language = "auto",
		postEffects = true,
		routeGuide = true,
		buttonOrder = { 1, 2, 3, 4 },
		quickPhrases = { "", "", "", "", "", "", "", "" },
	}
end

local function clamp(v: any, name: string, fallback: number): number
	local r = (Settings.Ranges :: any)[name]
	if typeof(v) ~= "number" or v ~= v then
		return fallback
	end
	-- 刻みにそろえて範囲に収める（小数の誤差をためない）
	local stepped = r.min + math.floor((v - r.min) / r.step + 0.5) * r.step
	return math.clamp(math.floor(stepped * 100 + 0.5) / 100, r.min, r.max)
end

-- 技ボタンの割り当て：1〜4 の並べ替えになっていなければ既定の並び
function Settings.cleanOrder(order: any): { number }
	if typeof(order) ~= "table" or #order ~= 4 then
		return { 1, 2, 3, 4 }
	end
	local seen = {}
	for i = 1, 4 do
		local v = order[i]
		if typeof(v) ~= "number" or v ~= math.floor(v) or v < 1 or v > 4 or seen[v] then
			return { 1, 2, 3, 4 }
		end
		seen[v] = true
	end
	return { order[1], order[2], order[3], order[4] }
end

-- 装備の技（枠の順）を、ボタンの順に並べ替える
function Settings.ordered(actives: { string }, order: { number }?): { string }
	local clean = Settings.cleanOrder(order)
	local out = {}
	for i = 1, 4 do
		out[i] = actives[clean[i]] or ""
	end
	return out
end

-- 本人用の下書き。保存の上限は8枠×80文字。送信時のフィルターはTextChannelが行う。
function Settings.cleanQuickPhrases(input: any): { string }
	local out = {}
	for i = 1, 8 do
		local text = if typeof(input) == "table" and typeof(input[i]) == "string" then input[i] else ""
		local length = utf8.len(text)
		if not length then
			text = ""
		elseif length > 80 then
			text = string.sub(text, 1, (utf8.offset(text, 81) :: number) - 1)
		end
		text = text:gsub("[%c]", " "):match("^%s*(.-)%s*$") or ""
		out[i] = text
	end
	return out
end

-- クライアントから来た値・古いデータを、使える形にそろえる
function Settings.sanitize(input: any): Settings
	local d = Settings.default()
	if typeof(input) ~= "table" then
		return d
	end
	return {
		zoom = clamp(input.zoom, "zoom", d.zoom),
		buttonScale = clamp(input.buttonScale, "buttonScale", d.buttonScale),
		volume = clamp(input.volume, "volume", d.volume),
		music = clamp(input.music, "music", d.music),
		language = if typeof(input.language) == "string" and table.find(Settings.Languages, input.language) then input.language else d.language,
		postEffects = if typeof(input.postEffects) == "boolean" then input.postEffects else d.postEffects,
		routeGuide = if typeof(input.routeGuide) == "boolean" then input.routeGuide else d.routeGuide,
		buttonOrder = Settings.cleanOrder(input.buttonOrder),
		quickPhrases = Settings.cleanQuickPhrases(input.quickPhrases),
	}
end

-- 1 刻み増やす／減らす
function Settings.stepped(s: Settings, name: string, dir: number): Settings
	local copy = table.clone(s) :: any
	local r = (Settings.Ranges :: any)[name]
	copy[name] = copy[name] + dir * r.step
	return Settings.sanitize(copy)
end

return Settings
