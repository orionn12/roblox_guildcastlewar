--!strict
-- 技ごとの小さな立体画（設計書 2.2・#186：技51・パッシブ40のそれぞれに、その技に合った別々の絵）。
-- 外部画像権限に依存せず、HUD/装備/ガチャで共通使用。技・パッシブごとに「何を描くか」（モチーフ）を決めて組み立てる。
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Catalog = require(Shared.SystemCatalog)
local Weapons = require(Shared.Data.Weapons)
local Art = {}

local colors = {
	onehand_sword = Color3.fromRGB(105, 188, 225),
	twohand_sword = Color3.fromRGB(229, 159, 87),
	bow = Color3.fromRGB(180, 204, 127),
	trap = Color3.fromRGB(223, 178, 94),
	dagger = Color3.fromRGB(185, 141, 208),
	stealth = Color3.fromRGB(124, 108, 211),
	onehand_staff = Color3.fromRGB(237, 135, 89),
	twohand_staff = Color3.fromRGB(105, 176, 228),
	prayer = Color3.fromRGB(129, 213, 181),
	scripture = Color3.fromRGB(232, 213, 141),
}
local elemental = {
	fire = Color3.fromRGB(245, 115, 50),
	water = Color3.fromRGB(117, 207, 249),
	wind = Color3.fromRGB(158, 232, 203),
	earth = Color3.fromRGB(190, 148, 97),
	light = Color3.fromRGB(255, 233, 155),
	dark = Color3.fromRGB(153, 103, 223),
}
local STEEL = Color3.fromRGB(212, 224, 233)
local DARK = Color3.fromRGB(37, 45, 65)
local GREEN = Color3.fromRGB(110, 220, 120)
local POISON = Color3.fromRGB(96, 178, 60)
local RED = Color3.fromRGB(225, 70, 70)
local GOLD = Color3.fromRGB(235, 196, 92)
local WOOD = Color3.fromRGB(150, 104, 62)
local ICE = Color3.fromRGB(190, 236, 255)
local WHITE = Color3.fromRGB(245, 245, 240)

-- 描くための道具 -------------------------------------------------------------

type Pen = {
	tint: Color3,
	part: (name: string, size: Vector3, pos: Vector3, color: Color3, angle: number?) -> Part,
	line: (a: Vector3, b: Vector3, color: Color3, width: number?) -> (),
	ring: (radius: number, start: number, sweep: number, color: Color3, center: Vector3?, width: number?) -> (),
	ball: (pos: Vector3, size: number, color: Color3) -> Part,
}

local function v(x: number, y: number, z: number?): Vector3
	return Vector3.new(x, y, z or 0)
end

-- 剣の刃と鍔
local function blade(p: Pen, at: Vector3, angle: number, length: number?, color: Color3?)
	local len = length or 2.8
	local dir = Vector3.new(-math.sin(angle), math.cos(angle), 0)
	p.part("Blade", Vector3.new(0.26, len, 0.22), at + dir * 0.3, color or STEEL, angle)
	p.part("Guard", Vector3.new(1, 0.18, 0.35), at - dir * (len / 2 - 0.3), p.tint, angle)
	p.part("Grip", Vector3.new(0.2, 0.6, 0.2), at - dir * (len / 2 + 0.05), WOOD, angle)
end

-- 短剣
local function dagger(p: Pen, at: Vector3, angle: number, scale: number?, color: Color3?)
	local s = scale or 1
	local dir = Vector3.new(-math.sin(angle), math.cos(angle), 0)
	p.part("DaggerBlade", Vector3.new(0.22 * s, 1.5 * s, 0.18), at + dir * 0.35 * s, color or STEEL, angle)
	p.part("DaggerGuard", Vector3.new(0.7 * s, 0.14 * s, 0.25), at - dir * 0.45 * s, p.tint, angle)
	p.part("DaggerGrip", Vector3.new(0.18 * s, 0.4 * s, 0.18), at - dir * 0.7 * s, WOOD, angle)
end

-- 矢
local function arrow(p: Pen, a: Vector3, b: Vector3, color: Color3?)
	p.line(a, b, color or STEEL, 0.1)
	local d = (b - a).Unit
	local head = p.part("Arrowhead", Vector3.new(0.38, 0.38, 0.18), b, p.tint)
	head.CFrame = CFrame.new(b) * CFrame.Angles(0, 0, math.atan2(d.Y, d.X) + math.pi / 4)
	p.line(a, a - d * 0.4 + Vector3.new(-d.Y, d.X, 0) * 0.25, p.tint, 0.08)
	p.line(a, a - d * 0.4 - Vector3.new(-d.Y, d.X, 0) * 0.25, p.tint, 0.08)
end

-- 弓
local function bow(p: Pen, x: number)
	p.ring(1.5, -1.15, 2.3, WOOD, v(x - 0.9, 0), 0.16)
	p.line(v(x - 0.9 + math.cos(-1.15) * 1.5, math.sin(-1.15) * 1.5), v(x - 0.9 + math.cos(1.15) * 1.5, math.sin(1.15) * 1.5), STEEL, 0.05)
end

-- 光の放射（星形）
local function burst(p: Pen, at: Vector3, radius: number, count: number, color: Color3, width: number?)
	for i = 1, count do
		local a = i * math.pi * 2 / count
		p.line(at + v(math.cos(a), math.sin(a)) * radius * 0.35, at + v(math.cos(a), math.sin(a)) * radius, color, width or 0.12)
	end
end

-- 稲妻
local function bolt(p: Pen, points: { Vector3 }, color: Color3, width: number?)
	for i = 1, #points - 1 do
		p.line(points[i], points[i + 1], color, width or 0.2)
	end
end

-- 波
local function wave(p: Pen, y: number, x0: number, x1: number, amp: number, color: Color3, width: number?)
	local n = 10
	local prev = v(x0, y)
	for i = 1, n do
		local x = x0 + (x1 - x0) * i / n
		local nextPoint = v(x, y + math.sin(i * math.pi / 2.5) * amp)
		p.line(prev, nextPoint, color, width or 0.12)
		prev = nextPoint
	end
end

-- 十字
local function cross(p: Pen, at: Vector3, size: number, color: Color3)
	p.part("CrossV", Vector3.new(size * 0.32, size, 0.25), at, color)
	p.part("CrossH", Vector3.new(size, size * 0.32, 0.25), at, color)
end

-- ハート
local function heart(p: Pen, at: Vector3, size: number, color: Color3)
	p.ball(at + v(-0.28, 0.18) * size, 0.7 * size, color)
	p.ball(at + v(0.28, 0.18) * size, 0.7 * size, color)
	p.part("HeartTip", Vector3.new(0.72, 0.72, 0.3) * size, at + v(0, -0.18) * size, color, math.pi / 4)
end

