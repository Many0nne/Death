-- Mesures de la carte (#159, docs/carte-regles.md) : part de la surface dehors, cellules de 57 studs avec structure de
-- poursuite, écart entre structures fortes, distance au plus proche obstacle de vue, plus longue ligne de vue
-- (rayons), temps de traversée. Calculées sur la description (Shared.FarmLayout) et ses blocs
-- (Shared.HouseGeometry.build), sans Instance Roblox : tests Lune (FarmLayout.spec) et tools/house-report.
-- Raster au sol d'un stud : hauteur du relief, sommet des obstacles de vue posés au sol, obstacles au passage.
local HouseGeometry = require(script.Parent.HouseGeometry)

local MapMetrics = {}

-- Hauteur des yeux d'un personnage au-dessus du sol (mortel debout ; la Mort voit de 6,3 studs)
MapMetrics.EYE = 5
-- Un obstacle « coupe la vue » s'il dépasse le sol de cette hauteur (docs/carte-regles.md, règle 9)
MapMetrics.TALL_OBSTACLE = 8
-- Côté des cellules de raisonnement (tile de 16 m, ~57 studs)
MapMetrics.CELL = 340 / 6

-- Blocs qui arrêtent la vue s'ils partent du sol : murs, clôtures, troncs, meubles, véhicule, rochers, buissons, maïs,
-- repères (les houppiers, l'eau et les volumes invisibles la laissent passer, comme en jeu)
local SIGHT_KINDS = {
	Wall = true,
	Fence = true,
	Trunk = true,
	Prop = true,
	Detail = true,
	Car = true,
	Rock = true,
	Bush = true,
	Corn = true,
	Landmark = true,
	Partition = true,
	DoorLeaf = true,
	Stump = true,
	Step = true,
	Landing = true,
}
-- Blocs qui arrêtent le passage au niveau des pieds (le maïs et les buissons se traversent)
local SOLID_KINDS = {
	Wall = true,
	Fence = true,
	Trunk = true,
	Prop = true,
	Detail = true,
	Car = true,
	Rock = true,
	Landmark = true,
	Partition = true,
	DoorLeaf = true,
	Stump = true,
	Barrier = true,
	Boundary = true,
	Step = true,
	Landing = true,
}

export type Raster = {
	x0: number,
	z0: number,
	w: number,
	h: number,
	ground: { number },
	sight: { number }, -- sommet absolu des obstacles de vue (0 sans obstacle)
	-- Houppiers : bas et haut absolus (0 sans houppier) ; ils n'arrêtent la vue que d'un œil plus haut que leur bas
	-- (personnage sur une butte qui regarde à travers les feuillages)
	canopyLow: { number },
	canopyTop: { number },
	solid: { boolean },
	outdoor: { boolean }, -- sol d'une zone extérieure
	maxGround: number,
}

-- Cette méthode permet de donner l'index d'une case du raster lorsque l'on lit ou écrit une mesure (nil hors carte).
local function cellIndex(r: Raster, x: number, z: number): number?
	local i, j = math.floor(x - r.x0), math.floor(z - r.z0)
	if i < 0 or j < 0 or i >= r.w or j >= r.h then
		return nil
	end
	return j * r.w + i + 1
end
MapMetrics.cellIndex = cellIndex

-- Cette méthode permet de savoir si le centre d'une case est dans l'emprise au sol d'un bloc lorsque l'on rasterise un
-- bloc tourné ou rond (cylindre debout, boule, bloc tourné autour de la verticale ; sinon sa boîte englobante).
local function footprintContains(p, x: number, z: number): boolean
	local dx, dz = x - p.center.X, z - p.center.Z
	if p.shape == "Ball" then
		local r = p.size.X / 2
		return dx * dx + dz * dz <= r * r
	end
	local b = p.basis
	if not b then
		return true
	end
	if p.shape == "Cylinder" and math.abs(b[1].Y) > 0.99 then
		local r = p.size.Y / 2
		return dx * dx + dz * dz <= r * r
	end
	if math.abs(b[2].Y) > 0.99 then
		return math.abs(dx * b[1].X + dz * b[1].Z) <= p.size.X / 2
			and math.abs(dx * b[3].X + dz * b[3].Z) <= p.size.Z / 2
	end
	return true
end

-- Cette méthode permet de construire le raster au sol de la carte (relief, obstacles de vue, obstacles au passage,
-- dehors) lorsque l'on mesure lignes de vue, zones mortes ou traversées ; seuls les blocs qui partent du sol (à
-- moins de 2 studs) comptent : linteaux, plafonds, étages et houppiers n'arrêtent ni la vue ni le passage au sol.
function MapMetrics.raster(layout, plan): Raster
	local b = layout.bounds
	local r: Raster = {
		x0 = b.x0,
		z0 = b.z0,
		w = b.x1 - b.x0,
		h = b.z1 - b.z0,
		ground = {},
		sight = {},
		canopyLow = {},
		canopyTop = {},
		solid = {},
		outdoor = {},
		maxGround = 0,
	}
	for j = 0, r.h - 1 do
		for i = 0, r.w - 1 do
			local index = j * r.w + i + 1
			local g = HouseGeometry.groundHeight(layout, r.x0 + i + 0.5, r.z0 + j + 0.5)
			r.ground[index] = g
			r.sight[index] = 0
			r.canopyLow[index] = 0
			r.canopyTop[index] = 0
			r.solid[index] = false
			r.outdoor[index] = false
			r.maxGround = math.max(r.maxGround, g)
		end
	end
	-- Cette méthode permet de parcourir les cases couvertes par un rectangle au sol lorsque l'on rasterise un bloc ou
	-- une zone ; un bloc plus fin qu'une case (mur, rang de maïs) marque au moins la case qu'il touche.
	local function each(x0: number, x1: number, z0: number, z1: number, fn: (number, number, number) -> ())
		local i0 = math.max(0, math.floor(x0 - r.x0))
		local i1 = math.min(r.w - 1, math.max(i0, math.ceil(x1 - r.x0) - 1))
		local j0 = math.max(0, math.floor(z0 - r.z0))
		local j1 = math.min(r.h - 1, math.max(j0, math.ceil(z1 - r.z0) - 1))
		for j = j0, j1 do
			for i = i0, i1 do
				fn(j * r.w + i + 1, r.x0 + i + 0.5, r.z0 + j + 0.5)
			end
		end
	end
	for _, room in layout.rooms do
		if room.outdoor and room.level == 0 then
			each(room.x0, room.x1, room.z0, room.z1, function(index)
				r.outdoor[index] = true
			end)
		end
	end
	-- Bâtiments vus du dehors : volumes opaques jusqu'au toit (un œil sur une butte ne voit pas par-dessus un toit) ;
	-- un toit à pans (#165) les rehausse jusqu'à sa pente
	local roofs = plan.roofs or {}
	for _, room in layout.rooms do
		if not room.outdoor and room.level == 0 then
			local roof = HouseGeometry.topY(layout, room) + layout.SLAB
			for _, other in layout.rooms do
				if
					not other.outdoor
					and other.level > 0
					and other.x0 < room.x1
					and room.x0 < other.x1
					and other.z0 < room.z1
					and room.z0 < other.z1
				then
					roof = math.max(roof, HouseGeometry.topY(layout, other) + layout.SLAB)
				end
			end
			each(room.x0, room.x1, room.z0, room.z1, function(index, x, z)
				local pitched = if #roofs > 0 then HouseGeometry.roofTop(roofs, x, z) else nil
				r.sight[index] = math.max(r.sight[index], roof, pitched or 0)
			end)
		end
	end
	for _, p in plan.pieces do
		if p.kind == "Canopy" then
			local minC, maxC = HouseGeometry.extent(p)
			each(minC.X, maxC.X, minC.Z, maxC.Z, function(index)
				if r.canopyTop[index] == 0 or minC.Y < r.canopyLow[index] then
					r.canopyLow[index] = minC.Y
				end
				r.canopyTop[index] = math.max(r.canopyTop[index], maxC.Y)
			end)
			continue
		end
		local sight, solid = SIGHT_KINDS[p.kind] and not p.hitbox and not p.small, SOLID_KINDS[p.kind] and not p.hitbox
		if not (sight or solid) then
			continue
		end
		local minV, maxV = HouseGeometry.extent(p)
		local thin = maxV.X - minV.X < 1 or maxV.Z - minV.Z < 1
		each(minV.X, maxV.X, minV.Z, maxV.Z, function(index, x, z)
			if not thin and not footprintContains(p, x, z) then
				return
			end
			if minV.Y > r.ground[index] + 2 then
				return
			end
			-- Boule (buisson) : sommet réel au-dessus de la case, plus bas vers le bord
			local top = maxV.Y
			if p.shape == "Ball" then
				local radius = p.size.X / 2
				local dx, dz = x - p.center.X, z - p.center.Z
				top = p.center.Y + math.sqrt(math.max(0, radius * radius - dx * dx - dz * dz))
			end
			if sight and top > r.sight[index] then
				r.sight[index] = top
			end
			if solid then
				r.solid[index] = true
			end
		end)
	end
	return r
end

-- Cette méthode permet de savoir si un personnage tient debout, à découvert, sur une case lorsque l'on choisit les
-- points de départ des rayons : dehors, sans obstacle au passage, hors du maïs et des buissons.
function MapMetrics.standable(r: Raster, index: number): boolean
	return r.outdoor[index] and not r.solid[index] and r.sight[index] <= r.ground[index] + 0.1
end

export type SightReport = {
	max: number,
	from: { number },
	to: { number },
	over: number, -- part des rayons dont la vue porte au-delà de `limit`
	limit: number,
	samples: number,
	rays: number,
}

-- Cette méthode permet de lancer un rayon au sol depuis (x, z) dans la direction (dx, dz) lorsque l'on mesure une
-- ligne de vue : rend la plus grande distance à laquelle une cible debout est vue. Balayage d'horizon : relief et
-- obstacles posés au sol cachent tout ce qui passe sous la plus forte pente déjà vue ; un houppier cache les cibles
-- dont la droite des yeux traverse son feuillage (intervalle de pentes).
function MapMetrics.castRay(r: Raster, x: number, z: number, dx: number, dz: number): number
	local eye = MapMetrics.EYE
	local origin = cellIndex(r, x, z)
	if not origin then
		return 0
	end
	local eyeA = r.ground[origin] + eye
	local ceiling = r.maxGround + eye - eyeA -- plus haute cible possible, relative aux yeux
	local stride = 0.8
	local horizon = -math.huge
	local lows, highs = {}, {}
	local seen = 0
	local t = stride
	while true do
		local index = cellIndex(r, x + dx * t, z + dz * t)
		if not index then
			break
		end
		local g = r.ground[index]
		if MapMetrics.standable(r, index) then
			local s = (g + eye - eyeA) / t
			if s > horizon then
				local hidden = false
				for k = 1, #lows do
					if s >= lows[k] and s <= highs[k] then
						hidden = true
						break
					end
				end
				if not hidden then
					seen = t
				end
			end
		end
		local slope = (math.max(g, r.sight[index]) - eyeA) / t
		if slope > horizon then
			horizon = slope
		end
		local top = r.canopyTop[index]
		if top > 0 then
			local a, b = (r.canopyLow[index] - eyeA) / t, (top - eyeA) / t
			local merged = false
			for k = 1, #lows do
				if a <= highs[k] and b >= lows[k] then
					lows[k], highs[k] = math.min(lows[k], a), math.max(highs[k], b)
					merged = true
					break
				end
			end
			if not merged then
				table.insert(lows, a)
				table.insert(highs, b)
			end
		end
		if horizon > ceiling / t then
			break
		end
		t += stride
	end
	return seen
end

-- Cette méthode permet de mesurer les lignes de vue au sol lorsque l'on vérifie la règle 9 : depuis chaque point dehors
-- d'une grille de pas `step`, dans `dirs` directions, un rayon (castRay) ; une cible debout (yeux à EYE au-dessus du
-- sol) est vue si rien ne coupe la droite des yeux aux yeux. Renvoie la plus longue distance vue et la part des
-- rayons au-delà de `limit`.
function MapMetrics.sightLines(r: Raster, step: number, dirs: number, limit: number): SightReport
	local best, from, to = 0, { 0, 0 }, { 0, 0 }
	local samples, rays, over = 0, 0, 0
	local cosines, sines = {}, {}
	for k = 1, dirs do
		local a = (k - 0.5) / dirs * 2 * math.pi
		cosines[k], sines[k] = math.cos(a), math.sin(a)
	end
	local z = r.z0 + step / 2
	while z < r.z0 + r.h do
		local x = r.x0 + step / 2
		while x < r.x0 + r.w do
			local origin = cellIndex(r, x, z)
			if origin and MapMetrics.standable(r, origin) then
				samples += 1
				for k = 1, dirs do
					rays += 1
					local dx, dz = cosines[k], sines[k]
					local seen = MapMetrics.castRay(r, x, z, dx, dz)
					if seen > limit then
						over += 1
					end
					if seen > best then
						best, from, to = seen, { x, z }, { x + dx * seen, z + dz * seen }
					end
				end
			end
			x += step
		end
		z += step
	end
	return {
		max = best,
		from = from,
		to = to,
		over = if rays > 0 then over / rays else 0,
		limit = limit,
		samples = samples,
		rays = rays,
	}
end

-- Cette méthode permet de mesurer la plus grande distance d'un point dehors au plus proche obstacle qui coupe la vue
-- (au moins TALL_OBSTACLE au-dessus du sol) lorsque l'on vérifie la règle 4 (pas de zone morte) : transformée de
-- distance en deux passes (voisins à 1 et √2) ; renvoie la distance et le point le plus exposé.
function MapMetrics.deadZone(r: Raster): (number, { number })
	local inf = math.huge
	local d: { number } = {}
	for index = 1, r.w * r.h do
		d[index] = if r.sight[index] - r.ground[index] >= MapMetrics.TALL_OBSTACLE then 0 else inf
	end
	local diag = math.sqrt(2)
	-- Cette méthode permet de relâcher la distance d'une case par une voisine lorsque l'on propage la transformée.
	local function relax(index: number, i: number, j: number, cost: number)
		if i >= 0 and j >= 0 and i < r.w and j < r.h then
			local v = d[j * r.w + i + 1] + cost
			if v < d[index] then
				d[index] = v
			end
		end
	end
	for j = 0, r.h - 1 do
		for i = 0, r.w - 1 do
			local index = j * r.w + i + 1
			relax(index, i - 1, j, 1)
			relax(index, i, j - 1, 1)
			relax(index, i - 1, j - 1, diag)
			relax(index, i + 1, j - 1, diag)
		end
	end
	for j = r.h - 1, 0, -1 do
		for i = r.w - 1, 0, -1 do
			local index = j * r.w + i + 1
			relax(index, i + 1, j, 1)
			relax(index, i, j + 1, 1)
			relax(index, i + 1, j + 1, diag)
			relax(index, i - 1, j + 1, diag)
		end
	end
	local worst, at = 0, { 0, 0 }
	for j = 0, r.h - 1 do
		for i = 0, r.w - 1 do
			local index = j * r.w + i + 1
			if r.outdoor[index] and not r.solid[index] and d[index] > worst then
				worst, at = d[index], { r.x0 + i + 0.5, r.z0 + j + 0.5 }
			end
		end
	end
	return worst, at
end

-- Cette méthode permet de mesurer le plus court chemin à pied au sol entre deux points lorsque l'on rapporte un temps
-- de traversée : grille de 2 studs, un nœud est praticable si aucune case solide n'est à moins d'un stud et demi
-- (gabarit des bots), déplacements en 8 directions ; renvoie la longueur en studs (math.huge sans chemin).
function MapMetrics.walkDistance(r: Raster, ax: number, az: number, bx: number, bz: number): number
	local s = 2
	local cols, rows = math.floor(r.w / s), math.floor(r.h / s)
	local open: { boolean } = {}
	for j = 0, rows - 1 do
		for i = 0, cols - 1 do
			local cx, cz = r.x0 + i * s + s / 2, r.z0 + j * s + s / 2
			local free = true
			for oz = -1.5, 1.5, 1 do
				for ox = -1.5, 1.5, 1 do
					local index = cellIndex(r, cx + ox, cz + oz)
					if not index or r.solid[index] then
						free = false
					end
				end
			end
			open[j * cols + i + 1] = free
		end
	end
	-- Cette méthode permet de donner le nœud praticable le plus proche d'un point lorsque l'on pose départ et arrivée.
	local function nodeOf(x: number, z: number): number?
		local ci, cj = math.floor((x - r.x0) / s), math.floor((z - r.z0) / s)
		for radius = 0, 4 do
			for dj = -radius, radius do
				for di = -radius, radius do
					local i, j = ci + di, cj + dj
					if i >= 0 and j >= 0 and i < cols and j < rows and open[j * cols + i + 1] then
						return j * cols + i + 1
					end
				end
			end
		end
		return nil
	end
	local start, goal = nodeOf(ax, az), nodeOf(bx, bz)
	if not start or not goal then
		return math.huge
	end
	-- Tas binaire (distance, nœud) pour Dijkstra
	local heapD, heapN = {}, {}
	-- Cette méthode permet d'ajouter un nœud au tas lorsque sa distance baisse.
	local function push(dist: number, node: number)
		local k = #heapD + 1
		heapD[k], heapN[k] = dist, node
		while k > 1 do
			local parent = k // 2
			if heapD[parent] <= heapD[k] then
				break
			end
			heapD[parent], heapD[k] = heapD[k], heapD[parent]
			heapN[parent], heapN[k] = heapN[k], heapN[parent]
			k = parent
		end
	end
	-- Cette méthode permet de retirer le nœud le plus proche du tas lorsque Dijkstra avance.
	local function pop(): (number, number)
		local d, n = heapD[1], heapN[1]
		local last = #heapD
		heapD[1], heapN[1] = heapD[last], heapN[last]
		heapD[last], heapN[last] = nil, nil
		local k = 1
		while true do
			local l, rr, m = 2 * k, 2 * k + 1, k
			if l <= #heapD and heapD[l] < heapD[m] then
				m = l
			end
			if rr <= #heapD and heapD[rr] < heapD[m] then
				m = rr
			end
			if m == k then
				break
			end
			heapD[m], heapD[k] = heapD[k], heapD[m]
			heapN[m], heapN[k] = heapN[k], heapN[m]
			k = m
		end
		return d, n
	end
	local dist: { [number]: number } = { [start] = 0 }
	push(0, start)
	local moves = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 } }
	for _, diagonal in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
		table.insert(moves, { diagonal[1], diagonal[2], math.sqrt(2) })
	end
	while #heapD > 0 do
		local d, node = pop()
		if node == goal then
			return d * s
		end
		if d <= dist[node] then
			local i, j = (node - 1) % cols, (node - 1) // cols
			for _, m in moves do
				local ni, nj = i + m[1], j + m[2]
				if ni >= 0 and nj >= 0 and ni < cols and nj < rows then
					local next = nj * cols + ni + 1
					-- En diagonale, les deux voisins droits doivent être libres (pas de coin coupé)
					local cornerFree = m[3] == 1 or (open[j * cols + ni + 1] and open[nj * cols + i + 1])
					if open[next] and cornerFree then
						local nd = d + m[3]
						if nd < (dist[next] or math.huge) then
							dist[next] = nd
							push(nd, next)
						end
					end
				end
			end
		end
	end
	return math.huge
