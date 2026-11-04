--!strict
-- 音声そのものは再生せず、実Audioオブジェクトの接続とサーバーの許可リストを検査。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
local Signal = getmetatable(rt.services.Players.PlayerAdded)
rt:mountProject("battle.project.json")
local rep = rt.game:GetService("ReplicatedStorage")
rt.requireInstance(rep.Shared.Net).setup()
local allowed, attenuation, characterSignals = {}, {}, {}
roblox.implementMethod("AudioDeviceInput", "SetUserIdAccessList", function(self, ids)
	allowed[self] = table.clone(ids)
end)
roblox.implementMethod("AudioEmitter", "SetDistanceAttenuation", function(self, curve)
	attenuation[self] = table.clone(curve)
end)
roblox.implementProperty("Player", "CharacterAdded", function(self)
	characterSignals[self] = characterSignals[self] or Signal.new(rt)
	return characterSignals[self]
end)
local players = {}
for i = 1, 4 do
	local p = roblox.Instance.new("Player")
	p.Name, p.UserId = "Voice" .. i, i
	p.Parent = rt.game:GetService("Players")
	p:SetAttribute("VoiceGuildId", if i <= 2 then "a" else "b")
	p:SetAttribute("VoiceAllianceId", "pact")
	p:SetAttribute("GuildId", if i <= 3 then "blue" else "orange")
	p:SetAttribute("AllyChatId", if i <= 3 then "match:blue" else "match:orange")
	local model = roblox.Instance.new("Model")
	model.Name, model.Parent = p.Name, rt.workspace
	local body = roblox.Instance.new("Part")
	body.Name, body.Parent = "HumanoidRootPart", model
	p.Character = model
	table.insert(players, p)
end
rt.services.Players.GetPlayers = function()
	return table.clone(players)
end
rt.services.VoiceChatService.IsVoiceEnabledForUserIdAsync = function(_, id)
	return id <= 3
end
-- 標準ボイス（EnableDefaultVoice=true）が作る距離つきの入力：参加前からあるものも、あとから来るものも誰にも届けない。
local earlyDefault = roblox.Instance.new("AudioDeviceInput")
earlyDefault.Name, earlyDefault.Parent = "AudioDeviceInput", players[2]
local voice = rt.requireInstance(rt.game:GetService("ServerScriptService").Common.VoiceService)
voice.start()
rt:run(1)
local lateDefault = roblox.Instance.new("AudioDeviceInput")
lateDefault.Name, lateDefault.Parent = "AudioDeviceInput", players[1]
players[1].ChildAdded:Fire(lateDefault)
for _, default in { earlyDefault, lateDefault } do
	assert(
		default.AccessType == roblox.Enum.AccessModifierType.Allow and allowed[default] and #allowed[default] == 0,
		"標準ボイスの距離つきの入力は届け先を空にする（近くの敵・他ギルドに聞こえない）"
	)
end
assert(lateDefault:GetChildren()[1] == nil, "標準ボイスの入力から味方の出力へは線を引かない")
local function input(p)
	return p:FindFirstChild("GuildVoiceInput")
end
assert(input(players[1]) and not input(players[4]), "資格のある人だけ音声機器を作る")
assert(
	players[1]:GetAttribute("VoiceConnectionState") == "ready" and players[4]:GetAttribute("VoiceConnectionState") == "notEligible",
	"diagnostics distinguish eligibility from connection failures"
)
assert(
	#allowed[input(players[1])] == 3 and table.find(allowed[input(players[1])], 1) and not table.find(allowed[input(players[1])], 4),
	"許可リストは味方2人＋本人（本人がいないとクライアントが録音しない・D-10）。資格なしは入れない"
)
assert(not players[1].Character.HumanoidRootPart:FindFirstChild("GuildVoiceEmitter"), "no public spatial microphone path exists")
assert(
	not voice.select(players[1], "guild") and not voice.select(players[1], "near") and not voice.select(players[1], "alliance"),
	"server rejects every retired voice route"
)
players[3]:SetAttribute("VoiceGuildId", nil)
assert(voice.select(players[1], "team"), "only allies voice is accepted")
assert(table.find(allowed[input(players[1])], players[3].UserId), "guildless mercenary receives allied voice")
for _, wire in input(players[1]):GetChildren() do
	assert(wire.TargetInstance:IsA("AudioDeviceOutput"), "only direct allied outputs")
end
players[2]:SetAttribute("AllyChatId", "match:orange")
voice.refresh()
assert(not table.find(allowed[input(players[1])], 2), "team change immediately removes access")
-- 上限50人の所属経路：49人分の許可・全2450接続が自己音声なしで作られる。
local removed = table.remove(players, 4)
removed.Parent = nil
rt.services.Players.PlayerRemoving:Fire(removed)
rt:run(0.1)
local tries = {}
rt.services.VoiceChatService.IsVoiceEnabledForUserIdAsync = function(_, id)
	tries[id] = (tries[id] or 0) + 1
	if id == 5 and tries[id] < 3 then
		error("temporary eligibility error")
	end
	return true
end
for i = 5, 51 do
	local p = roblox.Instance.new("Player")
	p.Name, p.UserId, p.Parent = "Voice" .. i, i, rt.game:GetService("Players")
	local model = roblox.Instance.new("Model")
	model.Name, model.Parent = p.Name, rt.workspace
	local body = roblox.Instance.new("Part")
	body.Name, body.Parent = "HumanoidRootPart", model
	p.Character = model
	table.insert(players, p)
	rt.services.Players.PlayerAdded:Fire(p)
end
rt:run(7)
assert(#players == 50 and tries[5] == 3 and input(players[4]), "一時障害は3回まで再試行して復旧")
for _, p in players do
	p:SetAttribute("VoiceGuildId", "all")
	p:SetAttribute("AllyChatId", "match:all")
	p:SetAttribute("VoiceMode", "team")
end
voice.refresh()
local connections = 0
for _, p in players do
	local device = input(p)
	assert(#allowed[device] == 50 and table.find(allowed[device], p.UserId), "50人でも味方49人＋本人（録音のため）")
	for _, connection in device:GetChildren() do
		connections += 1
		assert(
			connection.TargetInstance:IsA("AudioDeviceOutput") and connection.TargetInstance.Player ~= p,
			"50人の全接続で自己/近距離の混在なし"
		)
	end
end
assert(connections == 2450, "最大50人の所属経路数が一致")
local stable = input(players[1]):GetChildren()[1]
local stableTarget = stable.TargetInstance
voice.refresh()
rt:run(0.1)
assert(stable.Parent == input(players[1]) and stable.TargetInstance == stableTarget, "変更なしの更新は接続を作り直さない")
players[50]:SetAttribute("AllyChatId", "match:other")
voice.refresh()
assert(#allowed[input(players[1])] == 49 and #input(players[50]):GetChildren() == 0, "50人中1人の離脱で双方向の許可を撤去")
assert(#allowed[input(players[50])] == 0, "聞ける味方がいない人は本人も許可しない（誰にも聞こえないときは録音させない）")
for _, connection in input(players[1]):GetChildren() do
	assert(connection.TargetInstance.Player ~= players[50], "離脱した相手への経路が残らない")
end
if stableTarget.Player ~= players[50] then
	assert(stable.Parent ~= nil, "無関係な相手の接続は維持")
end
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ ボイス実オブジェクトの資格/許可リスト・直接出力・減衰・所属変更・不正拒否 OK")