-- 盾
local function shield(p: Pen, at: Vector3, size: number, color: Color3)
	p.part("ShieldTop", Vector3.new(1.6, 1.1, 0.3) * size, at + v(0, 0.3) * size, color)
	p.part("ShieldTip", Vector3.new(1.13, 1.13, 0.3) * size, at + v(0, -0.25) * size, color, math.pi / 4)
	p.part("ShieldBoss", Vector3.new(0.3, 0.3, 0.2) * size, at + v(0, 0.2, 0.2) * size, GOLD)
end

-- 人の形（頭と体）
local function figure(p: Pen, at: Vector3, size: number, color: Color3, lean: number?)
	p.ball(at + v(0, 0.75) * size, 0.6 * size, color)
	p.part("Body", Vector3.new(0.7, 1.1, 0.3) * size, at + v(0, -0.1) * size, color, lean)
end

-- 本
local function book(p: Pen, at: Vector3, size: number, color: Color3)
	p.part("PageLeft", Vector3.new(0.9, 1.2, 0.12) * size, at + v(-0.45, 0) * size, WHITE, 0.12)
	p.part("PageRight", Vector3.new(0.9, 1.2, 0.12) * size, at + v(0.45, 0) * size, WHITE, -0.12)
	p.part("Cover", Vector3.new(2, 1.35, 0.08) * size, at + v(0, -0.05, -0.1) * size, color)
end

-- 羽
local function wing(p: Pen, at: Vector3, side: number, size: number, color: Color3)
	for i = 0, 3 do
		p.part("Feather", Vector3.new(0.22, (1.3 - i * 0.22) * size, 0.15), at + v(side * (0.2 + i * 0.28), -i * 0.12) * size, color, side * (0.35 + i * 0.22))
	end
end

-- 目
local function eye(p: Pen, at: Vector3, size: number, color: Color3)
	p.ring(0.9 * size, 0.35, math.pi - 0.7, color, at + v(0, -0.35) * size, 0.12)
	p.ring(0.9 * size, math.pi + 0.35, math.pi - 0.7, color, at + v(0, 0.35) * size, 0.12)
	p.ball(at, 0.55 * size, color)
	p.ball(at + v(0, 0, 0.2), 0.28 * size, DARK)
end

-- しずく
local function drop(p: Pen, at: Vector3, size: number, color: Color3)
	p.ball(at, 0.8 * size, color)
	p.part("DropTip", Vector3.new(0.56, 0.56, 0.3) * size, at + v(0, 0.3) * size, color, math.pi / 4)
end

-- 硬貨
local function coin(p: Pen, at: Vector3, size: number)
	p.ball(at, 0.9 * size, GOLD)
	p.part("CoinMark", Vector3.new(0.12, 0.45, 0.2) * size, at + v(0, 0, 0.35) * size, Color3.fromRGB(170, 130, 40))
end

-- 時計（クールタイム）
local function clock(p: Pen, at: Vector3, size: number, color: Color3)
	p.ring(0.9 * size, 0, math.pi * 2, color, at, 0.12)
	p.line(at, at + v(0, 0.6) * size, STEEL, 0.1)
	p.line(at, at + v(0.45, 0) * size, STEEL, 0.1)
end

-- 地面の割れ
local function cracks(p: Pen, at: Vector3, color: Color3, spread: number)
	for i = -2, 2 do
		p.line(at, at + v(i * 0.55 * spread, -0.9 - math.abs(i) * 0.15), color, 0.14)
	end
	p.part("Ground", Vector3.new(3.6, 0.2, 0.2), at + v(0, -0.15), Color3.fromRGB(120, 92, 60))
end

-- 罠の台
local function trapBase(p: Pen)
	p.part("TrapBase", Vector3.new(2.6, 0.4, 0.8), v(0, -1.2), DARK)
end

-- 技・パッシブごとのモチーフ ----------------------------------------------------

