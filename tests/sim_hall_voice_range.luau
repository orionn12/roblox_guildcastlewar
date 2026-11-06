--!strict
-- 11/6 ユーザー指示：大広間の声の聞こえる範囲が狭い。Robloxの標準（6スタッドではっきり・30でかすか・120で聞こえない）より広げる。
-- 音声そのものは再生せず、ロビーのクライアントが各キャラクターの声の出どころに距離の減り方を設定することを確かめる。
local roblox = require("@lune/roblox")
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
local player = rt:addPlayer("HallListener")
rt:run(1)
local curves = {}
roblox.implementMethod("AudioEmitter", "SetDistanceAttenuation", function(self, curve)
	curves[self] = table.clone(curve)
end)
local ctx = rt:createClient(player)
local rep = rt.game.ReplicatedStorage
local config = rt.requireInstance(rep.Shared.Config)
local curve = config.Communication.HallVoiceAttenuation

-- 数値：近くのまとまり（30スタッド）は同じ大きさ、遠ざかるほど小さく、広間の幅（約130）で聞こえなくなる
local points = {}
for distance, volume in curve do
	table.insert(points, { distance, volume })
	assert(volume >= 0 and volume <= 1, "音量は0〜1")
end
table.sort(points, function(a, b)
	return a[1] < b[1]
end)
for i = 2, #points do
	assert(points[i][2] <= points[i - 1][2], "遠いほど大きくならない")
end
local function volumeAt(d: number): number
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if d <= b[1] then
			return a[2] + (b[2] - a[2]) * (d - a[1]) / (b[1] - a[1])
		end
	end
	return points[#points][2]
end
assert(volumeAt(30) >= 0.99, "30スタッドまでは近くと同じ大きさ（標準ではかすかだった）")
assert(volumeAt(60) >= 0.5, "60スタッドでも半分以上")
assert(volumeAt(120) > 0, "120スタッドでもまだ聞こえる（標準では聞こえなかった）")
assert(volumeAt(140) == 0, "広間の幅を大きく超えると聞こえない（大広間全体には広げない＝近いほど大きいは保つ）")

-- クライアント：すでにいるキャラクターと、あとから来たキャラクターの声の出どころに設定する
local function emitterFor(name: string)
	local model = roblox.Instance.new("Model")
	model.Name = name
	local head = roblox.Instance.new("Part")
	head.Name, head.Parent = "Head", model
	local emitter = roblox.Instance.new("AudioEmitter")
	emitter.Parent = head
	return model, emitter
end
local voice = rt:require(ctx, rep.ClientCommon.VoiceClient)
if not player.Character then
	player:LoadCharacterAsync()
end
local early = player.Character
assert(early, "仮のプレイヤーにキャラクターがある")
local earlyEmitter = roblox.Instance.new("AudioEmitter")
earlyEmitter.Parent = early
voice.start() -- 戦場など（lobby でない）では何もしない
assert(curves[earlyEmitter] == nil, "ロビー以外では設定しない")
voice.start(true)
assert(curves[earlyEmitter] and curves[earlyEmitter][30] == curve[30] and curves[earlyEmitter][130] == 0, "いるキャラクターの声に設定する")
local _, laterEmitter = emitterFor("Later")
voice.applyHallAttenuation(laterEmitter)
assert(curves[laterEmitter] and curves[laterEmitter][130] == 0, "あとから来た声の出どころにも設定する")
local part = roblox.Instance.new("Part")
voice.applyHallAttenuation(part) -- 声の出どころでないものは触らない
assert(curves[part] == nil, "声の出どころ以外には設定しない")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 大広間の声：30スタッドまで同じ大きさ・約130で聞こえない、ロビーのクライアントだけが設定")
