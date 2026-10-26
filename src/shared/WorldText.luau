--!strict
-- 3D 空間の文字（看板・フラッグ・入口の案内）を、見る人の言語で出すための目印。
-- サーバーは文字そのものではなく「翻訳表のキーと引数」を属性として付ける。
-- 各クライアントの WorldLocalizer がその人の言語で Text / ActionText / ObjectText に入れる。
--   LocKey / LocArgs          … TextLabel の Text
--   LocAction / LocObject      … ProximityPrompt の ActionText / ObjectText
--   LocRaw                     … 翻訳しない文字（ギルド名など）をそのまま出す
-- 引数は "名前=値;名前=値" の形（値に ; と = は使わない）。temporary=1 のときは name を「〜の臨時旗」にする

local WorldText = {}

local function encode(args: { [string]: any }?): string
	if not args then
		return ""
	end
	local parts = {}
	for k, v in args do
		local value = string.gsub(tostring(v), "[;=]", " ")
		table.insert(parts, k .. "=" .. value)
	end
	table.sort(parts)
	return table.concat(parts, ";")
end

function WorldText.decode(s: string?): { [string]: string }
	local args = {}
	if not s or s == "" then
		return args
	end
	for pair in string.gmatch(s, "[^;]+") do
		local k, v = string.match(pair, "^([^=]+)=(.*)$")
		if k and v then
			args[k] = v
		end
	end
	return args
end

-- 翻訳する文字
function WorldText.set(label: Instance, key: string, args: { [string]: any }?)
	label:SetAttribute("LocRaw", nil)
	label:SetAttribute("LocArgs", encode(args))
	label:SetAttribute("LocKey", key)
end

-- 翻訳しない文字（プレイヤーが付けた名前など）
function WorldText.raw(label: Instance, text: string)
	label:SetAttribute("LocKey", nil)
	label:SetAttribute("LocArgs", nil)
	label:SetAttribute("LocRaw", text)
end

function WorldText.prompt(prompt: Instance, actionKey: string, objectKey: string?, args: { [string]: any }?)
	prompt:SetAttribute("LocArgs", encode(args))
	prompt:SetAttribute("LocObject", objectKey)
	prompt:SetAttribute("LocAction", actionKey)
end

return WorldText
