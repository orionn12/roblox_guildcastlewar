-- 追放されたメンバーは、そのギルドの部屋から外れる（抜けたギルドの一員として出撃しない）
local Runtime = require("./sim/Runtime")
local rt = Runtime.new()
rt:mountProject("lobby.project.json")
rt:runServerScript("Lobby")
rt:run(1)
local a, b = rt:addPlayer("Master"), rt:addPlayer("Member")
rt:run(2)
local function req(p, action, payload)
	rt:run(2.1)
	-- #370: explicit queue membership below is a server fixture, not a public selector.
	if action == "joinFlag" then
		local maker = rt.requireInstance(rt.game.ServerScriptService.Lobby.Matchmaker)
		local gid = if type(payload) == "table" then payload.guildId else payload
		local allowed, reason = maker.joinFlag(p, gid)
		return { ok = allowed, message = if reason then { key = reason } else nil }
	end
	return rt:invokeServer("LobbyRequest", p, action, payload)
end
assert(req(a, "chooseStarter", "warrior").ok, "starter A")
assert(req(b, "chooseStarter", "mage").ok, "starter B")
assert(req(a, "createGuild", { name = "追放確認団", color = 1 }).ok, "guild created")
local code = req(a, "getState").profile.guild.id
assert(req(b, "joinGuild", code).ok, "B applies")
assert(req(a, "decideRequest", { userId = b.UserId, accept = true, guildId = code }).ok, "A approves")
req(b, "getState")
assert(req(a, "joinFlag", code).ok, "A opens the guild room")
assert(req(b, "joinFlag", code).ok, "B joins the guild room")
rt:run(4)
assert(req(b, "getState").board.myFlag == code, "B is in the room")
local before = #rt:remoteFired("Notify")
assert(req(a, "manageMember", { action = "kick", userId = b.UserId, guildId = code }).ok, "A kicks B")
rt:run(4)
local st = req(b, "getState")
assert(st.board.myFlag == nil, "the kicked member is removed from the guild's room")
local told = false
local fired = rt:remoteFired("Notify")
for i = before + 1, #fired do
	local m = fired[i].args[1]
	if fired[i].to == b and type(m) == "table" and m.key == "flag.removedNotMember" then
		told = true
	end
end
assert(told, "the kicked member is told why")
-- 未所属になった B は、傭兵として（参加範囲が開いていれば）また入れる
assert(req(b, "joinFlag", code).ok, "B can rejoin as a mercenary")
rt:run(4)
assert(req(b, "getState").board.myFlag == code, "B is back as a mercenary")
req(a, "getState")
rt:run(4)
assert(req(b, "getState").board.myFlag == code, "a mercenary is not removed by the sync")

-- 別のギルドを解散・脱退しても、いま入っている（ほかのギルドの）部屋からは外れない
-- B は自分だけのギルドを作り（作ると傭兵の部屋からは外れる）、A のギルドにも入って A の部屋に入る。
-- B が自分だけのギルドを解散しても、A の部屋に残る
assert(req(b, "createGuild", { name = "解散確認団", color = 2 }).ok, "B creates its own guild")
local codeB = req(b, "getState").profile.guild.id
assert(req(b, "joinGuild", code).ok, "B applies to A's guild again")
assert(req(a, "decideRequest", { userId = b.UserId, accept = true, guildId = code }).ok, "A approves B again")
req(b, "getState")
assert(req(b, "switchGuild", code).ok, "B selects A's guild before deploying")
assert(req(b, "joinFlag", code).ok, "B joins A's room as a member")
rt:run(4)
assert(req(b, "getState").board.myFlag == code, "B is in A's room")
-- 主ギルドを A のギルドにしてから、自分のギルドを（画面と同じく ID の文字列で）解散する：主ギルドではなく、指定したギルドを解散する
assert(req(b, "switchGuild", code).ok, "B makes A's guild its main guild")
assert(req(b, "dissolveGuild", codeB).ok, "B dissolves its own guild (by id string, like the guild screen)")
local afterDissolve = req(b, "getState").profile
assert(
	table.find(afterDissolve.guildIds, code) and not table.find(afterDissolve.guildIds, codeB),
	"the guild named in the request is dissolved, not the main guild"
)
rt:run(4)
assert(req(b, "getState").board.myFlag == code, "dissolving another guild does not remove B from A's room")
-- A は B の 2 つ目のギルドにも入る。A がそれを抜けても、自分のギルドの部屋に残る
assert(req(b, "createGuild", { name = "脱退確認団", color = 3 }).ok, "B creates another guild")
local codeC = req(b, "getState").profile.guild.id
assert(req(a, "joinGuild", codeC).ok, "A applies to B's guild")
assert(req(b, "decideRequest", { userId = a.UserId, accept = true, guildId = codeC }).ok, "B approves A")
req(a, "getState")
rt:run(4)
assert(req(a, "getState").board.myFlag == code, "A is in its own guild's room")
assert(req(a, "leaveGuild", codeC).ok, "A leaves B's guild (by id string, like the guild screen)")
local afterLeave = req(a, "getState").profile
assert(table.find(afterLeave.guildIds, code) and not table.find(afterLeave.guildIds, codeC), "A leaves the guild named in the request, not its main guild")
rt:run(4)
assert(req(a, "getState").board.myFlag == code, "leaving another guild does not remove A from its own guild's room")
assert(#rt.errors == 0, table.concat(rt.errors, "\n"))
print("✓ 追放されたメンバーと部屋のテスト OK")