local MOTIFS: { [string]: (Pen) -> () } = {
	-- 片手剣
	sword_flash = function(p) -- 一閃：走り抜ける刃と速度の線
		blade(p, v(0.3, 0), -math.pi / 2.4)
		for i = -1, 1 do
			p.line(v(-2, i * 0.45 - 0.2), v(-0.6, i * 0.45 - 0.2), WHITE, 0.07)
		end
	end,
	sword_slash = function(p) -- 払い切り：低い横の弧と砂煙
		blade(p, v(0, 0.4), -0.9)
		p.ring(1.6, math.pi + 0.3, 2.4, WHITE, v(0, 0.6), 0.12)
		for i = -1, 1 do
			p.ball(v(i * 0.8, -1.5), 0.45, Color3.fromRGB(190, 170, 140))
		end
	end,
	sword_rush = function(p) -- 踏み込み切り：刃と残像
		for i = 2, 0, -1 do
			local ghost = p.part("Afterimage", Vector3.new(0.7, 1.5, 0.2), v(-1.5 + i * 0.5, -0.2), p.tint)
			ghost.Transparency = 0.25 + i * 0.25
		end
		blade(p, v(0.9, 0.1), -0.6)
	end,
	sword_bash = function(p) -- 強打：振り下ろしと頭上の星
		blade(p, v(0.4, 0.3), 0.9)
		figure(p, v(-0.9, -0.9), 0.7, DARK)
		for i = -1, 1 do
			p.part("Star", Vector3.new(0.28, 0.28, 0.2), v(-0.9 + i * 0.45, 0.3 + math.abs(i) * -0.1), GOLD, math.pi / 4)
		end
	end,
	sword_tornado = function(p) -- 竜巻：渦
		for i = 0, 4 do
			p.ring(0.4 + i * 0.32, i * 0.9, 3.4, p.tint, v(i * 0.08, -0.9 + i * 0.45), 0.12)
		end
		blade(p, v(1.3, 0.3), -0.3, 1.8)
	end,
	-- 両手剣
	greatsword_howl = function(p) -- ハウリング：叫ぶ口と扇の衝撃波
		figure(p, v(-1.4, -0.3), 0.8, p.tint)
		for i = 1, 3 do
			p.ring(0.5 + i * 0.55, -0.7, 1.4, WHITE, v(-1.1, 0.3), 0.12)
		end
	end,
	sword_cross = function(p) -- ウィンドカッター：大剣の弧と風の三日月
		blade(p, v(-0.6, 0), -0.5, 3.2)
		p.ring(1.3, -1.1, 2.2, elemental.wind, v(0.3, 0), 0.18)
		p.ring(1.0, -1.0, 2.0, elemental.wind, v(0.9, 0), 0.12)
		p.part("WindGust", Vector3.new(0.9, 0.18, 0.2), v(1.6, -0.9), elemental.wind, 0.3)
	end,
	sword_spin = function(p) -- 大旋風：回る大剣の円
		blade(p, v(0, 0), math.pi / 2, 3.2)
		p.ball(v(0, 0, 0.3), 0.4, GOLD).Name = "Pivot"
		p.ring(1.8, 0, math.pi * 1.6, elemental.wind, v(0, 0), 0.14)
		p.ring(1.4, math.pi, math.pi * 1.4, WHITE, v(0, 0), 0.08)
	end,
	greatsword_slam = function(p) -- アースインパクト：地面に打ちつけ、割れる
		blade(p, v(0, 0.6), 0, 3)
		cracks(p, v(0, -1.0), elemental.earth, 1.2)
	end,
	sword_thrust = function(p) -- 地裂斬：一直線に裂ける地面
		blade(p, v(-1.3, 0.4), -0.4, 2.4)
		p.part("Ground", Vector3.new(4, 0.2, 0.2), v(0, -1.2), Color3.fromRGB(120, 92, 60))
		bolt(p, { v(-1, -1.1), v(-0.3, -0.9), v(0.3, -1.25), v(0.9, -0.95), v(1.8, -1.15) }, elemental.earth, 0.16)
		for i = 0, 2 do
			p.part("Rock", Vector3.new(0.35, 0.35, 0.3), v(-0.2 + i * 0.7, -0.55 + (i % 2) * 0.2), elemental.earth, i)
		end
	end,
	-- 弓
	bow_quick = function(p) -- 乱れ撃ち：扇に広がる矢
		bow(p, -0.8)
		for i = -2, 2 do
			local a = i * 0.22
			arrow(p, v(-1.3, 0), v(-1.3 + math.cos(a) * 3.2, math.sin(a) * 3.2))
		end
	end,
	bow_pierce = function(p) -- 狙撃：照準と1本の長い矢
		p.ring(0.9, 0, math.pi * 2, RED, v(1.1, 0), 0.08)
		p.line(v(1.1, -1.2), v(1.1, 1.2), RED, 0.05)
		p.line(v(-0.1, 0), v(2.3, 0), RED, 0.05)
		arrow(p, v(-2, 0), v(0.9, 0))
		p.ball(v(1.1, 0, 0.2), 0.25, RED).Name = "ScopeDot"
	end,
	bow_repeat = function(p) -- 連射：一直線に並ぶ矢
		bow(p, -0.9)
		for i = 0, 2 do
			arrow(p, v(-1.2 + i * 0.9, 0.5 - i * 0.5), v(-0.2 + i * 0.9, 0.5 - i * 0.5))
		end
	end,
	bow_snare = function(p) -- 引き寄せ矢：鉤の矢と引く縄
		arrow(p, v(-1.2, 0.6), v(1.4, 0.6))
		p.line(v(-1.2, 0.6), v(-1.8, -0.6), WOOD, 0.08)
		p.line(v(-1.8, -0.6), v(1.4, -0.9), WOOD, 0.08)
		p.ring(0.35, math.pi, math.pi, STEEL, v(1.6, 0.25), 0.1)
		p.part("Hook", Vector3.new(0.2, 0.5, 0.2), v(1.9, 0.35), STEEL, 0.4)
	end,
	bow_charge = function(p) -- チャージアロー：太い矢と衝撃
		p.line(v(-2, 0), v(0.8, 0), STEEL, 0.2)
		p.part("Arrowhead", Vector3.new(0.6, 0.6, 0.2), v(0.9, 0), p.tint, math.pi / 4)
		for i = 1, 2 do
			p.ring(0.4 + i * 0.4, -1, 2, WHITE, v(1.1, 0), 0.1)
		end
	end,
	-- 罠
	tool_trap = function(p) -- トラばさみ：歯の並んだ顎
		trapBase(p)
		for side = -1, 1, 2 do
			p.part("Jaw", Vector3.new(2.2, 0.2, 0.3), v(0, -0.5 + side * 0.35), STEEL, side * 0.25)
			for i = -2, 2 do
				p.part("TrapTooth", Vector3.new(0.18, 0.4, 0.25), v(i * 0.42, -0.5 + side * 0.1), STEEL, math.pi / 4)
			end
		end
	end,
	trap_ice = function(p) -- 氷の罠：台の上の氷の結晶
		trapBase(p)
		for i = -1, 1 do
			p.part("IceCrystal", Vector3.new(0.45, 1.4 - math.abs(i) * 0.4, 0.3), v(i * 0.55, -0.35 - math.abs(i) * 0.2), ICE, i * 0.35)
		end
		burst(p, v(0, 0.7), 0.6, 6, ICE, 0.06)
	end,
	trap_blast = function(p) -- ブラストトラップ：爆弾と導火線
		trapBase(p)
		p.ball(v(0, -0.3), 1.4, DARK)
		p.line(v(0.4, 0.35), v(0.8, 0.85), WOOD, 0.08)
		burst(p, v(0.9, 1.0), 0.55, 7, elemental.fire, 0.08)
	end,
	trap_decoy = function(p) -- 囮人形：杭に立つ人形
		p.line(v(0, -1.6), v(0, 0.2), WOOD, 0.16)
		figure(p, v(0, 0), 0.9, Color3.fromRGB(200, 170, 120))
		p.line(v(-0.8, 0.1), v(0.8, 0.1), WOOD, 0.12)
		p.ring(0.3, 0, math.pi * 2, RED, v(0, -0.1, 0.2), 0.07)
	end,
	trap_detonate = function(p) -- 一斉起爆：並んだ罠が同時に爆ぜる
		for i = -1, 1 do
			p.part("Charge", Vector3.new(0.6, 0.3, 0.4), v(i * 1.2, -1.1), DARK)
			burst(p, v(i * 1.2, -0.4), 0.7, 6, elemental.fire, 0.07)
		end
		p.line(v(-1.2, -1.4), v(1.2, -1.4), RED, 0.06)
	end,
	-- 短剣
	dagger_combo = function(p) -- 暗殺剣：交差する二本の短剣と連撃の線
		dagger(p, v(-0.3, 0), -0.7)
		dagger(p, v(0.3, 0), 0.7)
		for i = 1, 3 do
			p.line(v(-1.6, 1.2 - i * 0.5), v(1.6, 1.0 - i * 0.5), RED, 0.05)
		end
	end,
	dagger_stab = function(p) -- 串刺し：前へ突き出す短剣
		dagger(p, v(0, 0), -math.pi / 2, 1.5)
		for i = -1, 1 do
			p.line(v(-2, i * 0.35), v(-1.2, i * 0.35), WHITE, 0.06)
		end
	end,
	dagger_throw = function(p) -- 投げナイフ：扇に飛ぶ3本の小刀
		for i = -1, 1 do
			dagger(p, v(0.3 + math.abs(i) * -0.2, i * 0.9), -math.pi / 2 + i * 0.25, 0.75)
		end
	end,
	dagger_poison = function(p) -- 毒ナイフ：毒のしたたる短剣
		dagger(p, v(-0.3, 0.3), -0.5, 1.2, POISON)
		drop(p, v(0.6, -0.9), 0.6, POISON)
		drop(p, v(1.2, -1.4), 0.4, POISON)
	end,
	dagger_impact = function(p) -- ポイズンインパクト：緑の爆発
		p.ball(v(0, 0), 1.2, POISON)
		burst(p, v(0, 0), 1.9, 10, POISON, 0.12)
		for i = 1, 3 do
			p.ball(v(math.cos(i * 2) * 1.4, math.sin(i * 2) * 1.4), 0.35, Color3.fromRGB(60, 120, 40))
		end
	end,
	-- 影
	stealth_hide = function(p) -- 影潜み：フードの影と閉じた目
		p.part("Cloak", Vector3.new(2, 2.4, 0.4), v(0, -0.3), DARK)
		p.ball(v(0, 0.95), 1.3, p.tint)
		p.line(v(-0.4, 0.95, 0.7), v(-0.1, 0.9, 0.7), DARK, 0.08)
		p.line(v(0.1, 0.9, 0.7), v(0.4, 0.95, 0.7), DARK, 0.08)
	end,
	stealth_bind = function(p) -- 影縛り：地面を走る影が足に絡む
		figure(p, v(1, -0.2), 0.8, STEEL)
		bolt(p, { v(-1.9, -1.4), v(-1, -1.2), v(-0.2, -1.4), v(0.7, -1.1) }, p.tint, 0.18)
		p.ring(0.45, 0, math.pi * 2, p.tint, v(1, -0.9), 0.1)
		p.part("ShadowGrip", Vector3.new(0.9, 0.3, 0.3), v(1, -0.95, 0.2), DARK)
	end,
	stealth_pin = function(p) -- 影縫い：影に刺さる針
		p.part("Shadow", Vector3.new(2.4, 0.3, 0.2), v(0, -1.2), DARK)
		for i = -1, 1 do
			p.line(v(i * 0.7, 1.2), v(i * 0.7, -1.2), STEEL, 0.08)
			p.part("NeedleHead", Vector3.new(0.22, 0.22, 0.2), v(i * 0.7, 1.25), p.tint, math.pi / 4)
		end
	end,
	stealth_silence = function(p) -- 言葉縛り：ふさがれた口と×
		p.ring(1.1, 0, math.pi * 2, p.tint, v(0, 0), 0.12)
		p.line(v(-0.8, -0.8), v(0.8, 0.8), RED, 0.18)
		p.line(v(-0.8, 0.8), v(0.8, -0.8), RED, 0.18)
		p.part("Lips", Vector3.new(1, 0.3, 0.2), v(0, 0, 0.1), Color3.fromRGB(200, 120, 140))
	end,
	stealth_step = function(p) -- 影渡り：影から影へ移る
		local ghost = p.part("GhostBody", Vector3.new(0.7, 1.1, 0.3), v(-1.3, -0.4), p.tint)
		ghost.Transparency = 0.5
		figure(p, v(1.2, -0.3), 0.8, DARK)
		p.ring(1.2, 0.3, 2.5, p.tint, v(0, -0.2), 0.1)
		p.part("StepArrow", Vector3.new(0.35, 0.35, 0.2), v(0.65, 0.75), p.tint, math.pi / 4)
	end,
	stealth_world = function(p) -- 影の世界：闇のドーム
		local dome = p.ball(v(0, -0.6), 3.2, DARK)
		dome.Transparency = 0.2
		p.part("Floor", Vector3.new(3.6, 0.2, 0.6), v(0, -1.5), p.tint)
		for i = 1, 4 do
			p.ball(v(-1.2 + i * 0.5, -0.3 + (i % 2) * 0.5, 0.9), 0.2, p.tint)
		end
	end,
	-- 片手杖
	staff_fireball = function(p) -- Rounded fire core with overlapping smooth, tapered flame layers.
		local red, orange, yellow = Color3.fromRGB(176, 45, 25), elemental.fire, Color3.fromRGB(255, 225, 134)
		for layer, color in { red, orange, yellow } do
			local scale = 1 - (layer - 1) * 0.24
			for i = 0, 4 do
				local t = i / 4
				local flame = p.ball(v(0.1 - t * 1.65, 0.1 + t * 1.1, layer * 0.21), 1, color)
				flame.Name = "FlameLayer"
				flame.Size = Vector3.new((1.6 - t * 0.85) * scale, (0.95 - t * 0.83) * scale, 0.25)
				flame.CFrame *= CFrame.Angles(0, 0, -0.58)
			end
		end
		p.ball(v(0.55, -0.2, 0), 1.8, red).Name = "FireballOutline"
		p.ball(v(0.55, -0.2, 0.4), 1.45, orange).Name = "FireballBody"
		p.ball(v(0.65, -0.28, 0.8), 0.85, yellow).Name = "FireballCore"
		for i = 1, 3 do
			p.ball(v(-1.2 - i * 0.3, 0.75 + i * 0.22, 0.2), 0.08, yellow).Name = "Ember"
		end
	end,
	staff_wind = function(p) -- ウィンドランス：風の槍
		p.line(v(-1.9, -0.9), v(1.4, 0.7), WHITE, 0.18)
		p.part("LanceTip", Vector3.new(0.6, 0.6, 0.2), v(1.5, 0.75), elemental.wind, math.pi / 4 + 0.45)
		for i = 1, 3 do
			p.ring(0.35 + i * 0.12, 0, math.pi * 1.5, elemental.wind, v(-1.4 + i * 0.8, -0.65 + i * 0.4), 0.06)
		end
	end,
	staff_drain = function(p) -- ソウルドレイン：闇の玉から命を吸う
		p.ball(v(-1, 0.6), 1.1, elemental.dark)
		heart(p, v(1, -0.6), 0.9, RED)
		bolt(p, { v(-0.6, 0.3), v(-0.1, 0.1), v(0.2, -0.2), v(0.6, -0.4) }, elemental.dark, 0.1)
	end,
	staff_ice = function(p) -- フローズンマジック：氷の塊とはじける欠片
		p.part("IceBlock", Vector3.new(1.4, 1.4, 0.8), v(0, 0), ICE, math.pi / 4)
		for i = 1, 6 do
			local a = i * math.pi / 3
			p.part("Shard", Vector3.new(0.18, 0.6, 0.18), v(math.cos(a) * 1.5, math.sin(a) * 1.5), elemental.water, a - math.pi / 2)
		end
	end,
	staff_missile = function(p) -- マジックミサイル：並んで飛ぶ光の矢
		for i = -1, 1 do
			p.line(v(-1.8, i * 0.7), v(0.9, i * 0.7 + 0.2), Color3.fromRGB(190, 170, 255), 0.12)
			p.part("MissileHead", Vector3.new(0.4, 0.4, 0.2), v(1.0, i * 0.7 + 0.22), WHITE, math.pi / 4)
		end
	end,
	-- 両手杖
	gstaff_meteor = function(p) -- Irregular glowing rock with a tapered plume and impact fragments.
		for i = 1, 4 do
			local t = i / 4
			local flame = p.ball(v(0.35 - t * 1.5, -0.15 + t * 1.6, -0.3), 1, elemental.fire)
			flame.Name = "MeteorPlume"
			flame.Size = Vector3.new(0.8 - t * 0.5, 1.8 - t, 0.3)
			flame.CFrame *= CFrame.Angles(0, 0, 0.7)
		end
		local rock = p.ball(v(0.45, -0.3), 1.45, Color3.fromRGB(95, 71, 56))
		rock.Name = "MeteorRock"
		rock.Size = Vector3.new(1.45, 1.2, 0.85)
		for i = 1, 5 do
			local angle = i * 1.25
			p.ball(v(0.45 + math.cos(angle) * 0.42, -0.3 + math.sin(angle) * 0.35, 0.33), 0.36, Color3.fromRGB(133, 97, 67)).Name = "RockFacet"
		end
		bolt(p, { v(0.1, 0.12, 0.72), v(0.3, -0.15, 0.72), v(0.15, -0.5, 0.72) }, elemental.fire, 0.07)
		p.ring(1.05, math.pi * 0.95, math.pi * 1.05, Color3.fromRGB(190, 148, 97), v(0.4, -0.55), 0.08)
	end,
	gstaff_quake = function(p) -- アースクエイク：揺れる大地の割れ
		for i = -1, 1 do
			p.part("Slab", Vector3.new(1.1, 0.5, 0.4), v(i * 1.15, -0.6 + math.abs(i) * 0.2), elemental.earth, i * 0.2)
		end
		bolt(p, { v(-1.8, -1.2), v(-0.8, -1), v(0, -1.35), v(0.8, -1), v(1.8, -1.2) }, DARK, 0.14)
		wave(p, 0.6, -1.6, 1.6, 0.15, elemental.earth, 0.08)
		wave(p, 1.1, -1.2, 1.2, 0.12, elemental.earth, 0.06)
	end,
	gstaff_explosion = function(p) -- エクスプロージョン：白い光の爆発
		p.ball(v(0, 0), 1.5, WHITE)
		p.ball(v(0, 0, 0.5), 0.6, elemental.dark).Name = "BlastCore"
		burst(p, v(0, 0), 2.1, 12, Color3.fromRGB(240, 230, 255), 0.14)
		p.ring(1.4, 0, math.pi * 2, elemental.dark, v(0, 0), 0.08)
	end,
	gstaff_thunder = function(p) -- 召雷：空気を裂く稲妻
		p.part("Cloud", Vector3.new(2.8, 0.7, 0.6), v(0, 1.4), Color3.fromRGB(110, 120, 140))
		bolt(p, { v(0.3, 1.1), v(-0.4, 0.2), v(0.3, 0), v(-0.3, -1.3) }, Color3.fromRGB(230, 240, 255), 0.22)
		bolt(p, { v(1.2, 1.1), v(0.9, 0.3), v(1.3, 0.1), v(1, -0.6) }, elemental.water, 0.1)
	end,
	gstaff_water = function(p) -- ウォーターキャノン：まっすぐな水流
		p.part("Stream", Vector3.new(3.8, 0.7, 0.4), v(0, 0), elemental.water)
		wave(p, 0.55, -1.9, 1.9, 0.12, WHITE, 0.08)
		wave(p, -0.55, -1.9, 1.9, 0.12, WHITE, 0.08)
		p.ball(v(1.9, 0), 0.9, ICE)
	end,
	-- 祈り
	staff_heal = function(p) -- ヒーリング：緑の十字と広がる輪
		cross(p, v(0, 0), 1.6, GREEN)
		p.ring(1.5, 0, math.pi * 2, GOLD, v(0, 0), 0.08)
		p.ring(1.9, 0, math.pi * 2, GREEN, v(0, 0), 0.06)
	end,
	staff_sanctuary = function(p) -- サンクチュアリ：地面の光の円と光の柱
		p.ring(1.7, 0, math.pi * 2, GREEN, v(0, -1, 0), 0.14)
		p.part("LightPillar", Vector3.new(1.4, 2.6, 0.3), v(0, 0.2), Color3.fromRGB(180, 255, 200)).Transparency = 0.35
		cross(p, v(0, 0.4, 0.3), 0.8, WHITE)
	end,
	staff_purify = function(p) -- 祝福：きらめく浄めのしずく
		drop(p, v(0, -0.2), 1.3, Color3.fromRGB(170, 240, 255))
		burst(p, v(1.2, 1.1), 0.5, 4, GOLD, 0.08)
		burst(p, v(-1.2, 0.9), 0.4, 4, GOLD, 0.08)
	end,
	prayer_link = function(p) -- ソウルリンク：二つの光を結ぶ線
		p.ball(v(-1.3, -0.5), 1, Color3.fromRGB(180, 230, 255))
		p.ball(v(1.3, 0.5), 1, Color3.fromRGB(180, 230, 255))
		p.line(v(-1.3, -0.5), v(1.3, 0.5), WHITE, 0.14)
		wave(p, 0, -1, 1, 0.2, Color3.fromRGB(150, 210, 255), 0.06)
	end,
	prayer_quick = function(p) -- クイックヒール：小さな十字と速さの矢印
		cross(p, v(0.4, 0), 1.2, GREEN)
		for i = -1, 1 do
			p.line(v(-2, i * 0.4), v(-0.8, i * 0.4), WHITE, 0.07)
		end
	end,
	-- 聖書
	scripture_barrier = function(p) -- ホーリーバリア：青いドーム
		local dome = p.ball(v(0, -0.7), 3.4, Color3.fromRGB(110, 170, 255))
		dome.Transparency = 0.45
		p.part("Floor", Vector3.new(3.8, 0.2, 0.4), v(0, -1.5), STEEL)
		figure(p, v(0, -0.9), 0.6, WHITE)
	end,
	scripture_bless = function(p) -- ブレス：妖精の羽
		wing(p, v(-0.15, 0), -1, 1.2, WHITE)
		wing(p, v(0.15, 0), 1, 1.2, WHITE)
		p.ball(v(0, 0), 0.5, GOLD)
	end,
	scripture_light = function(p) -- ライト：白い太陽の光
		p.ball(v(0, 0), 1.3, Color3.fromRGB(255, 250, 220))
		p.ball(v(0, 0, 0.5), 0.7, GOLD).Name = "SunCore"
		burst(p, v(0, 0), 2.1, 8, Color3.fromRGB(255, 240, 170), 0.16)
	end,
	scripture_guard = function(p) -- ホーリーガード：青い丸い盾
		p.ball(v(0, 0), 2.4, Color3.fromRGB(110, 170, 255))
		p.ring(1.25, 0, math.pi * 2, GOLD, v(0, 0, 0.4), 0.12)
		cross(p, v(0, 0, 0.6), 0.9, WHITE)
	end,
	scripture_fast = function(p) -- ファストキャスト：青白い光の本と速さの線
		book(p, v(0.2, 0), 1.1, Color3.fromRGB(75, 150, 235))
		for i = -1, 1 do
			p.line(v(-2.1, i * 0.4), v(-1.2, i * 0.4), ICE, 0.07)
		end
	end,

	-- パッシブ（設計書 4.3 の絵柄の欄に合わせる） -----------------------------
	onehand_sword_p1 = function(p) -- 剣士の守り：剣を立てた騎士
		shield(p, v(-0.5, -0.1), 1, p.tint)
		blade(p, v(0.9, 0), 0, 2.6)
	end,
	onehand_sword_p2 = function(p) -- 不屈の心：赤いハート
		heart(p, v(0, 0), 1.8, RED)
		p.ring(1.6, 0, math.pi * 2, GOLD, v(0, 0), 0.06)
	end,
	onehand_sword_p3 = function(p) -- 呼吸法：緑の呼吸
		figure(p, v(-0.8, -0.3), 0.9, GREEN)
		p.ball(v(-0.35, 0.45), 0.35, Color3.fromRGB(180, 255, 200)).Name = "BreathPuff"
		for i = 0, 2 do
			wave(p, 0.6 - i * 0.5, -0.1, 1.9, 0.12, Color3.fromRGB(180, 255, 200), 0.07)
		end
	end,
	onehand_sword_p4 = function(p) -- 瞑想：座禅を組む姿
		p.ball(v(0, 0.75), 0.75, GREEN)
		p.part("Torso", Vector3.new(0.8, 0.9, 0.3), v(0, 0), GREEN)
		p.part("Legs", Vector3.new(2, 0.4, 0.3), v(0, -0.6), GREEN)
		p.ring(1.5, 0.3, math.pi - 0.6, GOLD, v(0, 0), 0.06)
	end,
	twohand_sword_p1 = function(p) -- 死線の踏ん張り：膝をついて耐える戦士
		p.ball(v(-0.2, 0.5), 0.6, p.tint)
		p.part("Back", Vector3.new(0.6, 1, 0.3), v(-0.3, -0.2), p.tint, 0.4)
		p.part("Knee", Vector3.new(0.9, 0.3, 0.3), v(0.2, -0.85), p.tint)
		blade(p, v(1.1, -0.2), 0.1, 2.4)
	end,
	twohand_sword_p2 = function(p) -- 突撃の構え：前のめりの戦士
		figure(p, v(-0.3, -0.2), 0.9, p.tint, -0.5)
		p.part("ChargeShield", Vector3.new(0.3, 1.4, 0.4), v(0.7, 0), STEEL, -0.2)
		for i = -1, 1 do
			p.line(v(-2, i * 0.45), v(-1.2, i * 0.45), WHITE, 0.06)
		end
	end,
	twohand_sword_p3 = function(p) -- 蹂躙：倒れる複数の影
		for i = -1, 1 do
			p.part("Fallen", Vector3.new(1.1, 0.4, 0.3), v(i * 1.1, -1 + math.abs(i) * 0.2), DARK, i * 0.3)
		end
		blade(p, v(0, 0.6), -1.2, 2.6)
	end,
	twohand_sword_p4 = function(p) -- 威圧：赤い光の威圧する男
		figure(p, v(0, -0.3), 1, RED)
		p.part("AngryBrow", Vector3.new(0.5, 0.1, 0.2), v(0, 0.55, 0.35), DARK)
		for i = 1, 2 do
			p.ring(1 + i * 0.45, 0, math.pi * 2, RED, v(0, -0.1), 0.06)
		end
	end,
	bow_p1 = function(p) -- 走り打ち：走りながら弓を引く
		figure(p, v(-0.6, -0.2), 0.8, p.tint, -0.4)
		p.part("Quiver", Vector3.new(0.35, 1, 0.3), v(-0.95, 0.1, -0.2), WOOD, 0.5)
		bow(p, 0.9)
		for i = 0, 1 do
			p.line(v(-2, -0.9 + i * 0.4), v(-1.2, -0.9 + i * 0.4), WHITE, 0.06)
		end
	end,
	bow_p2 = function(p) -- 魔女狩り：杖を射抜く矢
		p.line(v(-1, -1.4), v(0.6, 1.2), WOOD, 0.14)
		p.ball(v(0.65, 1.3), 0.5, elemental.dark)
		arrow(p, v(-1.8, 0.5), v(1.6, -0.3))
	end,
	bow_p3 = function(p) -- 体裁き：身をかわす残像
		for i = 0, 2 do
			local ghost = p.part("Dodge", Vector3.new(0.7, 1.5, 0.2), v(-0.9 + i * 0.7, -0.2), p.tint, 0.3)
			ghost.Transparency = 0.6 - i * 0.3
		end
		arrow(p, v(-2, 1.2), v(1.8, 1.2))
	end,
	bow_p4 = function(p) -- 狩人の目：すべてを見通す目
		eye(p, v(0, 0), 1.6, p.tint)
	end,
	trap_p1 = function(p) -- 設置物名人：並んだ罠と星
		for i = -1, 1 do
			p.part("Placed", Vector3.new(0.8, 0.3, 0.4), v(i * 1.1, -1), DARK)
			p.part("PlacedTooth", Vector3.new(0.3, 0.3, 0.3), v(i * 1.1, -0.75), STEEL, math.pi / 4)
		end
		p.part("MasterStar", Vector3.new(0.7, 0.7, 0.2), v(0, 0.8), GOLD, math.pi / 4)
		p.part("MasterStar2", Vector3.new(0.7, 0.7, 0.2), v(0, 0.8), GOLD)
	end,
	trap_p2 = function(p) -- 設置物質アップ：強化された罠と上向きの矢印
		trapBase(p)
		p.part("Upgraded", Vector3.new(1.4, 0.8, 0.5), v(0, -0.6), STEEL)
		p.line(v(1.3, -0.6), v(1.3, 1.2), GREEN, 0.18)
		p.part("UpArrow", Vector3.new(0.6, 0.6, 0.2), v(1.3, 1.25), GREEN, math.pi / 4)
	end,
	trap_p3 = function(p) -- 安心：罠と小さな緑の十字
		trapBase(p)
		p.part("Placed", Vector3.new(1.2, 0.4, 0.4), v(-0.4, -0.8), STEEL)
		cross(p, v(0.9, 0.6), 1.1, GREEN)
	end,
	trap_p4 = function(p) -- 暴れる設置物：勝手に跳ねる罠
		p.part("Jumping", Vector3.new(1.2, 0.5, 0.4), v(0, 0.2), DARK, 0.4)
		for i = -1, 1 do
			p.line(v(i * 0.6, -1.4), v(i * 0.4, -0.4), WHITE, 0.06)
		end
		burst(p, v(0, 0.2), 1.3, 6, elemental.fire, 0.08)
	end,
	dagger_p1 = function(p) -- 避けの達人：身をひねる影と短剣
		for i = 0, 1 do
			local ghost = p.part("Dodge", Vector3.new(0.7, 1.5, 0.2), v(-0.9 + i * 0.6, -0.2), p.tint, -0.3)
			ghost.Transparency = 0.5 - i * 0.3
		end
		dagger(p, v(1.1, 0), -0.4)
		p.ring(1.7, 2.2, 1.6, WHITE, v(0, 0), 0.06)
	end,
	dagger_p2 = function(p) -- 毒の達人：毒の瓶
		p.ball(v(0, -0.4), 1.8, POISON)
		p.part("Neck", Vector3.new(0.5, 0.7, 0.4), v(0, 0.7), Color3.fromRGB(200, 220, 200))
		p.part("Cork", Vector3.new(0.6, 0.3, 0.4), v(0, 1.15), WOOD)
		p.ball(v(-0.35, -0.2, 0.8), 0.35, Color3.fromRGB(180, 255, 140))
	end,
	dagger_p3 = function(p) -- 手癖の悪さ：つまみ取る手と光る玉
		p.part("Hand", Vector3.new(1.2, 0.6, 0.3), v(-0.6, -0.4), Color3.fromRGB(230, 190, 150), 0.4)
		for i = 0, 2 do
			p.part("Finger", Vector3.new(0.18, 0.6, 0.2), v(-0.3 + i * 0.22, 0.05 + i * 0.05), Color3.fromRGB(230, 190, 150), 0.4)
		end
		p.ball(v(0.9, 0.7), 0.8, Color3.fromRGB(150, 210, 255))
		burst(p, v(0.9, 0.7), 0.7, 5, WHITE, 0.05)
	end,
	dagger_p4 = function(p) -- ばらまかれる毒：飛び散る毒のしずく
		for i = 1, 5 do
			local a = i * math.pi * 2 / 5
			drop(p, v(math.cos(a) * 1.3, math.sin(a) * 1.3), 0.5, POISON)
		end
		p.ball(v(0, 0), 0.7, Color3.fromRGB(60, 120, 40))
	end,
	stealth_p1 = function(p) -- 潜伏者：うずくまる影と閉じた目
		p.part("CrouchCloak", Vector3.new(2.2, 1.4, 0.4), v(0, -0.8), DARK)
		p.ball(v(0, 0.1), 1.1, p.tint)
		p.line(v(-0.35, 0.1, 0.6), v(0.35, 0.1, 0.6), DARK, 0.08)
		p.ring(1.8, 0.4, math.pi - 0.8, p.tint, v(0, -0.5), 0.06)
	end,
	stealth_p2 = function(p) -- 影移動：影の足跡
		for i = 0, 3 do
			p.part("Footprint", Vector3.new(0.4, 0.65, 0.2), v(-1.5 + i * 1, -1 + (i % 2) * 0.5 + i * 0.35), p.tint, -0.3)
		end
	end,
	stealth_p3 = function(p) -- 影の力：影から湧く緑の光
		p.part("ShadowPool", Vector3.new(3, 0.4, 0.4), v(0, -1.2), DARK)
		for i = -1, 1 do
			p.line(v(i * 0.8, -1), v(i * 0.8, 0.4 - math.abs(i) * 0.3), GREEN, 0.12)
		end
		cross(p, v(0, 1), 0.8, GREEN)
	end,
	stealth_p4 = function(p) -- 暴れ狂う影：牙をむく影
		p.ball(v(0, 0), 2.2, DARK)
		for i = -2, 2 do
			p.part("Fang", Vector3.new(0.22, 0.5, 0.2), v(i * 0.35, -0.25, 0.9), WHITE, math.pi / 4)
		end
		p.ball(v(-0.45, 0.45, 0.9), 0.3, RED)
		p.ball(v(0.45, 0.45, 0.9), 0.3, RED)
	end,
	onehand_staff_p1 = function(p) -- ダブルキャスト：羽
		wing(p, v(0, -0.4), 1, 1.6, WHITE)
		p.ball(v(-0.6, 0.8), 0.5, p.tint)
		p.ball(v(-1.2, 0.3), 0.5, p.tint)
	end,
	onehand_staff_p2 = function(p) -- 魔力の源泉：魔法の泉
		p.part("Basin", Vector3.new(2.6, 0.5, 0.5), v(0, -1), STEEL)
		p.line(v(0, -0.8), v(0, 0.6), elemental.water, 0.18)
		p.ring(1, 0.2, math.pi - 0.4, elemental.water, v(0, -0.3), 0.1)
		p.ball(v(0, 0.75), 0.5, Color3.fromRGB(190, 170, 255))
	end,
	onehand_staff_p3 = function(p) -- マジックシールド：緑の光の魔法の盾
		shield(p, v(0, 0), 1.2, GREEN)
		p.ring(1.7, 0, math.pi * 2, Color3.fromRGB(180, 255, 200), v(0, 0), 0.06)
	end,
	onehand_staff_p4 = function(p) -- 魔法の恩恵：緑の杖
		p.line(v(-1, -1.5), v(0.6, 0.8), WOOD, 0.18)
		p.ball(v(0.75, 1), 0.8, GREEN)
		burst(p, v(0.75, 1), 0.8, 6, GREEN, 0.06)
	end,
	twohand_staff_p1 = function(p) -- 高速詠唱：速く回る時計
		clock(p, v(0.3, 0), 1.5, p.tint)
		for i = -1, 1 do
			p.line(v(-2.1, i * 0.45), v(-1.2, i * 0.45), WHITE, 0.07)
		end
	end,
	twohand_staff_p2 = function(p) -- 精神統一：座禅と集中の輪
		p.ball(v(0, 0.6), 0.7, p.tint)
		p.part("Torso", Vector3.new(0.8, 0.8, 0.3), v(0, -0.1), p.tint)
		p.part("Legs", Vector3.new(1.8, 0.35, 0.3), v(0, -0.65), p.tint)
		p.ring(0.45, 0, math.pi * 2, GOLD, v(0, 0.6, 0.4), 0.06)
		p.ring(1.7, 0, math.pi * 2, Color3.fromRGB(180, 200, 255), v(0, 0), 0.05)
	end,
	twohand_staff_p3 = function(p) -- 無意識の詠唱：緑の詠唱の文字
		book(p, v(0, -0.6), 0.9, GREEN)
		for i = 1, 3 do
			p.part("Rune", Vector3.new(0.3, 0.3, 0.2), v(-0.8 + i * 0.4, 0.4 + (i % 2) * 0.4), GREEN, math.pi / 4)
		end
	end,
	twohand_staff_p4 = function(p) -- 魔法狂い：渦巻く狂乱の目
		for i = 0, 2 do
			p.ring(0.5 + i * 0.5, i * 1.3, 4.2, Color3.fromRGB(220, 90, 200), v(0, 0), 0.1)
		end
		p.ball(v(0, 0), 0.6, RED)
	end,
	prayer_p1 = function(p) -- 神の施し：天から降る緑の光
		p.part("Cloud", Vector3.new(2.6, 0.6, 0.5), v(0, 1.3), WHITE)
		for i = -1, 1 do
			p.line(v(i * 0.7, 1), v(i * 0.7, -0.6), GREEN, 0.1)
		end
		figure(p, v(0, -1.1), 0.5, GREEN)
	end,
	prayer_p2 = function(p) -- 修道士の底力：祈る修道士
		p.ball(v(0, 0.8), 0.7, GREEN)
		p.part("Robe", Vector3.new(1.2, 1.6, 0.3), v(0, -0.4), GREEN)
		p.part("Hands", Vector3.new(0.3, 0.6, 0.3), v(0, 0.1, 0.3), WHITE)
	end,
	prayer_p3 = function(p) -- 危機回避：逃げる青い光
		p.ball(v(1, 0.4), 0.9, Color3.fromRGB(110, 170, 255))
		for i = -1, 1 do
			p.line(v(-1.8, 0.4 + i * 0.35), v(0.5, 0.4 + i * 0.35), Color3.fromRGB(150, 200, 255), 0.07)
		end
		p.part("Danger", Vector3.new(0.5, 0.5, 0.2), v(-1.4, -1), RED, math.pi / 4)
	end,
	prayer_p4 = function(p) -- 不屈の意思：耐える人と緑の光
		figure(p, v(0, -0.2), 1, GREEN)
		p.ball(v(0, -0.2, 0.3), 0.45, GOLD).Name = "WillGlow"
		p.line(v(-1.4, 1.2), v(-0.6, 0.4), RED, 0.12)
		p.ring(1.5, 0.2, math.pi - 0.4, GOLD, v(0, -0.4), 0.08)
	end,
	scripture_p1 = function(p) -- 強化の恩恵：緑の本
		book(p, v(0, -0.2), 1.2, GREEN)
		p.part("Plus", Vector3.new(0.6, 0.18, 0.2), v(0, 1), GREEN)
		p.part("PlusV", Vector3.new(0.18, 0.6, 0.2), v(0, 1), GREEN)
	end,
	scripture_p2 = function(p) -- 強化の副産物：緑の小銭
		coin(p, v(-0.5, -0.3), 1.3)
		coin(p, v(0.7, 0.3), 1)
		cross(p, v(0.9, -0.9), 0.6, GREEN)
	end,
	scripture_p3 = function(p) -- フィジカルリンク：青白い光の走る人
		figure(p, v(-0.8, -0.2), 0.8, ICE, -0.4)
		figure(p, v(0.8, -0.2), 0.8, ICE, -0.4)
		p.line(v(-0.8, 0.4), v(0.8, 0.4), WHITE, 0.08)
	end,
	scripture_p4 = function(p) -- 自己強化：青白く光る体
		figure(p, v(0, -0.2), 1.1, ICE)
		burst(p, v(0, 0), 2, 10, Color3.fromRGB(200, 230, 255), 0.06)
	end,
}