end

-- Cette méthode permet de savoir si un point haut (x, y, z) se voit depuis les yeux d'un personnage debout en (ax, az)
-- lorsque l'on vérifie qu'un repère se voit de loin : la droite des yeux au point passe au-dessus du relief, des
-- obstacles posés au sol (bâtiments jusqu'au toit) et hors des houppiers.
function MapMetrics.sees(r: Raster, ax: number, az: number, x: number, y: number, z: number): boolean
	local origin = cellIndex(r, ax, az)
	if not origin then
		return false
	end
	local eyeA = r.ground[origin] + MapMetrics.EYE
	local dx, dz = x - ax, z - az
	local length = math.sqrt(dx * dx + dz * dz)
	local t = 0.8
	while t < length - 1 do
		local index = cellIndex(r, ax + dx * t / length, az + dz * t / length)
		if index then
			local line = eyeA + (y - eyeA) * t / length
			if math.max(r.ground[index], r.sight[index]) >= line then
				return false
			end
			if r.canopyTop[index] > 0 and line >= r.canopyLow[index] and line <= r.canopyTop[index] then
				return false
			end
		end
		t += 0.8
	end
	return true
end

-- Cette méthode permet de mesurer la part des points dehors (grille de pas `step`) d'où l'on voit au moins un des
-- sommets donnés ({ x, y, z }) lorsque l'on vérifie qu'un repère haut se voit de toute la carte (règle 10).
function MapMetrics.landmarkShare(r: Raster, tops: { { number } }, step: number): number
	local seen, total = 0, 0
	for z = r.z0 + step / 2, r.z0 + r.h, step do
		for x = r.x0 + step / 2, r.x0 + r.w, step do
			local index = cellIndex(r, x, z)
			if index and MapMetrics.standable(r, index) then
				total += 1
				for _, top in tops do
					if MapMetrics.sees(r, x, z, top[1], top[2], top[3]) then
						seen += 1
						break
					end
				end
			end
		end
	end
	return if total > 0 then seen / total else 0
end

-- Cette méthode permet de donner le sommet de chaque repère haut (silo, moulin) d'une description lorsque l'on mesure
-- leur visibilité : { x, y, z } un peu sous le point le plus haut.
function MapMetrics.landmarkTops(layout): { { number } }
	local tops = {}
	for _, f in layout.features or {} do
		if f.kind == "Silo" then
			table.insert(tops, { f.x, (f.y or 0) + f.height + f.radius - 1, f.z })
		elseif f.kind == "Windmill" then
			local h = HouseGeometry.WINDMILL.cap[2]
			for _, section in HouseGeometry.WINDMILL.tower do
				h += section[2]
			end
			table.insert(tops, { f.x, (f.y or 0) + h - 1, f.z })
		end
	end
	return tops
end

export type Structure = {
	id: string,
	strong: boolean,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	cx: number,
	cz: number,
}

-- Cette méthode permet de lister les structures de poursuite (autour desquelles on tourne) lorsque l'on mesure leur
-- répartition : chaque bâtiment (pièces du rez qui se touchent, fortes), chaque repère haut (fort), chaque meuble
-- extérieur marqué `structure` (« strong » ou « weak »).
function MapMetrics.structures(layout): { Structure }
	local list: { Structure } = {}
	-- Bâtiments : composantes de pièces intérieures du rez qui se touchent
	local indoor = {}
	for _, room in layout.rooms do
		if not room.outdoor and room.level == 0 then
			table.insert(indoor, room)
		end
	end
	local group = {}
	for i = 1, #indoor do
		group[i] = i
	end
	-- Cette méthode permet de trouver le représentant du groupe d'une pièce lorsque l'on réunit les pièces d'un bâtiment.
	local function find(i: number): number
		while group[i] ~= i do
			group[i] = group[group[i]]
			i = group[i]
		end
		return i
	end
	for i, a in indoor do
		for j = i + 1, #indoor do
			local c = indoor[j]
			local touch = a.x0 <= c.x1 + 1e-6 and c.x0 <= a.x1 + 1e-6 and a.z0 <= c.z1 + 1e-6 and c.z0 <= a.z1 + 1e-6
			if touch then
				group[find(i)] = find(j)
			end
		end
	end
	local boxes: { [number]: Structure } = {}
	for i, room in indoor do
		local g = find(i)
		local s = boxes[g]
		if not s then
			s = { id = room.id, strong = true, x0 = room.x0, x1 = room.x1, z0 = room.z0, z1 = room.z1, cx = 0, cz = 0 }
			boxes[g] = s
			table.insert(list, s)
		end
		s.x0, s.x1 = math.min(s.x0, room.x0), math.max(s.x1, room.x1)
		s.z0, s.z1 = math.min(s.z0, room.z0), math.max(s.z1, room.z1)
	end
	for _, f in layout.features or {} do
		if f.kind == "Silo" or f.kind == "Windmill" then
			local half = if f.kind == "Silo" then f.radius else HouseGeometry.WINDMILL.tower[1][1]
			table.insert(list, {
				id = f.id,
				strong = true,
				x0 = f.x - half,
				x1 = f.x + half,
				z0 = f.z - half,
				z1 = f.z + half,
				cx = 0,
				cz = 0,
			})
		end
	end
	for _, prop in layout.props do
		if prop.structure then
			local hx, hz = prop.size[1] / 2, prop.size[3] / 2
			table.insert(list, {
				id = prop.id,
				strong = prop.structure == "strong",
				x0 = prop.x - hx,
				x1 = prop.x + hx,
				z0 = prop.z - hz,
				z1 = prop.z + hz,
				cx = 0,
				cz = 0,
			})
		end
	end
	for _, s in list do
		s.cx, s.cz = (s.x0 + s.x1) / 2, (s.z0 + s.z1) / 2
	end
	table.sort(list, function(a, b)
		return a.id < b.id
	end)
	return list
end

export type CellReport = { total: number, playable: number, withStructure: number, share: number, empty: { string } }

-- Cette méthode permet de mesurer la part des cellules jouables qui contiennent une structure de poursuite lorsque l'on
-- vérifie la règle 3 : la carte est découpée en cellules de CELL studs ; une cellule est jouable si au moins un quart
-- de sa surface se parcourt (dehors hors de l'eau, ou dans un bâtiment) ; elle contient une structure si le centre
-- d'une structure y tombe ou si un bâtiment couvre au moins un quart de sa surface.
function MapMetrics.cells(layout, r: Raster, structures: { Structure }): CellReport
	local b = layout.bounds
	local n = math.floor((b.x1 - b.x0) / MapMetrics.CELL + 0.5)
	local size = (b.x1 - b.x0) / n
	local report: CellReport = { total = n * n, playable = 0, withStructure = 0, share = 0, empty = {} }
	for cj = 0, n - 1 do
		for ci = 0, n - 1 do
			local x0, z0 = b.x0 + ci * size, b.z0 + cj * size
			local walk, total = 0, 0
			for z = z0 + 0.5, z0 + size - 0.5, 2 do
				for x = x0 + 0.5, x0 + size - 0.5, 2 do
					total += 1
					local index = cellIndex(r, x, z)
					if index and (not r.outdoor[index] or not r.solid[index]) then
						walk += 1
					end
				end
			end
			if walk < total / 4 then
				continue
			end
			report.playable += 1
			local has = false
			for _, s in structures do
				local inside = s.cx >= x0 and s.cx < x0 + size and s.cz >= z0 and s.cz < z0 + size
				local covered = math.max(0, math.min(s.x1, x0 + size) - math.max(s.x0, x0))
					* math.max(0, math.min(s.z1, z0 + size) - math.max(s.z0, z0))
				if inside or (s.strong and covered >= size * size / 4) then
					has = true
					break
				end
			end
			if has then
				report.withStructure += 1
			else
				table.insert(
					report.empty,
					string.format("(%d, %d)", math.floor(x0 + size / 2), math.floor(z0 + size / 2))
				)
			end
		end
	end
	report.share = if report.playable > 0 then report.withStructure / report.playable else 0
	return report
end

-- Cette méthode permet de mesurer le plus petit écart (bord à bord) entre deux structures fortes lorsque l'on vérifie
-- la règle 5 ; renvoie l'écart et les deux identifiants.
function MapMetrics.strongGap(structures: { Structure }): (number, string?, string?)
	local best, a, c = math.huge, nil, nil
	for i, s in structures do
		for j = i + 1, #structures do
			local o = structures[j]
			if s.strong and o.strong then
				local dx = math.max(s.x0 - o.x1, o.x0 - s.x1, 0)
				local dz = math.max(s.z0 - o.z1, o.z0 - s.z1, 0)
				local gap = math.sqrt(dx * dx + dz * dz)
				if gap < best then
					best, a, c = gap, s.id, o.id
				end
			end
		end
	end
	return best, a, c
end

export type Share = { indoor: number, outdoor: number, water: number, corn: number, share: number, shareNoCorn: number }

-- Cette méthode permet de mesurer la part de la surface praticable qui est dehors lorsque l'on vérifie la règle 6 :
-- chaque sol où l'on marche compte une fois (une nef sur deux niveaux n'a qu'un sol ; une cage d'escalier compte une
-- fois), l'eau est retirée ; shareNoCorn retire aussi le maïs.
function MapMetrics.outdoorShare(layout): Share
	local indoor, outdoor, water, corn = 0, 0, 0, 0
	for _, room in layout.rooms do
		local area = (room.x1 - room.x0) * (room.z1 - room.z0)
		if room.outdoor then
			outdoor += area
		else
			indoor += area
		end
	end
	for _, f in layout.features or {} do
		if f.kind == "Water" then
			water += (f.x1 - f.x0) * (f.z1 - f.z0)
		elseif f.kind == "Corn" then
			corn += (f.x1 - f.x0) * (f.z1 - f.z0)
		end
	end
	local walk = outdoor - water
	return {
		indoor = indoor,
		outdoor = outdoor,
		water = water,
		corn = corn,
		share = walk / (walk + indoor),
		shareNoCorn = (walk - corn) / (walk - corn + indoor),
	}
end

return MapMetrics
