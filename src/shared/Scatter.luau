-- Placement naturel des éléments du terrain (arbres, rochers, buissons, souches) : disque de Poisson à densité
-- variable (Bridson, 2007 : distance minimale r entre deux points, k essais par point actif dans l'anneau [r, 2r]),
-- densité modulée par un bruit basse fréquence (bosquets serrés et clairières), classes posées l'une après l'autre
-- sans chevauchement, zones interdites. Graine fixe : même tirage à chaque construction, sur Roblox comme sous Lune.
-- Règles et sources : docs/carte-regles.md. Sans Instance Roblox (testable sous Lune).
local Scatter = {}

export type Point = { x: number, z: number, r: number }

export type Options = {
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	seed: number,
	-- Distance minimale entre deux points de la classe autour de (x, z) ; nil : aucun point ici (clairière, zone sans
	-- cette classe). Entre deux points, la plus grande des deux distances s'applique.
	spacing: (x: number, z: number) -> number?,
	-- Bornes de spacing (taille de la grille d'accélération et rayon de recherche)
	rMin: number,
	rMax: number,
	-- Rayon d'emprise d'un point de la classe : il ne chevauche aucune emprise déjà posée (others), écart `gap` compris
	radius: ((x: number, z: number) -> number)?,
	gap: number?,
	others: { Point }?,
	-- Vrai si le point (emprise de rayon r) tombe dans une zone interdite (bâtiment, allée, devant d'une porte…)
	blocked: ((x: number, z: number, r: number) -> boolean)?,
	k: number?,
}

-- Cette méthode permet de tirer des nombres pseudo-aléatoires reproductibles (0..1) lorsque l'on place les éléments du
-- terrain : générateur de Park-Miller, exact en nombres flottants (même suite sur Roblox et sous Lune).
function Scatter.random(seed: number): () -> number
	local state = seed % 2147483646 + 1
	return function()
		state = (state * 48271) % 2147483647
		return (state - 1) / 2147483646
	end
end

-- Cette méthode permet de donner une valeur pseudo-aléatoire fixe (0..1) à un nœud entier d'un réseau lorsque l'on
-- calcule le bruit : hachage entier de (i, j, graine), calculs exacts en flottants (produits sous 2^53).
local function lattice(i: number, j: number, seed: number): number
	local P = 1000003
	local h = (i * 73856093 + j * 19349663 + (seed % P) * 83492791) % P
	h = (h * h * 7 + h * 13 + 17) % P
	h = (h * 48271 + 11) % P
	return h / P
end

-- Cette méthode permet de lisser une interpolation entre deux nœuds du réseau lorsque l'on calcule le bruit.
local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

-- Cette méthode permet de créer un bruit de valeur basse fréquence (0..1, deux octaves) lorsque l'on module la densité :
-- `scale` = distance entre deux nœuds de la première octave (taille des bosquets et des clairières).
function Scatter.noise(seed: number, scale: number): (x: number, z: number) -> number
	-- Cette méthode permet de calculer une octave du bruit en un point lorsque l'on interpole entre quatre nœuds.
	local function octave(x: number, z: number, s: number, octaveSeed: number): number
		local u, v = x / s, z / s
		local i, j = math.floor(u), math.floor(v)
		local fu, fv = smooth(u - i), smooth(v - j)
		local a = lattice(i, j, octaveSeed)
		local b = lattice(i + 1, j, octaveSeed)
		local c = lattice(i, j + 1, octaveSeed)
		local d = lattice(i + 1, j + 1, octaveSeed)
		return (a + (b - a) * fu) * (1 - fv) + (c + (d - c) * fu) * fv
	end
	return function(x: number, z: number): number
		return (octave(x, z, scale, seed) * 2 + octave(x, z, scale / 2, seed + 101)) / 3
	end
end

-- Cette méthode permet de ranger des emprises dans une grille de cases lorsque l'on cherche vite les voisines d'un
-- point (multi-classe : emprises des classes déjà posées).
local function bucketGrid(points: { Point }, cell: number)
	local cells: { [number]: { Point } } = {}
	local maxR = 0
	for _, p in points do
		local key = math.floor(p.x / cell) * 65536 + math.floor(p.z / cell)
		local list = cells[key]
		if not list then
			list = {}
			cells[key] = list
		end
		table.insert(list, p)
		maxR = math.max(maxR, p.r)
	end
	return cells, maxR
end

-- Cette méthode permet de poser les points d'une classe par disque de Poisson à densité variable lorsque l'on peuple
-- le terrain ; renvoie les points dans l'ordre de leur pose (déterministe pour une graine donnée). Les germes balaient
-- le domaine en grille (pas rMax) : chaque îlot permis reçoit des points, même séparé des autres.
function Scatter.poisson(o: Options): { Point }
	local rnd = Scatter.random(o.seed)
	local k = o.k or 30
	local gap = o.gap or 0
	local radiusOf = o.radius or function()
		return 0
	end
	local cell = o.rMin / math.sqrt(2)
	local cols = math.ceil((o.x1 - o.x0) / cell) + 1
	local grid: { [number]: number } = {} -- case -> index du point (au plus un par case : r >= rMin)
	local points: { Point } = {}
	local spacings: { number } = {}
	local active: { number } = {}
	local otherCell = 8
	local others, otherMax = bucketGrid(o.others or {}, otherCell)

	-- Cette méthode permet de donner l'index de case d'un point lorsque l'on range ou cherche un point de la classe.
	local function cellOf(x: number, z: number): (number, number)
		return math.floor((x - o.x0) / cell), math.floor((z - o.z0) / cell)
	end

	-- Cette méthode permet de savoir si un point candidat respecte toutes les règles lorsque l'on essaie de le poser :
	-- dans le domaine, permis (spacing), hors zone interdite, loin des points de sa classe et des autres emprises.
	local function accept(x: number, z: number): (boolean, number?, number?)
		if x < o.x0 or x > o.x1 or z < o.z0 or z > o.z1 then
			return false
		end
		local r = o.spacing(x, z)
		if not r then
			return false
		end
		local own = radiusOf(x, z)
		if o.blocked and o.blocked(x, z, own) then
			return false
		end
		local ci, cj = cellOf(x, z)
		local reach = math.ceil(math.max(r, o.rMax) / cell)
		for di = -reach, reach do
			for dj = -reach, reach do
				local index = grid[(ci + di) * cols + (cj + dj)]
				if index then
					local p = points[index]
					local need = math.max(r, spacings[index])
					local dx, dz = p.x - x, p.z - z
					if dx * dx + dz * dz < need * need then
						return false
					end
				end
			end
		end
		local oreach = math.ceil((own + otherMax + gap) / otherCell)
		local oi, oj = math.floor(x / otherCell), math.floor(z / otherCell)
		for di = -oreach, oreach do
			for dj = -oreach, oreach do
				for _, p in others[(oi + di) * 65536 + (oj + dj)] or {} do
					local need = own + p.r + gap
					local dx, dz = p.x - x, p.z - z
					if dx * dx + dz * dz < need * need then
						return false
					end
				end
			end
		end
		return true, r, own
	end

	-- Cette méthode permet d'ajouter un point accepté lorsque le tirage le garde ; il devient actif.
	local function add(x: number, z: number, r: number, own: number)
		table.insert(points, { x = x, z = z, r = own })
		table.insert(spacings, r)
		local ci, cj = cellOf(x, z)
		grid[ci * cols + cj] = #points
		table.insert(active, #points)
	end

	-- Cette méthode permet de faire croître le tirage autour des points actifs lorsque l'on a posé un germe (Bridson).
	local function grow()
		while #active > 0 do
			local slot = math.floor(rnd() * #active) + 1
			local index = active[slot]
			local p, r = points[index], spacings[index]
			local found = false
			for _ = 1, k do
				local angle = rnd() * 2 * math.pi
				local distance = r * (1 + rnd())
				local x, z = p.x + math.cos(angle) * distance, p.z + math.sin(angle) * distance
				local ok, rq, own = accept(x, z)
				if ok then
					add(x, z, rq :: number, own :: number)
					found = true
					break
				end
			end
			if not found then
				active[slot] = active[#active]
				table.remove(active)
			end
		end
	end

	-- Germes : k essais au hasard dans chaque case de rMax de côté (un domaine encombré de zones interdites reste
	-- ensemencé partout où c'est permis)
	local step = o.rMax
	local z = o.z0
	while z < o.z1 do
		local x = o.x0
		while x < o.x1 do
			for _ = 1, k do
				local gx, gz = x + rnd() * step, z + rnd() * step
				local ok, r, own = accept(gx, gz)
				if ok then
					add(gx, gz, r :: number, own :: number)
					grow()
					break
				end
			end
			x += step
		end
		z += step
	end
	return points
end

-- Cette méthode permet de mesurer la plus petite distance entre deux points d'une liste lorsque l'on vérifie un tirage
-- (tests, rapport) ; renvoie math.huge pour moins de deux points.
function Scatter.minDistance(points: { Point }): number
	local best = math.huge
	for i = 1, #points do
		for j = i + 1, #points do
			local dx, dz = points[i].x - points[j].x, points[i].z - points[j].z
			best = math.min(best, math.sqrt(dx * dx + dz * dz))
		end
	end
	return best
end

return Scatter
