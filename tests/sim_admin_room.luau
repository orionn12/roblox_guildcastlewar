--!strict
local Runtime = require("./sim/Runtime")
local R = require("@lune/roblox")
local rt = Runtime.new({ live = true, jobId = "admin-room" })
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:run(1)
local owner = rt:addPlayer("Owner", function(p)
	p.UserId = 9704392268
end)
local other = rt:addPlayer("Other")
owner:LoadCharacterAsync()
other:LoadCharacterAsync()
rt:run(1)
local layout = rt.requireInstance(rt.game.ReplicatedStorage.Shared.AdminLayout)
assert(layout.contains(owner.Character:GetPivot().Position), "本人は管理者の部屋から開始")
assert(not layout.contains(other.Character:GetPivot().Position), "通常アカウントは通常ロビーから開始")
rt:run(0.6)
do
	-- 2026-10-20 会社：管理者の部屋の中は運営だけ速く移動できる
	local humanoid = owner.Character:FindFirstChildOfClass("Humanoid")
	assert(humanoid.WalkSpeed >= 48, `運営は管理者の部屋の中で速く動ける（{humanoid.WalkSpeed}）`)
	assert(other.Character:FindFirstChildOfClass("Humanoid").WalkSpeed < 30, "ほかの人は速くならない")
end
assert(not rt:invokeServer("AdminRoom", other, "enter"), "偽造した入室要求を拒否")
other.Character:PivotTo(R.CFrame.new(layout.Spawn))
rt:run(0.5)
assert(not layout.contains(other.Character:GetPivot().Position), "不正に侵入した通常プレイヤーを戻す")
for _, mode in { "public", "guild", "team" } do
	local rows = rt:invokeServer("AdminRoom", owner, "chat", mode, "room1")
	assert(typeof(rows) == "table" and #rows == 5, "3経路の配送をプレビュー")
	assert(rows[1].delivered, "同じ部屋の所属メンバーへ届く")
	assert(rows[2].delivered == (mode ~= "public"), "場所をまたぐと全体は届かず、同じ所属のチャットは届く（11/4 改定）")
	assert(rows[4].delivered == (mode == "public"), "敵には全体チャットだけ届く")
	rt:run(0.6)
end
assert(rt:invokeServer("AdminRoom", owner, "skill", "staff_fireball"), "運営室で未所持の技を一時的に試せる")
rt:run(0.6)
local combat = rt.requireInstance(rt.game.ServerScriptService.Common.CombatService)
assert(combat.entityOf(owner).actives[1] == "staff_fireball", "一時的な練習装備へ反映")
rt:run(3)
assert(owner.Character.Humanoid.WalkSpeed >= 48, "案山子の技使用後も管理者室の速足へ戻る")
local preview = combat.entityOf(owner)
preview.cooldowns[1] = rt.workspace:GetServerTimeNow() + 90
preview.gcdUntil = rt.workspace:GetServerTimeNow() + 1
assert(rt:invokeServer("AdminRoom", owner, "skill", "staff_sanctuary"), "switch the admin preview to another weapon")
assert(combat.useSkill(preview, 1, R.Vector3.new(0, 0, 1)), "new admin preview skill does not inherit the previous skill's cooldown")
rt:run(4.5)
local ctx = rt:createClient(owner)
rt:require(ctx, rt.game.ReplicatedStorage.ClientCommon.Fx).start()
local dummy
for _, e in combat.allEntities() do
	if e.guildId == "DUMMY" then
		dummy = e
		break
	end
end
assert(dummy, "practice has a registered dummy")
local stun = table.clone(rt.requireInstance(rt.game.ReplicatedStorage.Shared.Data.Weapons).byId.sword_bash)
stun.mechanic, stun.status = nil, { kind = "stun", duration = 3 }
combat.damageEntity(preview, dummy, stun, 10)
rt:run(0.3)
assert(dummy.model:GetAttribute("StatusStun"), "nested scarecrow accepts stun")
assert(rt.workspace.LocalFx:FindFirstChild("StunStar", true), "nested scarecrow displays its stun stars")
combat.unregister(owner.Character)
rt:run(0.6)
assert(owner.Character.Humanoid.WalkSpeed == 64, "leaving scarecrow combat inside the admin room keeps fast walk")
assert(rt:invokeServer("AdminRoom", owner, "exit"), "大広間に戻れる")
combat.guardMovement()
combat.guardMovement()
assert(not layout.contains(owner.Character:GetPivot().Position), "運営の正式な移動を不正移動と判定しない")
rt:run(0.6)
assert(not layout.contains(owner.Character:GetPivot().Position), "帰還位置は大広間")
assert(owner.Character:FindFirstChildOfClass("Humanoid").WalkSpeed < 30, "部屋を出たら移動の速さを戻す")
assert(rt:invokeServer("AdminRoom", owner, "enter"), "大広間の本人専用入口から再入室")
-- 同じロビープレースの小さなプライベートルームでも床の上へ戻す。
local practice = rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyPractice)
practice.stop()
rt.workspace.Lobby:Destroy()
rt.requireInstance(rt.game.ServerScriptService.Lobby.LobbyWorld).buildRoom({ kind = "private" })
rt:run(0.6)
assert(rt:invokeServer("AdminRoom", owner, "skill", "staff_ice"), "プライベートルームでも運営用練習場を必要時に起動")
local models = 0
for _, child in rt.workspace.Lobby.Practice:GetChildren() do
	if child:IsA("Model") then
		models += 1
	end
end
assert(models == 3 and not rt.workspace.Lobby.Practice:FindFirstChild("Floor"), "室外の公開練習場を増やさず運営用かかし3体だけ作る")
rt:run(0.6)
assert(rt:invokeServer("AdminRoom", owner, "exit"), "小さなルームにも帰還できる")
local pos = owner.Character:GetPivot().Position
assert(math.abs(pos.X) < 25 and math.abs(pos.Z) < 25, "帰還先がルームの床の範囲に収まる")
-- 2026-10-20 会社：管理者の部屋に通すのは最初の接続だけ。大広間で倒れて起き上がっても部屋へ戻さない
owner:LoadCharacterAsync()
rt:run(1)
assert(not layout.contains(owner.Character:GetPivot().Position), "最初の接続のあとは、起き上がっても管理者の部屋へ飛ばさない")
local momo = rt:addPlayer("MOMO511", function(p)
	p.UserId = 3844597244
end)
momo:LoadCharacterAsync()
rt:run(1)
assert(layout.contains(momo.Character:GetPivot().Position), "MOMO511 receives authorized administrator room access")
assert(rt:invokeServer("AdminRoom", momo, "exit"), "second admin can independently leave the room")
local mojkoone = rt:addPlayer("mojkoone", function(p)
	p.UserId = 3898935579
end)
mojkoone:LoadCharacterAsync()
rt:run(1)
assert(layout.contains(mojkoone.Character:GetPivot().Position), "mojkoone receives authorized administrator room access")
assert(rt:invokeServer("AdminRoom", mojkoone, "exit"), "third admin can independently leave the room")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("PASS 管理者の初期位置（最初だけ）・高速移動・侵入防止・4チャット配送・試し撃ち・大広間との往復")
