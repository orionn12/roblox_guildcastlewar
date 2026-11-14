--!strict
-- ロビーのクライアント側の状態（プロフィールと掲示板）と、サーバーへの頼みごと。

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Ui = require(game:GetService("ReplicatedStorage"):WaitForChild("ClientCommon"):WaitForChild("Ui"))

local State = {}

State.profile = nil :: { [string]: any }?
State.board = nil :: { [string]: any }?
State.serverOffset = 0 -- サーバーの os.time() との差
State.lastReadNotice = nil :: string?

local changed = Instance.new("BindableEvent")
State.Changed = changed.Event -- (what: "profile" | "board")

function State.markNoticeRead()
	local p = State.profile
	if p and p.guild and p.guild.notice then
		State.lastReadNotice = p.guild.notice
	else
		State.lastReadNotice = ""
	end
	-- 「profile」ではなく「notice」で知らせる（未読の印だけが変わる。profile で知らせると、最初の職業選び・案内・
	-- 前回の結果の窓を出す処理まで動き、開いている途中のギルドの窓が閉じられてしまう）
	changed:Fire("notice")
end

function State.hasUnreadNotice(): boolean
	local p = State.profile
	if not p or not p.guild then
		return false
	end
	local notice = p.guild.notice
	if not notice or notice == "" then
		return false
	end
	return State.lastReadNotice ~= notice
end

local requestFn = Net.func("LobbyRequest")

-- quietSuccess：成功の知らせを呼び出し側の画面で出すとき、上の通知を重ねない（失敗は出す）
function State.request(action: string, payload: any?, options: { quietSuccess: boolean? }?): { [string]: any }
	local ok, result = pcall(function()
		return requestFn:InvokeServer(action, payload)
	end)
	if not ok or typeof(result) ~= "table" then
		Ui.toast("common.network", "error")
		return { ok = false }
	end
	if result.message and not (result.ok and options and options.quietSuccess) then
		Ui.toast(result.message, if result.ok then "good" else "error")
	end
	return result
end

-- 読み込み前でも安全に読めるように（空の表を返す）
function State.getProfile(): { [string]: any }
	return State.profile or {}
end

function State.getBoard(): { [string]: any }
	return State.board or {}
end

function State.serverNow(): number
	return os.time() + State.serverOffset
end

-- 同時に何回呼ばれても、読み込みは1回にまとめる（#84）。読み込み中に呼ばれたら、その結果を待って返す
local refreshing = false
local lastRefreshOk = false
function State.refresh(): boolean
	if refreshing then
		while refreshing do
			task.wait(0.05)
		end
		return lastRefreshOk
	end
	refreshing = true
	local r = State.request("getState")
	refreshing = false
	lastRefreshOk = r.ok == true and r.profile ~= nil
	if r.ok and r.profile then
		State.profile = r.profile
		State.board = r.board
		if r.profile.serverTime then
			State.serverOffset = r.profile.serverTime - os.time()
		end
		changed:Fire("profile")
		changed:Fire("board")
		return true
	end
	return false
end

function State.start()
	Net.event("LobbyState").OnClientEvent:Connect(function(data: any)
		if data.serverTime then
			State.serverOffset = data.serverTime - os.time()
		end
		if data.profile then
			State.profile = data.profile
			if data.profile.serverTime then
				State.serverOffset = data.profile.serverTime - os.time()
			end
			changed:Fire("profile")
		end
		if data.board then
			State.board = data.board
			changed:Fire("board")
		end
	end)
	Net.event("Notify").OnClientEvent:Connect(function(message: any, kind: string?)
		Ui.toast(message, kind)
	end)
	task.spawn(function()
		for _ = 1, 20 do
			local r = State.request("getState")
			if r.ok and r.profile then
				State.profile = r.profile
				State.board = r.board
				changed:Fire("profile")
				changed:Fire("board")
				return
			end
			task.wait(1)
		end
	end)
end

return State
