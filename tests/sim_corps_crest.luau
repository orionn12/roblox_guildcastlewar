--!strict
-- 11/28ユーザー（#447）：遠征兵団・城塞兵団の印は紋章の絵。城の大旗・兵士のマント・頭上の札に同じ絵が出る。
local Runtime = require("./sim/Runtime")
local rt = Runtime.new({ live = true, privateServerId = "crest-case", jobId = "crest-case" })
rt:mountProject("battle.project.json")
local shared, common = rt.game.ReplicatedStorage.Shared, rt.game.ServerScriptService.Common
local config = rt.requireInstance(shared.Config)
config.LobbyPlaceId, config.BattlePlaceId = 111, 222
config.Match.CountdownSeconds = 0.1
local corps = rt.requireInstance(shared.CorpsRules)
local images = {}
for _, id in corps.Order do
	local mark = assert(corps.mark(id), id .. " の印")
	assert(type(mark.image) == "number" and mark.image > 0 and mark.image == math.floor(mark.image), id .. " の紋章の絵の番号")
	images[id] = mark.image
end
assert(images.tmp_A ~= images.tmp_B, "両兵団で別の絵")
local bridge = rt.requireInstance(common.MatchBridge)
local first = rt:addPlayer("Lone")
bridge.setMatch("crest-case", {
	matchId = "crest",
	accessCode = "code",
	seed = 7,
	createdAt = rt.baseTime,
	initialOwner = "tmp_B",
	flags = {
		tmp_A = { name = "A", color = { 200, 60, 60 }, temporary = true, open = true },
		tmp_B = { name = "B", color = { 60, 110, 210 }, temporary = true, open = true },
	},
	members = { [tostring(first.UserId)] = "tmp_A" },
	mercenaries = { [tostring(first.UserId)] = true },
})
rt:runServerScript("Battle")
rt:run(2)
local function count(pattern: string, className: string, name: string?): number
	local n = 0
	for _, d in rt.workspace:GetDescendants() do
		if d:IsA(className) and (name == nil or d.Name == name) and string.find((d :: any).Image, pattern, 1, true) then
			n += 1
		end
	end
	return n
end
local a, b = tostring(images.tmp_A), tostring(images.tmp_B)
local _, built = rt.requireInstance(rt.game.ServerScriptService.Battle.MatchService).getMap()
assert(#built.flagLabels > 0, "大旗がある")
for _, label in built.flagLabels do
	assert(label.Text == "" and label:GetAttribute("LocKey") == corps.definition("tmp_B").key, "大旗には翻訳前の日本語を配信しない")
end
assert(count("id=" .. b, "ImageLabel", "MarkImage") > 0, "城塞兵団の城の大旗に紋章の絵")
assert(count("id=" .. a, "ImageLabel") > 0 and count("id=" .. b, "ImageLabel") > 0, "両兵団の兵士のマントと頭上の札に紋章の絵")
for _, d in rt.workspace:GetDescendants() do
	if d:IsA("ImageLabel") and d.Parent and d.Parent.Name == "SoldierCrest" then
		assert(string.find(d.Image, "rbxthumb://type=Asset&id=", 1, true) == 1, "マントの絵も番号の指定をそろえる: " .. d.Image)
	end
end
for _, d in rt.workspace:GetDescendants() do
	if d:IsA("ImageLabel") and d.Name == "MarkImage" then
		assert(not string.find(d.Image, "w=48", 1, true), "頭上の札の絵は読み込める大きさで指定する: " .. d.Image)
	end
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 遠征兵団・城塞兵団の紋章の絵（#447）")
