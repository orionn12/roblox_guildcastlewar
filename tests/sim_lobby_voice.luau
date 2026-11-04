--!strict
-- ロビーのボイス（設計書4.7・11/4 ユーザー決定）：いまいる場所の全員に届く。
-- 大広間は大広間の全員（標準ボイスで、近い人ほど大きく聞こえる）、旗の部屋はその部屋の全員、
-- ギルド/個別ルームは部屋の全員（この2つは距離に関係なく同じ音量）。前の試合の味方かどうかは関係ない。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
local Signal = getmetatable(rt.services.Players.PlayerAdded)
rt:mountProject("lobby.project.json")
local rep = rt.game:GetService("ReplicatedStorage")
rt.requireInstance(rep.Shared.Net).setup()
local allowed = {}
roblox.implementMethod("AudioDeviceInput", "SetUserIdAccessList", function(self, ids)
	allowed[self] = table.clone(ids)
end)
local characterSignals = {}
roblox.implementProperty("Player", "CharacterAdded", function(self)
	characterSignals[self] = characterSignals[self] or Signal.new(rt)
	return characterSignals[self]
end)
local players = {}
-- 1,2：前の試合で同じ陣営／3：別の陣営／4：一度も戦っていない／5：ボイスの資格なし
local previous = { "m1:red", "m1:red", "m1:blue", nil, "m1:red" }
for i = 1, 5 do
	local p = roblox.Instance.new("Player")
	p.Name, p.UserId = "Lobby" .. i, i
	p.Parent = rt.game:GetService("Players")
	p:SetAttribute("AllyChatId", previous[i])
	p:SetAttribute("LobbyZone", "hall")
	-- 標準ボイス（EnableDefaultVoice=true）が作る距離つきの入力
	local default = roblox.Instance.new("AudioDeviceInput")
	default.Name, default.Parent = "AudioDeviceInput", p
	table.insert(players, p)
end
rt.services.Players.GetPlayers = function()
	return table.clone(players)
end
rt.services.VoiceChatService.IsVoiceEnabledForUserIdAsync = function(_, id)
	return id <= 4
end
local voice = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.VoiceService)
voice.start(true)
rt:run(1)
local function input(p)
	return p:FindFirstChild("GuildVoiceInput")
end
local function default(p)
	return p:FindFirstChild("AudioDeviceInput")
end
-- 大広間：標準ボイス（距離つき）の届け先に入っているか。直接の線は使わない
local function near(speaker, listener): boolean
	return table.find(allowed[default(speaker)] or {}, listener.UserId) ~= nil
end
local function hears(speaker, listener): boolean
	local device = input(speaker)
	if not device or not table.find(allowed[device] or {}, listener.UserId) then
		return false
	end
	for _, wire in device:GetChildren() do
		if wire.TargetInstance.Player == listener then
			return true
		end
	end
	return false
end
local a, b, c, d, e = table.unpack(players)
-- 大広間：前の試合の陣営や戦歴に関係なく全員に、標準ボイス（近い人ほど大きい）で届く
for _, s in { a, b, c, d } do
	for _, l in { a, b, c, d } do
		if s ~= l then
			assert(near(s, l), `大広間では全員に距離つきで届く（{s.Name}→{l.Name}）`)
		end
	end
	assert(not near(s, e), "ボイスの資格がない人には届かない")
	assert(#allowed[default(s)] == 4, "標準ボイスの届け先は大広間の3人＋本人（録音のため・D-10）")
	assert(#allowed[input(s)] == 0 and #input(s):GetChildren() == 0, "大広間では同じ音量の直接の線を使わない")
	assert(#default(s):GetChildren() == 0, "標準ボイスの入力にはゲームから線を足さない（距離の減り方はRobloxの標準）")
end
assert(not input(e), "資格のない人は音声機器を作らない")
assert(#allowed[default(e)] == 0, "資格のない人の標準ボイスは誰にも届けない")
-- 旗の部屋：その部屋の全員だけ。大広間とほかの部屋には届かない
a:SetAttribute("LobbyZone", "room1")
c:SetAttribute("LobbyZone", "room1")
d:SetAttribute("LobbyZone", "room2")
voice.refresh()
assert(hears(a, c) and hears(c, a), "同じ旗の部屋の人どうしは届く（前の試合で別の陣営でも）")
assert(not hears(a, b) and not hears(b, a), "部屋の中と大広間は届かない（前の試合の味方でも）")
assert(not hears(a, d) and not hears(d, c), "別の部屋には届かない")
assert(#allowed[default(a)] == 0 and #allowed[default(c)] == 0, "部屋に入ると距離つきの声は誰にも届けない")
assert(
	#allowed[input(b)] == 0 and #allowed[default(b)] == 0 and #allowed[input(d)] == 0,
	"その場所に1人だけなら誰にも届かない（本人も許可しない）"
)
-- 部屋を出ると、大広間の人と話せる
a:SetAttribute("LobbyZone", "hall")
voice.refresh()
assert(
	near(a, b) and near(b, a) and not hears(a, c) and not near(a, c),
	"部屋を出ると大広間の人と距離つきでつながり、部屋の人とは切れる"
)
assert(#input(a):GetChildren() == 0, "大広間に戻ると直接の線を外す")
-- 場所が分からない人はどこにもつながない
d:SetAttribute("LobbyZone", nil)
voice.refresh()
assert(#allowed[input(d)] == 0 and #allowed[default(d)] == 0 and #input(d):GetChildren() == 0, "場所が分からないときは誰にもつながない")
-- ギルド/個別ルーム：部屋（サーバー）の全員
local lobby = roblox.Instance.new("Folder")
lobby.Name, lobby.Parent = "Lobby", rt.workspace
lobby:SetAttribute("RoomKind", "guild")
voice.refresh()
for _, s in { a, b, c, d } do
	for _, l in { a, b, c, d } do
		if s ~= l then
			assert(hears(s, l), `ギルド/個別ルームでは部屋の全員に届く（{s.Name}→{l.Name}）`)
		end
	end
	assert(#allowed[default(s)] == 0, "ギルド/個別ルームでは距離つきの声を使わない")
end
for _, p in { a, b, c, d } do
	for _, connection in input(p):GetChildren() do
		assert(connection.TargetInstance:IsA("AudioDeviceOutput"), "ロビーでも距離つきの声を使わず、出力へ直接つなぐ")
	end
end
-- 大広間の距離は、標準の聞き手をキャラクターの位置に置いて測る（11/4 実機：カメラの位置だと見下ろしの高さぶん遠く、
-- 6スタッド先の声もほぼ聞こえなかった）。ロビーのプレイス設定で SoundService.DefaultListenerLocation=Character
local project = require("@lune/serde").decode("json", require("@lune/fs").readFile("lobby.project.json"))
assert(project.tree.SoundService["$properties"].DefaultListenerLocation == "Character", "ロビーの聞き手はキャラクターの位置")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ ロビーのボイスはいまいる場所の全員（大広間は距離つき・旗の部屋とギルド/個別ルームは同じ音量）OK")
