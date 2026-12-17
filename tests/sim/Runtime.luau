-- Roblox サーバーの動きを Lune の上で真似する実行環境（統合テスト用）。
-- Studio が無くても、サーバーのコードを丸ごと動かして「エラーなく試合が回るか」を確かめるためのもの。
--
-- 真似しているもの
--  ・時間：早回しできるスケジューラ（task.spawn / delay / wait / defer、os.clock、GetServerTimeNow）
--  ・イベント：Heartbeat、PlayerAdded、Humanoid.Died、RemoteEvent、BindableEvent など
--  ・Players とプレイヤー（LoadCharacterAsync でキャラを作る）
--  ・Humanoid の移動（MoveTo の方向へ WalkSpeed で進む。壁の手前で止まる）
--  ・workspace:Raycast（部品を回転した箱として判定）
--  ・DataStore / MemoryStore は「使えない」ことにして、コード側のメモリ上の代わりを使わせる
-- 真似していないもの：物理演算、クライアント、テレポート
--
-- Lune の Instance は Position に既定値が無いので、読み込むときに
-- 「root.Position」「part.Position」を「.CFrame.Position」に置き換えている（本番のコードは変えない）。

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Stores = require("./Stores")

local Instance = roblox.Instance
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

local Runtime = {}

-- Lune では同じインスタンスでも取り出すたびに別の値になるので、表のキーには固定の ID を使う
local nextSimId = 0
local simOwners: { [number]: any } = {}
local function keyOf(inst): number
	local id = inst:GetAttribute("__simid")
	-- Clone は属性も写すので、写された番号を持つ別のインスタンスには新しい番号を付ける（本物は別々の信号・移動）。
	if id and simOwners[id] ~= nil and simOwners[id] ~= inst then
		id = nil
	end
	if not id then
		nextSimId += 1
		id = nextSimId
		inst:SetAttribute("__simid", id)
	end
	simOwners[id] = inst
	return id
end
Runtime.keyOf = keyOf

-- シグナル -----------------------------------------------------------------

local Signal = {}
Signal.__index = Signal

function Signal.new(rt)
	return setmetatable({ rt = rt, handlers = {}, waiting = {} }, Signal)
end

function Signal:Connect(fn)
	local entry = { fn = fn, connected = true }
	table.insert(self.handlers, entry)
	-- つなぐ前に届いていたもの（RemoteEvent はつながるまで保留される）
	if self.pending then
		local pending = self.pending
		self.pending = nil
		for _, args in pending do
			self.rt:spawn(fn, table.unpack(args, 1, args.n))
		end
	end
	return {
		Connected = true,
		Disconnect = function(conn)
			entry.connected = false
			conn.Connected = false
		end,
	}
end

function Signal:Once(fn)
	local conn
	conn = self:Connect(function(...)
		conn:Disconnect()
		fn(...)
	end)
	return conn
end

function Signal:Fire(...)
	if self.queueUntilConnected and #self.handlers == 0 then
		self.pending = self.pending or {}
		table.insert(self.pending, table.pack(...))
		return
	end
	for _, h in table.clone(self.handlers) do
		if h.connected then
			self.rt:spawn(h.fn, ...)
		end
	end
	local waiting = self.waiting
	self.waiting = {}
	for _, co in waiting do
		self.rt:resume(co, ...)
	end
end

function Signal:Wait()
	table.insert(self.waiting, coroutine.running())
	return coroutine.yield()
end

-- 実行環境 -----------------------------------------------------------------

