--!strict
-- RemoteEvent / RemoteFunction の置き場所。サーバーが作り、クライアントは待って受け取る。

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

Net.Events = {
	"PrivateSettings", -- 本人だけに定型文の下書きを返す
	"TravelScreen", -- サーバー→クライアント：移動ヒントの表示・失敗時の解除
	"TestAccountReset",
	"StandUp", -- caller's own seat only; independent of jumping
	"RevealContacts",
	-- 共通
	"Notify", -- サーバー → クライアント：お知らせ (text, kind)
	"CrossChat", -- サーバー → クライアント：別のサーバーから届いたギルド・同盟の文字チャット { k, id, n, t }
	"VoiceMode", -- クライアント→サーバー：near/guild/alliance/team。所属と資格はサーバーで確認。
	"GuildInviteOffer", -- サーバー発行の勧誘。本人の同意まで加入しない。
	-- ロビー
	"PaidGachaResult", -- 永続化後の購入抽選結果
	"LobbyState", -- サーバー → クライアント：プロフィール・掲示板
	-- 戦場
	"UseSkill", -- クライアント → サーバー：(slot, payload)
	"SkillResult", -- サーバー → クライアント：クールタイム開始など
	"BattleState", -- サーバー → クライアント：試合の状態
	"Fx", -- サーバー → クライアント：演出
	"Feed", -- サーバー → クライアント：撃破・占領などの告知
	"PlacePin", -- クライアント → サーバー：ピン
	"LeaveRoom", -- クライアント → サーバー：雑談ルームからロビーへ戻る
	"SaveSettings", -- クライアント → サーバー：設定（Settings.sanitize で整える）
	"ChangeJob", -- クライアント → サーバー：復活待ちの間に職業を変える（jobId）
	"SelectSet", -- クライアント → サーバー：復活待ちの間に装備セットを変える（setIndex）
	"Pin", -- サーバー → 味方クライアント：ピン
	"QuickChat", -- クライアント → サーバー：定型文の番号／サーバー → 味方クライアント：{ from, userId, phrase }
	"MapLayout", -- サーバー → クライアント：マップの形（ミニマップ用）
}

Net.Functions = {
	"QuickPhraseSettings", -- 本人の保存済み定型文を取得
	"PlayerMessage", -- メニュー内の自分の公開メッセージ（文字フィルター必須）
	"FriendInvite",
	"Operations",
	"AdminRoom",
	"EquipmentRequest",
	"PrivateDebug",
	"TestAccount",
	"LobbyRequest", -- クライアント → サーバー：(action, payload) -> result
	"GuildInvite", -- 頭上から勧誘/サーバー発行トークンへの同意
	"NextMatch", -- 雑談ルーム→同じチームの待合室（本人が押したときだけ）
	"StudioDebug", -- Studioだけ。公開サーバーではRemote自体を作らない。
}

local function folder(): Folder
	if RunService:IsServer() then
		local f = ReplicatedStorage:FindFirstChild("Remotes")
		if not f then
			local created = Instance.new("Folder")
			created.Name = "Remotes"
			created.Parent = ReplicatedStorage
			f = created
		end
		return f :: Folder
	end
	return ReplicatedStorage:WaitForChild("Remotes") :: Folder
end

-- サーバーの起動時に一度呼ぶ
function Net.setup()
	local f = folder()
	for _, name in Net.Events do
		if not f:FindFirstChild(name) then
			local e = Instance.new("RemoteEvent")
			e.Name = name
			e.Parent = f
		end
	end
	for _, name in Net.Functions do
		if name == "StudioDebug" and not RunService:IsStudio() and workspace:GetAttribute("PrivateDebugOwner") == nil then
			continue
		end
		if not f:FindFirstChild(name) then
			local e = Instance.new("RemoteFunction")
			e.Name = name
			e.Parent = f
		end
	end
end

function Net.event(name: string): RemoteEvent
	assert(table.find(Net.Events, name), "未登録のイベント: " .. name)
	return folder():WaitForChild(name) :: RemoteEvent
end

function Net.func(name: string): RemoteFunction
	assert(table.find(Net.Functions, name), "未登録の関数: " .. name)
	return folder():WaitForChild(name) :: RemoteFunction
end

-- 1人あたりの呼び出し回数を制限する（サーバー用）
function Net.rateLimiter(perSecond: number, burst: number, onDenied: ((Player) -> ())?)
	local buckets: { [Player]: { tokens: number, at: number } } = {}
	game:GetService("Players").PlayerRemoving:Connect(function(p)
		buckets[p] = nil
	end)
	return function(player: Player): boolean
		local now = os.clock()
		local b = buckets[player]
		if not b then
			b = { tokens = burst, at = now }
			buckets[player] = b
		end
		b.tokens = math.min(burst, b.tokens + (now - b.at) * perSecond)
		b.at = now
		if b.tokens < 1 then
			if onDenied then
				onDenied(player)
			end
			return false
		end
		b.tokens -= 1
		return true
	end
end

return Net
