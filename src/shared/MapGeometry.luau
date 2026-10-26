--!strict
-- マス目 ⇔ ワールド座標の変換（サーバーの組み立てとクライアントのミニマップで共通）。
-- 城は x 方向の中央が 0。最下段（y=1）の南端が z=0 で、北（象徴側）へ行くほど z がマイナス。
-- スタート地点（y=0）は z=0 より南（プラス側）。
-- 城主の復活広場（y=height+1）は最上段より北。象徴の列を中心に横 1 マス内の小部屋（設計書 4.5）。

local MapGeometry = {}

export type Dims = { width: number, height: number, cellSize: number, startDepth: number, plazaDepth: number }

-- 復活広場の x の範囲（マス番号）。象徴は最上段の中央
function MapGeometry.plazaColumns(d: Dims): (number, number)
	local sx = math.ceil(d.width / 2)
	return sx, sx
end

-- マス (x, y) の中心の x, z
function MapGeometry.cellCenter(d: Dims, x: number, y: number): (number, number)
	return (x - (d.width + 1) / 2) * d.cellSize, -(y - 0.5) * d.cellSize
end

-- ワールドの x, z からマス。城の外なら nil（スタート地点は y=0）
function MapGeometry.worldToCell(d: Dims, wx: number, wz: number): (number?, number?)
	local x = math.floor(wx / d.cellSize + d.width / 2) + 1
	if x < 1 or x > d.width then
		return nil, nil
	end
	if wz > 0 then
		if wz <= d.startDepth then
			return x, 0
		end
		return nil, nil
	end
	local y = math.floor(-wz / d.cellSize) + 1
	if y > d.height then
		local lo, hi = MapGeometry.plazaColumns(d)
		if -wz <= d.height * d.cellSize + d.plazaDepth and x >= lo and x <= hi then
			return x, d.height + 1
		end
		return nil, nil
	end
	return x, y
end

-- 城全体の外枠（x の最小・最大、z の最小・最大）
function MapGeometry.bounds(d: Dims): (number, number, number, number)
	local half = d.width * d.cellSize / 2
	return -half, half, -d.height * d.cellSize - d.plazaDepth, d.startDepth
end

-- スタート地点（無敵エリア）の中かどうか（設計書 11.1b G-11）
function MapGeometry.isStartArea(d: Dims, wx: number, wz: number): boolean
	local half = d.width * d.cellSize / 2
	return wx >= -half and wx <= half and wz >= 0 and wz <= d.startDepth
end

return MapGeometry