function Runtime.new(options)
	local rt = {
		now = 0,
		baseTime = 1_790_000_000,
		queue = {}, -- { at, co, args }
		errors = {},
		tagged = {}, -- タグ → 付けたもの
		tagSignals = {}, -- タグ → 付けたときの知らせ
		tags = {},
		analytics = {},
		friends = {},
		warnings = {},
		prints = {},
		remotes = {}, -- 名前 → { fired = { ... } }
		humanoids = {},
		watchers = {}, -- Destroying を待っているインスタンス
		players = {},
		nextUserId = 1000,
		modules = {},
		modulePaths = {},
		sources = {}, -- Lune の fs はコルーチンの中だと待ちが発生するので、先に読んでおく
		options = options or {},
	}

	-- スケジューラ -----------------------------------------------------------
	function rt:resume(co, ...)
		local ok, err = coroutine.resume(co, ...)
		if not ok then
			table.insert(self.errors, debug.traceback(co, tostring(err)))
		end
	end

	function rt:spawn(fn, ...)
		local co = type(fn) == "thread" and fn or coroutine.create(fn)
		self:resume(co, ...)
		return co
	end

	function rt:schedule(delay, co, ...)
		table.insert(self.queue, { at = self.now + math.max(delay or 0, 0), co = co, args = table.pack(...) })
	end

	local task = {}
	function task.spawn(fn, ...)
		return rt:spawn(fn, ...)
	end
	function task.defer(fn, ...)
		local co = type(fn) == "thread" and fn or coroutine.create(fn)
		rt:schedule(0, co, ...)
		return co
	end
	function task.delay(t, fn, ...)
		local co = coroutine.create(fn)
		rt:schedule(t, co, ...)
		return co
	end
	function task.wait(t)
		local d = t or 0.03
		local co = coroutine.running()
		rt:schedule(d, co, d)
		return coroutine.yield()
	end
	function task.cancel(co)
		for i = #rt.queue, 1, -1 do
			if rt.queue[i].co == co then
				table.remove(rt.queue, i)
			end
		end
	end
	rt.task = task

	local heartbeat = Signal.new(rt)
	local fakeOs = setmetatable({
		clock = function()
			return rt.now
		end,
		time = function()
			return math.floor(rt.baseTime + rt.now)
		end,
	}, { __index = os })

	-- 1 ステップ進める
	function rt:step(dt)
		self.now += dt
		-- 期限の来たタスク
		local due = {}
		local rest = {}
		for _, item in self.queue do
			if item.at <= self.now then
				table.insert(due, item)
			else
				table.insert(rest, item)
			end
		end
		self.queue = rest
		table.sort(due, function(a, b)
			return a.at < b.at
		end)
		for _, item in due do
			if coroutine.status(item.co) == "suspended" then
				self:resume(item.co, table.unpack(item.args, 1, item.args.n))
			end
		end
		self:stepHumanoids(dt)
		self:checkDestroyed()
		heartbeat:Fire(dt)
	end

	function rt:run(seconds, dt)
		local d = dt or 0.1
		local target = self.now + seconds
		while self.now < target do
			self:step(d)
		end
	end

	-- DataModel と サービス --------------------------------------------------
	local game = Instance.new("DataModel")
	local teleportData = setmetatable({}, { __mode = "k" })
	roblox.implementMethod("TeleportOptions", "SetTeleportData", function(self, value)
		teleportData[self] = value
	end)
	roblox.implementMethod("TeleportOptions", "GetTeleportData", function(self)
		return teleportData[self]
	end)
	local workspace = game:GetService("Workspace")
	rt.game = game
	rt.workspace = workspace

	local function signalProperty(className, propName, queue)
		local store = {}
		roblox.implementProperty(className, propName, function(self)
			local k = keyOf(self)
			local s = store[k]
			if not s then
				s = Signal.new(rt)
				s.queueUntilConnected = queue == true
				store[k] = s
			end
			return s
		end)
		return store
	end

	local bubbleCallback = nil
	roblox.implementProperty("TextChatService", "OnBubbleAdded", function()
		return bubbleCallback
	end, function(_, callback)
		bubbleCallback = callback
	end)
	local chatCallbacks = {}
	rt.chatCallbacks = chatCallbacks
	rt.chatJoins = {}
	rt.chatSends = {}
	roblox.implementMethod("TextChatService", "CanUserChatAsync", function()
		return rt.chatAllowed ~= false
	end)
	roblox.implementMethod("Humanoid", "SetStateEnabled", function(self, state, enabled)
		self:SetAttribute("__state_" .. state.Name, enabled)
	end)
	roblox.implementMethod("TextBox", "CaptureFocus", function(self)
		self:SetAttribute("__simFocused", true)
		self.Focused:Fire()
	end)
	roblox.implementMethod("TextBox", "ReleaseFocus", function(self, enterPressed)
		if self:GetAttribute("__simFocused") then
			self:SetAttribute("__simFocused", false)
			self.FocusLost:Fire(enterPressed == true)
		end
	end)
	roblox.implementMethod("TextChannel", "SendAsync", function(self, text, metadata)
		table.insert(rt.chatSends, { channel = self, text = text, metadata = metadata })
		if rt.onChatSend then
			return rt.onChatSend(self, text, metadata)
		end
		return { Status = roblox.Enum.TextChatMessageStatus.Success }
	end)
	roblox.implementProperty("TextChannel", "ShouldDeliverCallback", function(self)
		return chatCallbacks[keyOf(self)]
	end, function(self, fn)
		chatCallbacks[keyOf(self)] = fn
	end)
	roblox.implementMethod("TextChannel", "AddUserAsync", function(self, id)
		local existing = self:FindFirstChild(tostring(id))
		if existing then
			return existing, false
		end
		if rt.onChatAdd then
			local fn = rt.onChatAdd
			rt.onChatAdd = nil
			fn()
		end
		local source = roblox.Instance.new("TextSource")
		source.Name, source.UserId, source.Parent = tostring(id), id, self
		-- 入った順（Robloxの標準タブは最後に入ったチャンネルほど前に並ぶ。11/9 実機）
		table.insert(rt.chatJoins, { channel = self, id = id })
		return source, true
	end)
	-- イベント
	signalProperty("Instance", "ChildAdded")
	signalProperty("Sound", "Ended")
	-- Roblox permits nil here; Lune's native Ref setter currently does not.
	local soundGroups = {}
	roblox.implementProperty("Sound", "RuntimeSoundGroup", function(self)
		return soundGroups[keyOf(self)]
	end, function(self, group)
		soundGroups[keyOf(self)] = group
	end)
	roblox.implementMethod("Sound", "Play", function() end)
	roblox.implementMethod("Sound", "Stop", function() end)
	signalProperty("ProximityPrompt", "Triggered")
	signalProperty("ProximityPrompt", "PromptShown")
	signalProperty("ProximityPrompt", "PromptHidden")
	signalProperty("Humanoid", "Died")
	signalProperty("Humanoid", "HealthChanged")
	signalProperty("Humanoid", "Running")
	-- Avatar assets are not downloaded in Lune; expose the real API surface so
	-- an unadorned fixture takes the intentional missing-armor fallback path.
	roblox.implementMethod("Humanoid", "GetAccessories", function(humanoid)
		local accessories = {}
		for _, child in humanoid.Parent:GetChildren() do
			if child:IsA("Accessory") then
				table.insert(accessories, child)
			end
		end
		return accessories
	end)
	-- Track playback state only; real asset loading/poses are covered in Studio.
	roblox.implementMethod("Animator", "LoadAnimation", function(_, animation)
		local track = { Animation = animation, IsPlaying = false, Speed = 1, Length = 1 }
		function track:Play()
			self.IsPlaying = true
		end
		function track:Stop()
			self.IsPlaying = false
		end
		function track:AdjustSpeed(speed)
			self.Speed = speed
		end
		function track:Destroy()
			self.IsPlaying = false
		end
		return track
	end)
	local destroying = signalProperty("Instance", "Destroying")
	signalProperty("Instance", "DescendantAdded")
	signalProperty("Instance", "DescendantRemoving")
	signalProperty("Part", "Touched")
	rt.commandTriggered = signalProperty("TextChatCommand", "Triggered")
	signalProperty("TextChatService", "MessageReceived")
	signalProperty("BindableEvent", "Event")
	local serverEvent = signalProperty("RemoteEvent", "OnServerEvent")
	signalProperty("RemoteEvent", "OnClientEvent", true)
	roblox.implementMethod("BindableEvent", "Fire", function(self, ...)
		local s = self.Event
		s:Fire(...)
	end)
	local function remoteLog(self)
		local log = rt.remotes[self.Name]
		if not log then
			log = { fired = {} }
			rt.remotes[self.Name] = log
		end
		return log
	end
	roblox.implementMethod("RemoteEvent", "FireClient", function(self, player, ...)
		table.insert(remoteLog(self).fired, { to = player, args = table.pack(...) })
		rt:deliver(self, player, ...)
	end)
	roblox.implementMethod("RemoteEvent", "FireAllClients", function(self, ...)
		table.insert(remoteLog(self).fired, { to = "all", args = table.pack(...) })
		rt:deliver(self, "all", ...)
	end)
	local invokeHandlers = {}
	roblox.implementProperty("RemoteFunction", "OnServerInvoke", function(self)
		return invokeHandlers[keyOf(self)]
	end, function(self, fn)
		invokeHandlers[keyOf(self)] = fn
	end)
	rt.serverEvent = serverEvent
	rt.invokeHandlers = invokeHandlers

	-- メソッド
	roblox.implementMethod("Instance", "WaitForChild", function(self, name, _timeout)
		local c = self:FindFirstChild(name)
		if not c then
			error(`WaitForChild: {self:GetFullName()}.{name} がありません`, 2)
		end
		return c
	end)
	roblox.implementMethod("Model", "PivotTo", function(self, target)
		local primary = self.PrimaryPart
		local pivot = if primary then primary.CFrame else nil
		if not pivot then
			local root = self:FindFirstChild("HumanoidRootPart")
			pivot = if root then root.CFrame else CFrame.new()
		end
		local delta = target * pivot:Inverse()
		for _, d in self:GetDescendants() do
			if d:IsA("BasePart") then
				d.CFrame = delta * d.CFrame
			end
		end
	end)
	roblox.implementMethod("Model", "ScaleTo", function(self, scale)
		local previous = self:GetAttribute("__simModelScale") or 1
		local factor = scale / previous
		local pivot = self:GetPivot()
		for _, p in self:GetDescendants() do
			if p:IsA("BasePart") then
				local relative = pivot:ToObjectSpace(p.CFrame)
				p.Size *= factor
				p.CFrame = pivot * CFrame.new(relative.Position * factor) * relative.Rotation
			end
		end
		self:SetAttribute("__simModelScale", scale)
	end)
	roblox.implementMethod("Model", "GetPivot", function(self)
		local primary = self.PrimaryPart or self:FindFirstChild("HumanoidRootPart")
		return if primary then primary.CFrame else CFrame.new()
	end)
	roblox.implementMethod("Model", "GetBoundingBox", function(self)
		local lo, hi = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
		local found = false
		for _, child in self:GetDescendants() do
			if child:IsA("BasePart") then
				found = true
				for _, x in { -1, 1 } do
					for _, y in { -1, 1 } do
						for _, z in { -1, 1 } do
							local v = child.CFrame * Vector3.new(child.Size.X * x / 2, child.Size.Y * y / 2, child.Size.Z * z / 2)
							lo = Vector3.new(math.min(lo.X, v.X), math.min(lo.Y, v.Y), math.min(lo.Z, v.Z))
							hi = Vector3.new(math.max(hi.X, v.X), math.max(hi.Y, v.Y), math.max(hi.Z, v.Z))
						end
					end
				end
			end
		end
		return if found then CFrame.new((lo + hi) / 2) else self:GetPivot(), if found then hi - lo else Vector3.zero
	end)
	for _, cls in { "Part", "MeshPart" } do
		roblox.implementMethod(cls, "SetNetworkOwner", function() end)
	end
	-- Humanoid の移動
	local moveTargets = {}
	roblox.implementMethod("Humanoid", "MoveTo", function(self, pos)
		moveTargets[keyOf(self)] = pos
	end)
	roblox.implementMethod("Humanoid", "Move", function(self, dir)
		self:SetAttribute("__simMoveDirection", dir)
		if dir.Magnitude < 1e-3 then
			moveTargets[keyOf(self)] = nil
		end
	end)
	roblox.implementMethod("Humanoid", "TakeDamage", function(self, n)
		self.Health = math.max(0, self.Health - n)
	end)
	-- workspace
	roblox.implementMethod("ParticleEmitter", "Emit", function(self, count)
		self:SetAttribute("TestEmitted", (self:GetAttribute("TestEmitted") or 0) + count)
	end)
	roblox.implementMethod("Workspace", "GetServerTimeNow", function()
		return rt.baseTime + rt.now
	end)

	local function canQuery(part)
		local ok, v = pcall(function()
			return part.CanQuery
		end)
		return not ok or v ~= false
	end

	-- 回転した箱とレイの交差（ローカル座標でスラブ判定）
	local function rayBox(origin, dir, part)
		local cf = part.CFrame
		local size = part.Size
		local o = cf:PointToObjectSpace(origin)
		local d = cf:VectorToObjectSpace(dir)
		local tmin, tmax = 0, 1
		for _, axis in { "X", "Y", "Z" } do
			local half = size[axis] / 2
			local oa, da = o[axis], d[axis]
			if math.abs(da) < 1e-9 then
				if oa < -half or oa > half then
					return nil
				end
			else
				local t1 = (-half - oa) / da
				local t2 = (half - oa) / da
				if t1 > t2 then
					t1, t2 = t2, t1
				end
				tmin = math.max(tmin, t1)
				tmax = math.min(tmax, t2)
				if tmin > tmax then
					return nil
				end
			end
		end
		return tmin
	end

	roblox.implementMethod("Workspace", "Raycast", function(_self, origin, direction, params)
		rt.raycasts = (rt.raycasts or 0) + 1 -- 負荷確認用の回数
		local candidates = {}
		local roots = if params then params.IncludeInstances or params.FilterDescendantsInstances or {} else { workspace }
		for _, r in roots do
			pcall(function()
				if r:IsA("BasePart") then
					table.insert(candidates, r)
				end
				for _, d in r:GetDescendants() do
					if d:IsA("BasePart") then
						table.insert(candidates, d)
					end
				end
			end)
		end
		local best, bestT = nil, math.huge
		for _, p in candidates do
			local excluded = false
			for _, root in (params and params.ExcludeInstances) or {} do
				if p == root or p:IsDescendantOf(root) then
					excluded = true
					break
				end
			end
			local queryable = if params and params.RespectCanCollide then p.CanCollide else canQuery(p)
			if not excluded and queryable then
				local t = rayBox(origin, direction, p)
				if t and t < bestT then
					best, bestT = p, t
				end
			end
		end
		if not best then
			return nil
		end
		return { Instance = best, Position = origin + direction * bestT, Normal = Vector3.new(0, 1, 0), Distance = direction.Magnitude * bestT }
	end)
	roblox.implementMethod("Workspace", "GetPartBoundsInRadius", function()
		return {}
	end)

	-- 壁との衝突だけを見る簡単な移動
	local wallFolder = nil
	function rt:stepHumanoids(dt)
		if not wallFolder or not pcall(function()
			return wallFolder.Parent
		end) or wallFolder.Parent == nil then
			local castle = workspace:FindFirstChild("Castle")
			wallFolder = castle and castle:FindFirstChild("Walls")
		end
		-- 本物のエンジンと同じく、複製されたキャラ（兵士のひな形の複製など）も動かす。
		local known = {}
		for _, info in self.humanoids do
			known[info.model] = true
		end
		for _, model in workspace:GetChildren() do
			if model:IsA("Model") and not known[model] then
				local h = model:FindFirstChildOfClass("Humanoid")
				local root = model:FindFirstChild("HumanoidRootPart")
				if h and root then
					keyOf(h) -- 写された番号なら、ここで新しくなる
					self.humanoids[h] = { root = root, dead = false, distance = 0, blocked = 0, model = model }
					self:watchDestroy(model)
				end
			end
		end
		for h, info in self.humanoids do
			local alive, health = pcall(function()
				return h.Health
			end)
			if not alive then
				self.humanoids[h] = nil
			else
				if health <= 0 and not info.dead then
					info.dead = true
					local s = h.Died
					s:Fire()
				end
				local hk = keyOf(h)
				local target = moveTargets[hk]
				local root = info.root
				if not info.dead and target and pcall(function()
					return root.CFrame
				end) then
					local pos = root.CFrame.Position
					local flat = Vector3.new(target.X - pos.X, 0, target.Z - pos.Z)
					local speed = h.WalkSpeed
					if flat.Magnitude < 0.5 then
						moveTargets[hk] = nil
					elseif speed > 0 then
						local step = math.min(flat.Magnitude, speed * dt)
						local dir = flat.Unit
						local blocked = false
						if wallFolder then
							local hit = workspace:Raycast(pos + Vector3.new(0, -1, 0), dir * (step + 1.2), { FilterDescendantsInstances = { wallFolder } })
							blocked = hit ~= nil
						end
						if not blocked then
							local newPos = pos + dir * step
							local nextFrame = CFrame.lookAt(newPos, newPos + dir)
							-- Lune は関節を解かない。姿勢を検査するときだけ、未固定の体・装備も同じ剛体として運ぶ。
							if self.followBody then
								local transform = nextFrame * root.CFrame:Inverse()
								for _, body in info.model:GetDescendants() do
									if body:IsA("BasePart") and body ~= root and not body.Anchored then
										body.CFrame = transform * body.CFrame
									end
								end
							end
							root.CFrame = nextFrame
							info.distance += step
						else
							info.blocked += 1
						end
					end
				end
			end
		end
	end

	function rt:watchDestroy(inst)
		self.watchers[inst] = keyOf(inst)
	end

	function rt:checkDestroyed()
		for inst, k in self.watchers do
			local ok = pcall(function()
				return inst.Name
			end)
			if not ok then
				self.watchers[inst] = nil
				local s = destroying[k]
				if s then
					s:Fire()
				end
			end
		end
	end

	-- キャラ（R15 の代わりの簡単な形）
	local function makeCharacter(name)
		local model = Instance.new("Model")
		model.Name = name
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Size = Vector3.new(2, 2, 1)
		root.LocalTransparencyModifier = 0
		root.CFrame = CFrame.new(0, 3, 0)
		local torso = Instance.new("Part")
		torso.Name, torso.Size, torso.CFrame = "UpperTorso", Vector3.new(2, 1.6, 1), root.CFrame
		torso.LocalTransparencyModifier = 0
		torso.Parent = model
		root.Parent = model
		local head = Instance.new("Part")
		head.Name = "Head"
		head.Size = Vector3.new(1, 1, 1)
		head.LocalTransparencyModifier = 0
		head.CFrame = CFrame.new(0, 4.5, 0)
		head.Parent = model
		local humanoid = Instance.new("Humanoid")
		humanoid.Health = 100
		humanoid.MaxHealth = 100
		humanoid.WalkSpeed = 16
		humanoid.MoveDirection = Vector3.zero
		humanoid.Sit = false
		humanoid.Parent = model
		model.PrimaryPart = root
		rt.humanoids[humanoid] = { root = root, dead = false, distance = 0, blocked = 0, model = model }
		rt:watchDestroy(model)
		return model
	end
	rt.makeCharacter = makeCharacter

	-- Players（プレイヤーは表で真似する）
	local playerAdded = Signal.new(rt)
	local playerRemoving = Signal.new(rt)
	local Players
	Players = {
		PlayerAdded = playerAdded,
		PlayerRemoving = playerRemoving,
		CharacterAutoLoads = false,
		GetPlayers = function()
			local list = {}
			for _, p in rt.players do
				if p.Parent then
					table.insert(list, p)
				end
			end
			return list
		end,
		GetPlayerByUserId = function(_, id)
			for _, p in rt.players do
				if p.UserId == id then
					return p
				end
			end
			return nil
		end,
		CreateHumanoidModelFromDescription = function(_, _desc, _rig)
			return makeCharacter("Bot")
		end,
	}
	Players.LocalPlayer = nil

	-- beforeJoin(p)：PlayerAdded の前に呼ぶ（クライアントを先に作っておくときに使う）
	function rt:addPlayer(name, beforeJoin)
		self.nextUserId += 1
		local attributes = {}
		local attrSignals = {}
		local p
		p = {
			UserId = self.nextUserId,
			LocaleId = "ja-jp",
			Name = name,
			DisplayName = name,
			Parent = Players,
			Character = nil,
			Team = nil,
			CharacterAdded = Signal.new(rt),
			SetAttribute = function(_, k, v)
				local changed = attributes[k] ~= v
				attributes[k] = v
				if changed and attrSignals[k] then
					attrSignals[k]:Fire()
				end
			end,
			GetAttributeChangedSignal = function(_, k)
				attrSignals[k] = attrSignals[k] or Signal.new(rt)
				return attrSignals[k]
			end,
			GetPropertyChangedSignal = function(_, _prop)
				return Signal.new(rt)
			end,
			-- フレンド：rt.friends["a:b"] = true（どちら向きでもよい）
			IsFriendsWith = function(self2, uid)
				return rt.friends[self2.UserId .. ":" .. uid] == true or rt.friends[uid .. ":" .. self2.UserId] == true
			end,
			IsFriendsWithAsync = function(self2, uid)
				return rt.friends[self2.UserId .. ":" .. uid] == true or rt.friends[uid .. ":" .. self2.UserId] == true
			end,
			GetAttribute = function(_, k)
				return attributes[k]
			end,
			Kick = function(self2, reason)
				table.insert(rt.warnings, `Kick {self2.Name}: {reason}`)
				self2.Parent = nil
			end,
			LoadCharacterAsync = function(self2)
				if self2.Character then
					-- Roblox と同じく、Destroy の時点で Destroying を起こす
					local old = self2.Character
					local k = old:GetAttribute("__simid")
					local s = k and destroying[k]
					if s then
						s:Fire()
					end
					pcall(function()
						old:Destroy()
					end)
				end
				local c = makeCharacter(self2.Name)
				c.Parent = workspace
				self2.Character = c
				self2.CharacterAdded:Fire(c)
			end,
			IsA = function(_, cls)
				return cls == "Player"
			end,
		}
		table.insert(self.players, p)
		if beforeJoin then
			beforeJoin(p)
		end
		playerAdded:Fire(p)
		return p
	end

	function rt:removePlayer(p)
		playerRemoving:Fire(p)
		p.Parent = nil
		if p.Character then
			-- Roblox と同じく、Destroy の時点で Destroying を起こす
			local k = p.Character:GetAttribute("__simid")
			local s = k and destroying[k]
			if s then
				s:Fire()
			end
			pcall(function()
				p.Character:Destroy()
			end)
		end
	end

	-- 使えないサービス（コード側の代わりを使わせる）
	local function unavailable(name)
		return function()
			error(name .. " はテスト環境では使えません")
		end
	end

	-- 本番モード（options.live）：DataStore / MemoryStore / 予約サーバー / テレポートを真似し、Studio ではないことにする
	local live = rt.options.live == true
	rt.stores = if live then Stores.new(rt, rt.options.storeSnapshot) else nil
	rt.teleports = {}
	rt.reserved = 0
	rt.published = {} -- MessagingService:PublishAsync の記録 { topic, data }
	rt.subscriptions = {} -- topic → 受け取る関数の一覧
	-- ほかのサーバーから MessagingService で届いたことにする
	function rt:deliverMessage(topic, data)
		for _, cb in rt.subscriptions[topic] or {} do
			rt:spawn(function()
				cb({ Data = data, Sent = rt.now })
			end)
		end
	end

	local services = {
		Players = Players,
		VoiceChatService = {
			IsVoiceEnabledForUserIdAsync = function(_, _userId)
				return false -- 音声の経路検査は、資格と機器を専用のfixtureで与える。
			end,
		},
		RunService = {
			Heartbeat = heartbeat,
			Stepped = heartbeat,
			RenderStepped = heartbeat,
			PreSimulation = heartbeat,
			IsStudio = function()
				return not live
			end,
			IsServer = function()
				return true
			end,
			IsClient = function()
				return false
			end,
		},
		DataStoreService = if live
			then {
				GetDataStore = function(_, name)
					return rt.stores.dataStore(name)
				end,
				GetOrderedDataStore = function(_, name)
					return rt.stores.orderedStore(name)
				end,
			}
			else { GetDataStore = unavailable("DataStore"), GetOrderedDataStore = unavailable("DataStore") },
		MemoryStoreService = if live
			then {
				GetSortedMap = function(_, name)
					return rt.stores.sortedMap(name)
				end,
			}
			else { GetSortedMap = unavailable("MemoryStore"), GetHashMap = unavailable("MemoryStore") },
		PhysicsService = {
			RegisterCollisionGroup = function() end,
			CollisionGroupSetCollidable = function() end,
		},
		-- 数字の記録（Metrics）。送られた内容を rt.analytics に残す
		AnalyticsService = {
			LogOnboardingFunnelStepEvent = function(_, player, step, stepName)
				table.insert(rt.analytics, { kind = "onboarding", userId = player.UserId, step = step, name = stepName })
			end,
			LogCustomEvent = function(_, player, name, value, fields)
				table.insert(rt.analytics, { kind = "custom", userId = player.UserId, name = name, value = value, fields = fields })
			end,
			LogEconomyEvent = function(_, player, flow, currency, amount, balance, transaction, sku)
				assert(typeof(amount) == "number" and typeof(balance) == "number" and typeof(transaction) == "string", "LogEconomyEvent の引数")
				table.insert(rt.analytics, {
					kind = "economy",
					userId = player.UserId,
					flow = flow.Name,
					currency = currency,
					amount = amount,
					balance = balance,
					transaction = transaction,
					sku = sku,
				})
			end,
		},
		-- タグ：付けたものを覚え、GetTagged で返す（親が外れたものは除く）。付けたときに知らせる
		CollectionService = {
			AddTag = function(_, inst, tag)
				rt.tags[tag] = (rt.tags[tag] or 0) + 1
				rt.tagged[tag] = rt.tagged[tag] or {}
				if not table.find(rt.tagged[tag], inst) then
					table.insert(rt.tagged[tag], inst)
					local sig = rt.tagSignals[tag]
					if sig then
						sig:Fire(inst)
					end
				end
			end,
			RemoveTag = function(_, inst, tag)
				local list = rt.tagged[tag]
				local i = list and table.find(list, inst)
				if i then
					table.remove(list, i)
				end
			end,
			HasTag = function(_, inst, tag)
				return rt.tagged[tag] ~= nil and table.find(rt.tagged[tag], inst) ~= nil
			end,
			GetTagged = function(_, tag)
				local out = {}
				for _, inst in rt.tagged[tag] or {} do
					local ok, parent = pcall(function()
						return inst.Parent
					end)
					if ok and parent ~= nil then
						table.insert(out, inst)
					end
				end
				return out
			end,
			GetInstanceAddedSignal = function(_, tag)
				rt.tagSignals[tag] = rt.tagSignals[tag] or Signal.new(rt)
				return rt.tagSignals[tag]
			end,
			GetInstanceRemovedSignal = function(_, _tag)
				return Signal.new(rt)
			end,
		},
		TextService = {
			FilterStringAsync = function(_, text)
				return {
					GetNonChatStringForBroadcastAsync = function()
						return text
					end,
				}
			end,
		},
		TeleportService = {
			TeleportAsync = if live
				then function(_, placeId, players, options)
					local names = {}
					for _, p in players do
						table.insert(names, p.Name)
					end
					local code = nil
					if options then
						code = options.ReservedServerAccessCode
					end
					table.insert(
						rt.teleports,
						{ placeId = placeId, players = names, accessCode = code, data = if options then options:GetTeleportData() else nil, at = rt.now }
					)
				end
				else unavailable("Teleport"),
			ReserveServer = if live
				then function(_, placeId)
					rt.reserved += 1
					return `code-{placeId}-{rt.reserved}`, `psid-{rt.reserved}`
				end
				else unavailable("Teleport"),
			TeleportInitFailed = Signal.new(rt),
			-- 移動の画面：渡したときの写しを残す（rt.teleportGuis）。着いた先の写しは rt.arrivingTeleportGui
			SetTeleportGui = function(_, gui)
				rt.teleportGuis = rt.teleportGuis or {}
				table.insert(rt.teleportGuis, gui:Clone())
			end,
			GetArrivingTeleportGui = function()
				local gui = rt.arrivingTeleportGui
				rt.arrivingTeleportGui = nil
				return gui
			end,
		},
		-- サーバーを越える連絡（ギルド・同盟の文字チャット）。同じ模擬サーバーの購読者に少し遅れて届ける。
		-- ほかのサーバーから届いたことにするには rt:deliverMessage(topic, data)
		MessagingService = {
			PublishAsync = function(_, topic, data)
				table.insert(rt.published, { topic = topic, data = data })
				for _, cb in rt.subscriptions[topic] or {} do
					rt:spawn(function()
						cb({ Data = data, Sent = rt.now })
					end)
				end
			end,
			SubscribeAsync = function(_, topic, cb)
				rt.subscriptions[topic] = rt.subscriptions[topic] or {}
				table.insert(rt.subscriptions[topic], cb)
				return { Disconnect = function() end }
			end,
		},
		MarketplaceService = { PromptProductPurchase = function() end },
		PolicyService = {
			GetPolicyInfoForPlayerAsync = function()
				return { ArePaidRandomItemsRestricted = rt.options.paidRandomRestricted == true }
			end,
		},
		HttpService = {
			GenerateGUID = function()
				return string.format("%08x-sim", math.random(0, 0x7fffffff))
			end,
			JSONEncode = function(_, v)
				return serde.encode("json", v)
			end,
			JSONDecode = function(_, v)
				return serde.decode("json", v)
			end,
		},
	}

	local bindToClose = {}
	rt.bindToClose = bindToClose

	-- 足りない型
	local Random = {}
	Random.__index = Random
	function Random.new(seed)
		return setmetatable({ seed = seed }, Random)
	end
	function Random:NextNumber(a, b)
		local r = math.random()
		if a then
			return a + (b - a) * r
		end
		return r
	end
	function Random:NextInteger(a, b)
		return math.random(a, b)
	end
	local RaycastParams = {
		new = function()
			return { FilterType = roblox.Enum.RaycastFilterType.Exclude, FilterDescendantsInstances = {} }
		end,
	}
	local TweenInfo = {
		new = function(time, ...)
			return { Time = time or 1, args = table.pack(...) }
		end,
	}

	local function makeGame(serviceTable)
		return setmetatable({
			JobId = rt.options.jobId or "sim-job",
			PrivateServerId = rt.options.privateServerId or "",
			PlaceId = rt.options.placeId or 0,
			GameId = rt.options.gameId or 0,
			GetService = function(_, name)
				return serviceTable[name] or game:GetService(name)
			end,
			BindToClose = function(_, fn)
				table.insert(bindToClose, fn)
			end,
		}, {
			__index = function(_, k)
				return game[k]
			end,
		})
	end

	local function makeValues(gameProxy)
		return {
			-- 標準ライブラリ
			math = math,
			string = string,
			table = table,
			coroutine = coroutine,
			bit32 = bit32,
			utf8 = utf8,
			buffer = buffer,
			debug = debug,
			select = select,
			pairs = pairs,
			ipairs = ipairs,
			next = next,
			type = type,
			typeof = typeof,
			tostring = tostring,
			tonumber = tonumber,
			pcall = pcall,
			xpcall = xpcall,
			error = error,
			assert = assert,
			setmetatable = setmetatable,
			getmetatable = getmetatable,
			rawget = rawget,
			rawset = rawset,
			rawequal = rawequal,
			rawlen = rawlen,
			unpack = table.unpack,
			newproxy = newproxy,
			__pos = function(x)
				if typeof(x) == "Instance" and x:IsA("BasePart") then
					return x.CFrame.Position
				end
				return x.Position
			end,
			-- Roblox
			game = gameProxy,
			workspace = workspace,
			Instance = {
				new = function(className, parent)
					local instance = Instance.new(className)
					if instance:IsA("BasePart") then
						instance.LocalTransparencyModifier = 0
					end
					if parent then
						instance.Parent = parent
					end
					return instance
				end,
			},
			Vector3 = Vector3,
			Vector2 = roblox.Vector2,
			CFrame = CFrame,
			Color3 = roblox.Color3,
			BrickColor = roblox.BrickColor,
			UDim2 = roblox.UDim2,
			UDim = roblox.UDim,
			Enum = roblox.Enum,
			ColorSequence = roblox.ColorSequence,
			ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
			NumberSequence = roblox.NumberSequence,
			NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
			NumberRange = roblox.NumberRange,
			TweenInfo = TweenInfo,
			Random = Random,
			RaycastParams = RaycastParams,
			OverlapParams = RaycastParams,
			task = task,
			os = fakeOs,
			warn = function(...)
				local parts = {}
				for i = 1, select("#", ...) do
					table.insert(parts, tostring(select(i, ...)))
				end
				table.insert(rt.warnings, table.concat(parts, " "))
			end,
			print = function(...)
				local parts = {}
				for i = 1, select("#", ...) do
					table.insert(parts, tostring(select(i, ...)))
				end
				table.insert(rt.prints, table.concat(parts, " "))
			end,
		}
	end

	-- サーバー側の読み込み先（モジュールはサーバーとクライアントで別々に読み込まれる）
	rt.server = { side = "server", modules = {}, values = makeValues(makeGame(services)) }
	rt.services = services
	rt.moduleInstances = {}

	-- モジュール（Rojo の project.json どおりに並べる） ------------------------
	-- 「x.Position」の読み取りを __pos(x) に置き換える（代入はそのまま）。
	-- __pos は部品なら CFrame.Position、それ以外（CFrame や入力など）はそのまま Position を返す
	local function transform(source)
		-- An alias bypasses Lune's built-in non-nullable Ref conversion.
		source = string.gsub(source, "%.SoundGroup(%f[^%w_])", ".RuntimeSoundGroup%1")
		source = string.gsub(source, "([%w_][%w_%.]*)%.Position(%s*)(=?)(=?)", function(name, spaces, eq1, eq2)
			if eq1 == "=" and eq2 ~= "=" then
				return nil -- 代入
			end
			return "__pos(" .. name .. ")" .. spaces .. eq1 .. eq2
		end)
		return source
	end

	local function loadScript(ctx, inst, path)
		local id = keyOf(inst)
		local cached = ctx.modules[id]
		if cached ~= nil then
			return cached.value
		end
		-- Lune は environment の metatable を使わないので、必要なものを直接入れる
		local env = table.clone(ctx.values)
		env.script = inst
		local dir = string.match(path, "^(.*)/[^/]+$")
		env.require = function(target)
			if type(target) == "string" then
				-- 文字列の require：このファイルからの相対パス
				local resolved = dir .. "/" .. string.gsub(target, "^%./", "")
				resolved = string.gsub(resolved, "/[^/]+/%.%./", "/")
				for mid, p in rt.modulePaths do
					if p == resolved .. ".luau" then
						return rt:require(ctx, rt.moduleInstances[mid])
					end
				end
				error("見つからない require: " .. target .. "（" .. resolved .. "）")
			end
			return rt:require(ctx, target)
		end
		-- Lune の task などが入り込まないよう、injectGlobals は切る
		local source = rt.sources[path]
		assert(source, "ソースを読み込んでいません: " .. path)
		local fn = luau.load(transform(source), { debugName = path, environment = env, injectGlobals = false })
		local value = fn()
		ctx.modules[id] = { value = value }
		return value
	end

	function rt:require(ctx, inst)
		local path = rt.modulePaths[keyOf(inst)]
		if not path then
			error("未登録のモジュール: " .. tostring(inst))
		end
		return loadScript(ctx, inst, path)
	end

	function rt.requireInstance(inst)
		return rt:require(rt.server, inst)
	end

	local function register(inst, path)
		local id = keyOf(inst)
		rt.modulePaths[id] = path
		rt.moduleInstances[id] = inst
	end

	local function mount(parent, name, path)
		if fs.isDir(path) then
			local initServer = path .. "/init.server.luau"
			local initClient = path .. "/init.client.luau"
			local inst
			if fs.isFile(initServer) then
				inst = Instance.new("Script")
				register(inst, initServer)
			elseif fs.isFile(initClient) then
				inst = Instance.new("LocalScript")
				register(inst, initClient)
			else
				inst = Instance.new("Folder")
			end
			inst.Name = name
			inst.Parent = parent
			for _, entry in fs.readDir(path) do
				if entry ~= "init.server.luau" and entry ~= "init.client.luau" then
					local child = path .. "/" .. entry
					if fs.isDir(child) then
						mount(inst, entry, child)
					elseif string.match(entry, "%.luau$") and not string.match(entry, "%.server%.luau$") and not string.match(entry, "%.client%.luau$") then
						local m = Instance.new("ModuleScript")
						m.Name = string.gsub(entry, "%.luau$", "")
						m.Parent = inst
						register(m, child)
					end
				end
			end
			return inst
		end
		error("フォルダがありません: " .. path)
	end

	function rt:mountProject(projectFile)
		local chat = self.game:GetService("TextChatService")
		for _, class in { "ChatInputBarConfiguration", "ChannelTabsConfiguration", "ChatWindowConfiguration", "BubbleChatConfiguration" } do
			if not chat:FindFirstChild(class) then
				local config = roblox.Instance.new(class)
				config.Name, config.Parent = class, chat
			end
		end
		local project = serde.decode("json", fs.readFile(projectFile))
		local function walk(node, inst)
			for key, child in node do
				if string.sub(key, 1, 1) ~= "$" and type(child) == "table" then
					if child["$path"] and fs.isDir(child["$path"]) then
						mount(inst, key, child["$path"])
					elseif not child["$path"] then
						local target = inst:FindFirstChild(key)
						if not target then
							local ok, svc = pcall(function()
								return game:GetService(key)
							end)
							target = if ok then svc else nil
							if not target then
								-- StarterPlayerScripts などサービスでない入れ物は作る
								local made, created = pcall(Instance.new, child["$className"] or key)
								if made then
									created.Name = key
									created.Parent = inst
									target = created
								end
							end
						end
						if target then
							walk(child, target)
						end
					end
				end
			end
		end
		walk(project.tree, game)
		for _, path in rt.modulePaths do
			rt.sources[path] = fs.readFile(path)
		end
		-- ロビー単体の既存試験では自動遷移を切り、専用試験で実際の遷移を検証する。
		if projectFile == "lobby.project.json" then
			local config = rt.requireInstance(game:GetService("ReplicatedStorage").Shared.Config)
			config.Lobby.StudioBattlePreview = rt.options.studioBattlePreview == true
		end
	end

	local function findPath(root, path)
		local inst = root
		for part in string.gmatch(path, "[^%.]+") do
			inst = inst and inst:FindFirstChild(part)
		end
		return inst
	end

	-- サーバーの起動スクリプトを走らせる
	function rt:runServerScript(path)
		local inst = findPath(game:FindFirstChild("ServerScriptService"), path)
		assert(inst, "スクリプトが見つかりません: " .. path)
		self:spawn(function()
			loadScript(rt.server, inst, rt.modulePaths[keyOf(inst)])
		end)
	end

	-- クライアント（1 人分）------------------------------------------------
	signalProperty("TextButton", "Activated")
	signalProperty("TextButton", "InputBegan")
	signalProperty("TextButton", "MouseEnter")
	signalProperty("TextButton", "SelectionGained")
	signalProperty("TextButton", "MouseLeave")
	signalProperty("TextBox", "FocusLost")
	signalProperty("TextBox", "Focused")
	signalProperty("TextBox", "ReturnPressedFromOnScreenKeyboard")
	local propertySignals = setmetatable({}, { __mode = "k" })
	roblox.implementMethod("Instance", "GetPropertyChangedSignal", function(self, prop)
		local signals = propertySignals[self]
		if not signals then
			signals = {}
			propertySignals[self] = signals
		end
		if not signals[prop] then
			signals[prop] = Signal.new(rt)
		end
		return signals[prop]
	end)
	roblox.implementMethod("Instance", "GetAttributeChangedSignal", function(_self, _name)
		return Signal.new(rt)
	end)
	-- 画面上の位置（x, y はピクセル、z は奥行き）と、画面の中に入っているか。縦の視野 70 度・1280x720 として計算する
	-- テストで投影を決めたいときは rt.worldToViewport = function(camera, pos) return Vector3, onScreen end
	roblox.implementMethod("Camera", "WorldToViewportPoint", function(self, pos)
		if rt.worldToViewport then
			return rt.worldToViewport(self, pos)
		end
		local rel = self.CFrame:Inverse() * pos
		local depth = -rel.Z
		local okSize, size = pcall(function()
			return self.ViewportSize
		end)
		local w, h = if okSize then size.X else 1280, if okSize then size.Y else 720
		local f = (h / 2) / math.tan(math.rad(35))
		local d = if math.abs(depth) < 1e-6 then 1e-6 else depth
		local x = w / 2 + rel.X / d * f
		local y = h / 2 - rel.Y / d * f
		local onScreen = depth > 0 and x >= 0 and x <= w and y >= 0 and y <= h
		return Vector3.new(x, y, depth), onScreen
	end)
	roblox.implementMethod("Camera", "ViewportPointToRay", function(self, _x, _y)
		local cf = self.CFrame
		return { Origin = cf.Position, Direction = cf.LookVector }
	end)
	roblox.implementMethod("RemoteEvent", "FireServer", function(self, ...)
		local s = serverEvent[keyOf(self)]
		if s and rt.client then
			s:Fire(rt.client.player, ...)
		end
	end)
	roblox.implementMethod("RemoteFunction", "InvokeServer", function(self, ...)
		local fn = invokeHandlers[keyOf(self)]
		assert(fn, "OnServerInvoke がありません")
		return fn(rt.client.player, ...)
	end)
	-- サーバー → クライアントの配送（FireClient / FireAllClients から呼ぶ）
	function rt:deliver(remote, to, ...)
		local c = self.client
		if not c or (to ~= "all" and to ~= c.player) then
			return
		end
		local s = remote.OnClientEvent
		s:Fire(...)
	end

	-- options.touch = true でスマホとして動かす（タッチあり・キーボードとマウスなし）
	function rt:createClient(player, clientOptions)
		local touch = clientOptions ~= nil and clientOptions.touch == true
		local playerGui = Instance.new("PlayerGui")
		player.PlayerGui = playerGui
		player.WaitForChild = function(_, name)
			assert(name == "PlayerGui", "LocalPlayer:WaitForChild " .. name)
			return playerGui
		end
		player.FindFirstChild = function(_, name)
			return if name == "PlayerGui" then playerGui else nil
		end
		local cam = Instance.new("Camera")
		cam.CFrame = CFrame.new(0, 60, 30)
		cam.ViewportSize =
			roblox.Vector2.new(if clientOptions and clientOptions.touch then 844 else 1280, if clientOptions and clientOptions.touch then 390 else 720)
		cam.Parent = workspace
		workspace.CurrentCamera = cam
		local noop = function() end
		local uis = {
			TouchEnabled = touch,
			KeyboardEnabled = not touch,
			MouseEnabled = not touch,
			GamepadEnabled = false,
			GamepadConnected = Signal.new(rt),
			GamepadDisconnected = Signal.new(rt),
			LastInputTypeChanged = Signal.new(rt),
			InputBegan = Signal.new(rt),
			InputChanged = Signal.new(rt),
			InputEnded = Signal.new(rt),
			TouchPinch = Signal.new(rt),
			TextBoxFocusReleased = Signal.new(rt),
			WindowFocusReleased = Signal.new(rt),
			GetFocusedTextBox = function()
				for _, box in playerGui:GetDescendants() do
					if box.ClassName == "TextBox" and box:GetAttribute("__simFocused") then
						return box
					end
				end
				return nil
			end,
			GetMouseLocation = function()
				return roblox.Vector2.new(400, 300)
			end,
		}
		local prompt = Signal.new(rt)
		local clientServices = table.clone(services)
		clientServices.Players = setmetatable({ LocalPlayer = player }, { __index = services.Players })
		clientServices.RunService = {
			Heartbeat = heartbeat,
			RenderStepped = heartbeat,
			PreSimulation = heartbeat,
			Stepped = heartbeat,
			-- clientOptions.live：本番の端末（Studioではない）として動かす（11/19 保存した言語の待ち合わせの検査用）
			IsStudio = function()
				return not (clientOptions ~= nil and clientOptions.live == true)
			end,
			IsServer = function()
				return false
			end,
			IsClient = function()
				return true
			end,
			BindToRenderStep = function(_, _name, _priority, fn)
				heartbeat:Connect(fn)
			end,
			UnbindFromRenderStep = noop,
		}
		clientServices.UserInputService = uis
		clientServices.ContextActionService = {
			BindActionAtPriority = function(_, _name, callback, _touchButton, _priority, ...)
				local keys = { ... }
				uis.InputBegan:Connect(function(input)
					if table.find(keys, input.KeyCode) then
						callback(_name, roblox.Enum.UserInputState.Begin, input)
					end
				end)
				uis.InputEnded:Connect(function(input)
					if table.find(keys, input.KeyCode) then
						callback(_name, roblox.Enum.UserInputState.End, input)
					end
				end)
				uis.InputChanged:Connect(function(input)
					if table.find(keys, input.KeyCode) then
						callback(_name, roblox.Enum.UserInputState.Change, input)
					end
				end)
			end,
		}
		rt.clientUis = uis
		clientServices.GuiService = {
			IsTenFootInterface = function()
				return false
			end,
		}
		clientServices.TweenService = {
			Create = function(_, inst, _info, goal)
				return {
					-- すぐに目標の値にする（途中の動きは真似しない）
					Play = function()
						for k, v in goal do
							pcall(function()
								inst[k] = v
							end)
						end
					end,
					Cancel = noop,
					Completed = Signal.new(rt),
				}
			end,
		}
		clientServices.SoundService = { PlayLocalSound = noop }
		clientServices.Debris = {
			AddItem = function(_, inst, t)
				task.delay(t or 10, function()
					pcall(function()
						inst:Destroy()
					end)
				end)
			end,
		}
		clientServices.ProximityPromptService = { PromptTriggered = prompt }
		-- SetCore/GetCore は値を覚える（標準チャット欄の開閉 ChatActive を検査するため。D-9）
		clientServices.StarterGui = {
			SetCoreGuiEnabled = noop,
			core = {},
			SetCore = function(self, key, value)
				self.core[key] = value
			end,
			GetCore = function(self, key)
				return self.core[key]
			end,
		}
		clientServices.LocalizationService = { RobloxLocaleId = (clientOptions and clientOptions.locale) or "ja-jp" }
		local ctx = {
			side = "client",
			player = player,
			modules = {},
			values = makeValues(makeGame(clientServices)),
			uis = uis,
			prompt = prompt,
			playerGui = playerGui,
		}
		self.client = ctx
		return ctx
	end

	function rt:runClientScript(ctx, path)
		local inst = findPath(game:FindFirstChild("StarterPlayer"), path)
		assert(inst, "スクリプトが見つかりません: " .. path)
		self:spawn(function()
			loadScript(ctx, inst, rt.modulePaths[keyOf(inst)])
		end)
	end

	-- 画面のボタンを押す（Activated を起こす）
	-- 入力欄の入力中（フォーカス）。false にすると FocusLost と UserInputService.TextBoxFocusReleased を起こす
	roblox.implementMethod("TextBox", "IsFocused", function(self)
		return self:GetAttribute("__simFocused") == true
	end)
	function rt:setFocus(box, focused, enterPressed)
		box:SetAttribute("__simFocused", if focused then true else nil)
		if focused then
			box.Focused:Fire()
		else
			local s = box.FocusLost
			s:Fire(enterPressed ~= false)
			if rt.clientUis then
				rt.clientUis.TextBoxFocusReleased:Fire(box)
			end
		end
	end

	function rt:click(button)
		local s = button.Activated
		s:Fire()
	end

	-- キー入力
	function rt:pressKey(keyCode)
		local c = self.client
		local input = { KeyCode = keyCode, UserInputType = roblox.Enum.UserInputType.Keyboard, Position = Vector3.new(400, 300, 0) }
		c.uis.InputBegan:Fire(input, false)
		c.uis.InputEnded:Fire(input, false)
	end

	-- クライアントからの RemoteEvent を真似する
	function rt:fireServer(remoteName, player, ...)
		local remote = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes"):FindFirstChild(remoteName)
		local s = serverEvent[keyOf(remote)]
		if s then
			s:Fire(player, ...)
		end
	end

	function rt:invokeServer(remoteName, player, ...)
		local remote = game:GetService("ReplicatedStorage"):FindFirstChild("Remotes"):FindFirstChild(remoteName)
		local fn = invokeHandlers[keyOf(remote)]
		assert(fn, remoteName .. " の OnServerInvoke がありません")
		local result = nil
		local done = false
		local args = table.pack(...)
		self:spawn(function()
			result = fn(player, table.unpack(args, 1, args.n))
			done = true
		end)
		local limit = self.now + 30
		while not done and self.now < limit do
			self:step(0.1)
		end
		return result
	end

	function rt:remoteFired(name)
		local log = self.remotes[name]
		return if log then log.fired else {}
	end

	rt.Signal = Signal
	return rt
end

return Runtime