-- 絵のモチーフ名（装備・ガチャで同じ絵が二つないことを検査に使う）
function Art.motif(id: string): string?
	return if MOTIFS[id] then id else nil
end

function Art.has(id: string): boolean
	return Catalog[id] ~= nil
end

function Art.add(parent: GuiObject, id: string): ViewportFrame
	local item = assert(Catalog[id], "Unknown adopted skill illustration")
	local skill = Weapons.byId[id]
	local tint = (skill and elemental[skill.element]) or colors[item.system] or Color3.fromRGB(181, 200, 221)
	local view = Instance.new("ViewportFrame")
	view.Name, view.Size, view.BackgroundTransparency = "Illustration", UDim2.fromOffset(46, 46), 1
	view:SetAttribute("ItemId", id)
	view:SetAttribute("IllustrationVersion", 3)
	view.Ambient, view.LightColor, view.LightDirection = Color3.fromRGB(161, 179, 200), Color3.fromRGB(255, 244, 224), Vector3.new(-1, -2, -3)
	view.ZIndex, view.Parent = parent.ZIndex + 1, parent
	local camera = Instance.new("Camera")
	camera.CFrame, camera.FieldOfView = CFrame.lookAt(Vector3.new(0, 0, 10), Vector3.zero), 30
	camera.Parent, view.CurrentCamera = view, camera

	local pen: Pen
	local function part(name: string, size: Vector3, pos: Vector3, color: Color3, angle: number?): Part
		local p = Instance.new("Part")
		p.Name, p.Anchored, p.CanCollide, p.Size = name, true, false, size
		p.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, angle or 0)
		p.Color, p.Material, p.Parent = color, Enum.Material.SmoothPlastic, view
		return p
	end
	local function line(a: Vector3, b: Vector3, color: Color3, width: number?)
		local w = width or 0.12
		local p = part("Stroke", Vector3.new(w, w, math.max(0.05, (b - a).Magnitude)), (a + b) / 2, color)
		p.CFrame = CFrame.lookAt((a + b) / 2, b)
	end
	local function ring(radius: number, start: number, sweep: number, color: Color3, center: Vector3?, width: number?)
		local c = center or Vector3.zero
		local n = math.clamp(math.floor(math.abs(sweep) * radius * 4), 8, 24)
		for i = 0, n - 1 do
			local a, b = start + sweep * i / n, start + sweep * (i + 1) / n
			line(c + Vector3.new(math.cos(a) * radius, math.sin(a) * radius, 0), c + Vector3.new(math.cos(b) * radius, math.sin(b) * radius, 0), color, width)
		end
	end
	local function ball(pos: Vector3, size: number, color: Color3): Part
		local p = part("Orb", Vector3.one * size, pos, color)
		p.Shape = Enum.PartType.Ball
		return p
	end
	pen = { tint = tint, part = part, line = line, ring = ring, ball = ball }

	local draw = MOTIFS[id]
	if draw then
		draw(pen)
		view:SetAttribute("Motif", id)
	else
		-- 将来の追加品で絵がまだないとき：系統の色の紋章（検査で、すべての品に専用の絵があることを確かめる）
		ring(1.6, 0, math.pi * 2, tint)
		ball(Vector3.zero, 1.4, tint)
	end
	return view
end

return Art
