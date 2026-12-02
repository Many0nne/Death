-- Enveloppe des bâtiments (#165) : toits (deux pans, toit brisé de grange, appentis) posés sur les dalles des pièces
-- du haut, pignons et rehausses, souches de cheminée, lanterneau, puis l'habillage des façades (planches d'angle,
-- encadrements des portes du dehors, portes de grange coulissantes) et la barrière en bois le long de la clôture. Pur
-- (aucune instance) : appelé par Shared.HouseGeometry, qu'il reçoit en paramètre (geometry) pour ses calculs de
-- niveaux et de portes.
-- Rien de cette enveloppe n'arrête le joueur : toits et rehausses arrêtent les rayons (lampe torche, vue) mais pas le
-- passage (Server.HouseBuilder, type « Roof »), l'habillage ne gêne rien (type « Trim »). La carte se joue donc
-- exactement comme sans enveloppe, et aucun toit ne devient un marchepied (docs/carte-regles.md).
local Envelope = {}

local EPS = 1e-6

-- Réglages : épaisseur des pans, débord des avant-toits (côtés) et des rives (pignons), faîtage, planches d'angle,
-- encadrements de portes (largeur, saillie), portes de grange (largeur d'ouverture minimale, saillie des vantaux)
Envelope.ROOF_THICKNESS = 0.4
Envelope.EAVE = 1.5
Envelope.RAKE = 0.8
Envelope.RIDGE = { width = 1, height = 0.5 }
Envelope.CORNER = { size = 0.9, out = 0.3 }
Envelope.FRAME = { width = 0.6, wide = 0.9, out = 0.25, into = 0.1, wideFrom = 12 }
Envelope.BARN_DOOR = { minWidth = 8, out = 0.3, thickness = 0.3, board = 0.35 }

export type Roof = {
	id: string,
	family: string?,
	room: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	base: number,
	ridge: string,
	width: number,
	length: number,
	-- Profil en travers du faîtage : points (u, h) de u = 0 à u = width, h au-dessus de base
	points: { { number } },
	-- Débords : côté u = 0, côté u = width, pignon v = 0, pignon v = length
	overhang: { number },
	chimney: boolean?,
	cupola: boolean?,
}

-- Cette méthode permet de faire le produit vectoriel de deux vecteurs lorsque l'on complète les axes d'un bloc tourné.
local function cross(a: Vector3, b: Vector3): Vector3
	return Vector3.new(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X)
end

-- Cette méthode permet de créer un bloc de l'enveloppe (centre, taille dans ses axes, axes facultatifs) lorsque l'on
-- pose un pan, un pignon ou un habillage ; même schéma que HouseGeometry.Piece.
local function newPiece(
	kind: string,
	name: string,
	roomId: string?,
	center: Vector3,
	size: Vector3,
	basis: { Vector3 }?,
	shape: string?
)
	return {
		kind = kind,
		name = name,
		room = roomId,
		center = center,
		size = size,
		basis = basis,
		shape = shape,
		tags = {},
		attributes = if roomId then { RoomId = roomId } else {},
	}
end

-- Cette méthode permet de créer un bloc droit à partir de ses coins lorsque l'enveloppe raisonne en intervalles.
local function boxPiece(kind: string, name: string, roomId: string?, minV: Vector3, maxV: Vector3)
	return newPiece(kind, name, roomId, (minV + maxV) / 2, maxV - minV)
end

-- Cette méthode permet de calculer le profil d'un toit (points (u, h) en travers du faîtage) lorsque l'on résout sa
-- description : deux pans (pitch), toit brisé (gambrel : pente basse sur lowerRun studs, puis pente haute) ou appentis
-- (pente unique, bas du côté fall).
function Envelope.profile(def, width: number): { { number } }
	-- Cette méthode permet de donner la tangente d'un angle en degrés lorsque l'on calcule la hauteur d'un pan.
	local tan = function(degrees: number)
		return math.tan(math.rad(degrees))
	end
	if def.shape == "LeanTo" then
		local rise = width * tan(def.pitch)
		-- u croît vers le nord (faîtage X) ou vers l'est (faîtage Z) : le bas est en u = width si la pente tombe par là
		local lowAtEnd = def.fall == "North" or def.fall == "East"
		return if lowAtEnd then { { 0, rise }, { width, 0 } } else { { 0, 0 }, { width, rise } }
	elseif def.shape == "Gambrel" then
		local g = def.gambrel
		-- Bâtiment trop étroit pour le brisis : un toit à deux pans de la pente basse (aucun segment de longueur nulle)
		if g.lowerRun >= width / 2 then
			return { { 0, 0 }, { width / 2, width / 2 * tan(g.lower) }, { width, 0 } }
		end
		local a = g.lowerRun
		local knee = a * tan(g.lower)
		local top = knee + (width / 2 - a) * tan(g.upper)
		return { { 0, 0 }, { a, knee }, { width / 2, top }, { width - a, knee }, { width, 0 } }
	end
	local top = width / 2 * tan(def.pitch)
	return { { 0, 0 }, { width / 2, top }, { width, 0 } }
end

-- Cette méthode permet de savoir si deux toits se touchent par un bord (même ligne, tronçons qui se recouvrent) lorsque
-- l'on supprime le débord entre deux toits voisins ; side : « u0 », « u1 », « v0 », « v1 » du premier.
local function touches(r, side: string, others): boolean
	-- atX : le bord est à x constant (il court en z)
	local atX = (r.ridge == "X") == (side == "v0" or side == "v1")
	local line
	if r.ridge == "X" then
		line = if side == "u0" then r.z0 elseif side == "u1" then r.z1 elseif side == "v0" then r.x0 else r.x1
	else
		line = if side == "u0" then r.x0 elseif side == "u1" then r.x1 elseif side == "v0" then r.z0 else r.z1
	end
	for _, o in others do
		if o == r then
			continue
		end
		if atX then
			if
				(math.abs(o.x0 - line) < EPS or math.abs(o.x1 - line) < EPS)
				and o.z0 < r.z1 - EPS
				and r.z0 < o.z1 - EPS
			then
				return true
			end
		elseif
			(math.abs(o.z0 - line) < EPS or math.abs(o.z1 - line) < EPS)
			and o.x0 < r.x1 - EPS
			and r.x0 < o.x1 - EPS
		then
			return true
		end
	end
	return false
end

-- Cette méthode permet de résoudre les toits de la description (layout.roofs : pièces couvertes, sens du faîtage,
-- forme) en rectangles posés sur la plus haute dalle de leurs pièces lorsque l'on construit la carte ou mesure ses
-- vues ; renvoie aussi les incohérences (pièce inconnue, toit sur du vide, pièce du haut sans toit ou sous deux toits).
function Envelope.resolve(layout, geometry): ({ Roof }, { string })
	local roofs: { Roof } = {}
	local problems: { string } = {}
	if not layout.roofs then
		return roofs, problems
	end
	local byId = geometry.roomsById(layout)
	local count: { [string]: number } = {}
	for _, def in layout.roofs do
		local x0, x1, z0, z1, base = math.huge, -math.huge, math.huge, -math.huge, -math.huge
		local ok = #def.rooms > 0
		for _, id in def.rooms do
			local room = byId[id]
			if not room or room.outdoor then
				table.insert(problems, string.format("toit %s : pièce inconnue ou dehors %s", def.id, tostring(id)))
				ok = false
				continue
			end
			count[id] = (count[id] or 0) + 1
			x0, x1 = math.min(x0, room.x0), math.max(x1, room.x1)
			z0, z1 = math.min(z0, room.z0), math.max(z1, room.z1)
			base = math.max(base, geometry.topY(layout, room) + layout.SLAB)
		end
		if not ok then
			continue
		end
		if def.ridge ~= "X" and def.ridge ~= "Z" then
			table.insert(problems, string.format("toit %s : faîtage %s (X ou Z attendu)", def.id, tostring(def.ridge)))
			continue
		end
		if def.shape == "LeanTo" then
			local across = if def.ridge == "X" then { North = true, South = true } else { East = true, West = true }
			if not across[def.fall] then
				table.insert(
					problems,
					string.format("toit %s : pente %s en travers du faîtage attendue", def.id, tostring(def.fall))
				)
				continue
			end
		end
		-- Le rectangle du toit doit être couvert par des bâtiments (aucun toit sur une zone extérieure)
		local covers = {}
		for _, room in layout.rooms do
			if not room.outdoor and room.level == 0 then
				table.insert(covers, { x0 = room.x0, x1 = room.x1, z0 = room.z0, z1 = room.z1 })
			end
		end
		if not geometry.covered({ x0 = x0, x1 = x1, z0 = z0, z1 = z1 }, covers) then
			table.insert(problems, string.format("toit %s : couvre une zone sans bâtiment", def.id))
		end
		local width = if def.ridge == "X" then z1 - z0 else x1 - x0
		local length = if def.ridge == "X" then x1 - x0 else z1 - z0
		table.insert(roofs, {
			id = def.id,
			family = def.family,
			room = def.rooms[1],
			x0 = x0,
			x1 = x1,
			z0 = z0,
			z1 = z1,
			base = base,
			ridge = def.ridge,
			width = width,
			length = length,
			points = Envelope.profile(def, width),
			overhang = { 0, 0, 0, 0 },
			chimney = def.chimney,
			cupola = def.cupola,
		})
	end
	for _, room in layout.rooms do
		if room.roof and not room.outdoor and (count[room.id] or 0) ~= 1 then
			table.insert(
				problems,
				string.format("%s : pièce du haut sous %d toit(s), 1 attendu", room.id, count[room.id] or 0)
			)
		end
	end
	for _, r in roofs do
		local first, last = r.points[1], r.points[#r.points]
		-- Avant-toit sur un côté bas libre, rien contre un mur haut (appentis) ou un toit voisin ; rive sur un pignon libre
		r.overhang = {
			if first[2] < EPS and not touches(r, "u0", roofs) then Envelope.EAVE else 0,
			if last[2] < EPS and not touches(r, "u1", roofs) then Envelope.EAVE else 0,
			if touches(r, "v0", roofs) then 0 else Envelope.RAKE,
			if touches(r, "v1", roofs) then 0 else Envelope.RAKE,
		}
	end
	return roofs, problems
end

-- Cette méthode permet de donner la hauteur (absolue) du dessus des toits en un point lorsque l'on mesure ce qu'un
-- bâtiment cache à un œil placé haut (MapMetrics) ; nil hors des toits.
function Envelope.roofTop(roofs: { Roof }, x: number, z: number): number?
	local best = nil
	for _, r in roofs do
		if x <= r.x0 or x >= r.x1 or z <= r.z0 or z >= r.z1 then
			continue
		end
		local u = if r.ridge == "X" then z - r.z0 else x - r.x0
		local pts = r.points
		for i = 1, #pts - 1 do
			local a, b = pts[i], pts[i + 1]
			if u >= a[1] - EPS and u <= b[1] + EPS then
				local t = if b[1] - a[1] > EPS then (u - a[1]) / (b[1] - a[1]) else 0
				local h = r.base + a[2] + (b[2] - a[2]) * t + Envelope.ROOF_THICKNESS
				best = if best then math.max(best, h) else h
				break
			end
		end
	end
	return best
end

-- Cette méthode permet de donner les axes et le point monde d'un toit (u en travers, v le long du faîtage) lorsque l'on
-- place ses blocs.
local function frame(r: Roof)
	local U = if r.ridge == "X" then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)
	local V = if r.ridge == "X" then Vector3.new(1, 0, 0) else Vector3.new(0, 0, 1)
	local origin = Vector3.new(r.x0, r.base, r.z0)
	-- Cette méthode permet de passer des coordonnées du toit (u, v, h au-dessus de base) au monde.
	local function at(u: number, v: number, h: number): Vector3
		return origin + U * u + V * v + Vector3.new(0, h, 0)
	end
	return U, V, at
end

-- Cette méthode permet de produire les pans d'un toit (un bloc incliné par segment du profil, débords compris) et son
-- faîtage lorsque l'on couvre un bâtiment.
local function panelPieces(r: Roof, surface: string, ridgeSurface: string?, out)
	local U, V, at = frame(r)
	local up = Vector3.new(0, 1, 0)
	local t = Envelope.ROOF_THICKNESS
	local pts = r.points
	local v0, v1 = -r.overhang[3], r.length + r.overhang[4]
	for i = 1, #pts - 1 do
		local u1, h1, u2, h2 = pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2]
		local slope = (h2 - h1) / (u2 - u1)
		if i == 1 then
			u1, h1 = u1 - r.overhang[1], h1 - r.overhang[1] * slope
		end
		if i == #pts - 1 then
			u2, h2 = u2 + r.overhang[2], h2 + r.overhang[2] * slope
		end
		local du, dh = u2 - u1, h2 - h1
		local len = math.sqrt(du * du + dh * dh)
		local nu, nh = -dh / len, du / len
		local normal = U * nu + up * nh
		local center = at((u1 + u2) / 2 + nu * t / 2, (v0 + v1) / 2, (h1 + h2) / 2 + nh * t / 2)
		table.insert(
			out,
			newPiece(
				"Roof",
				string.format("%sPanel%d", r.id, i),
				r.room,
				center,
				Vector3.new(v1 - v0, t, len),
				{ V, normal, cross(V, normal) }
			)
		)
		out[#out].surface = surface
	end
	-- Faîtage : sur chaque sommet du profil plus haut que ses deux voisins
	for i = 2, #pts - 1 do
		if pts[i][2] > pts[i - 1][2] and pts[i][2] > pts[i + 1][2] and ridgeSurface then
			local rd = Envelope.RIDGE
			local center = at(pts[i][1], (v0 + v1) / 2, pts[i][2] + t / 2 + rd.height / 4)
			local size = if r.ridge == "X"
				then Vector3.new(v1 - v0, rd.height, rd.width)
				else Vector3.new(rd.width, rd.height, v1 - v0)
			local p = newPiece("Roof", r.id .. "Ridge", r.room, center, size)
			p.surface = ridgeSurface
			table.insert(out, p)
		end
	end
end

-- Cette méthode permet de produire les deux pignons d'un toit (sous chaque segment du profil : un bloc jusqu'au bas du
-- segment et un coin pour sa pente) dans le plan des murs d'about, lorsque l'on ferme les combles.
local function gablePieces(layout, r: Roof, surfaces: { string }, out)
	local U, _, at = frame(r)
	local up = Vector3.new(0, 1, 0)
	local w = layout.WALL
	local pts = r.points
	for e, v in { w / 2, r.length - w / 2 } do
		local surface = surfaces[e]
		for i = 1, #pts - 1 do
			local u1, h1, u2, h2 = pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2]
			local lo, hi = math.min(h1, h2), math.max(h1, h2)
			local name = string.format("%sGable%d_%d", r.id, e, i)
			if lo > EPS then
				local minV = at(u1, v - w / 2, 0)
				local maxV = at(u2, v + w / 2, lo)
				local p = boxPiece(
					"Roof",
					name .. "Wall",
					r.room,
					Vector3.new(math.min(minV.X, maxV.X), minV.Y, math.min(minV.Z, maxV.Z)),
					Vector3.new(math.max(minV.X, maxV.X), maxV.Y, math.max(minV.Z, maxV.Z))
				)
				p.surface = surface
				table.insert(out, p)
			end
			if hi - lo > EPS then
				-- Coin Roblox : face verticale haute vers son +Z local, pente vers -Z ; +Z local tourné vers le haut du segment
				local toward = if h2 > h1 then U else -U
				local x = cross(up, toward)
				local center = at((u1 + u2) / 2, v, (lo + hi) / 2)
				local p =
					newPiece("Roof", name, r.room, center, Vector3.new(w, hi - lo, u2 - u1), { x, up, toward }, "Wedge")
				p.surface = surface
				table.insert(out, p)
			end
		end
	end
	-- Appentis : mur haut au-dessus de la dalle, sur le côté haut du profil
	for k, pt in { pts[1], pts[#pts] } do
		if pt[2] > EPS then
			local u = if k == 1 then w / 2 else r.width - w / 2
			local minV = at(u - w / 2, 0, 0)
			local maxV = at(u + w / 2, r.length, pt[2])
			local p = boxPiece(
				"Roof",
				string.format("%sHighWall", r.id),
				r.room,
				Vector3.new(math.min(minV.X, maxV.X), minV.Y, math.min(minV.Z, maxV.Z)),
				Vector3.new(math.max(minV.X, maxV.X), maxV.Y, math.max(minV.Z, maxV.Z))
			)
			p.surface = surfaces[1]
			table.insert(out, p)
		end
	end
end

-- Cette méthode permet de donner le haut (dessus de dalle) de la plus haute pièce qui couvre un point au sol lorsque
-- l'on cherche où un toit domine une pièce plus basse ; 0 hors des bâtiments.
local function stackTop(layout, geometry, x: number, z: number): number
	local top = 0
	for _, room in layout.rooms do
		if not room.outdoor and x > room.x0 and x < room.x1 and z > room.z0 and z < room.z1 then
			top = math.max(top, geometry.topY(layout, room) + layout.SLAB)
		end
	end
	return top
end

-- Cette méthode permet de produire les rehausses d'un toit (mur de façade entre la dalle d'une pièce plus basse et le
-- bas du toit, sur le pourtour) lorsqu'un toit couvre à la fois des pièces hautes et basses ; rien contre un bâtiment
-- voisin assez haut.
local function infillPieces(layout, geometry, r: Roof, surface: string, out)
	local w = layout.WALL
	local sides = {
		{ "South", "X", r.z0, 1, r.x0, r.x1 },
		{ "North", "X", r.z1, -1, r.x0, r.x1 },
		{ "West", "Z", r.x0, 1, r.z0, r.z1 },
		{ "East", "Z", r.x1, -1, r.z0, r.z1 },
	}
	for _, side in sides do
		local name, along, line, inward, a, b = side[1], side[2], side[3], side[4], side[5], side[6]
		local runs = {}
		local u = a
		while u < b - EPS do
			local nextU = math.min(u + 0.5, b)
			local mid = (u + nextU) / 2
			-- Cette méthode permet de lire la hauteur bâtie juste dedans ou juste dehors du pourtour lorsque l'on longe un côté.
			local function sample(offset: number): number
				if along == "X" then
					return stackTop(layout, geometry, mid, line + offset)
				end
				return stackTop(layout, geometry, line + offset, mid)
			end
			local inside, outside = sample(0.25 * inward), sample(-0.25 * inward)
			-- Rehausse au-dessus de la plus haute des deux pièces (rien sous le mur d'un voisin plus haut)
			local gap = if inside < r.base - EPS
					and outside < r.base - EPS
					and outside < inside + EPS
				then inside
				else nil
			local last = runs[#runs]
			if gap and last and math.abs(last.y - gap) < EPS and math.abs(last.u1 - u) < EPS then
				last.u1 = nextU
			elseif gap then
				table.insert(runs, { u0 = u, u1 = nextU, y = gap })
			end
			u = nextU
		end
		for k, run in runs do
			local t0, t1 = math.min(line, line + inward * w), math.max(line, line + inward * w)
			local minV = if along == "X" then Vector3.new(run.u0, run.y, t0) else Vector3.new(t0, run.y, run.u0)
			local maxV = if along == "X" then Vector3.new(run.u1, r.base, t1) else Vector3.new(t1, r.base, run.u1)
			local p = boxPiece("Roof", string.format("%sInfill%s%d", r.id, name, k), r.room, minV, maxV)
			p.surface = surface
			table.insert(out, p)
		end
	end
end

-- Cette méthode permet de produire une souche de cheminée en brique (corps qui sort du pan, chapeau) ou un lanterneau
-- d'aération sur le faîtage lorsque le toit en porte un.
local function stackPieces(r: Roof, family, out)
	local _, _, at = frame(r)
	local top = 0
	local ridgeU = 0
	for _, pt in r.points do
		if pt[2] > top then
			top, ridgeU = pt[2], pt[1]
		end
	end
	if r.chimney then
		local u, v = math.min(ridgeU + 2.5, r.width - 3), r.length * 0.22
		local bottom = math.max(0, top - 6)
		local c = at(u, v, (bottom + top + 3) / 2)
		local p = newPiece("Roof", r.id .. "Chimney", r.room, c, Vector3.new(2.4, top + 3 - bottom, 2.4))
		p.surface = "Chimney"
		table.insert(out, p)
		local cap = newPiece("Roof", r.id .. "ChimneyCap", r.room, at(u, v, top + 3.2), Vector3.new(3, 0.4, 3))
		cap.surface = "FieldStone"
		table.insert(out, cap)
	end
	if r.cupola then
		local v = r.length / 2
		local body = newPiece("Roof", r.id .. "Cupola", r.room, at(ridgeU, v, top + 1.5), Vector3.new(4, 4, 4))
		body.surface = family and family.facade or "Boards"
		table.insert(out, body)
		local louvre =
			newPiece("Trim", r.id .. "CupolaLouvre", r.room, at(ridgeU, v, top + 2), Vector3.new(4.2, 1.6, 4.2))
		louvre.surface = family and family.corner or "TrimDark"
		table.insert(out, louvre)
		local cap = newPiece("Roof", r.id .. "CupolaCap", r.room, at(ridgeU, v, top + 3.8), Vector3.new(5.2, 0.5, 5.2))
		cap.surface = family and family.roof or "RustTin"
		table.insert(out, cap)
	end
end

-- Cette méthode permet de produire les planches d'angle d'un bâtiment (poteau habillé à chaque coin du toit, du sol au
-- bas du toit) lorsque sa famille en porte ; rien sur un coin partagé avec un toit voisin (milieu d'une façade).
local function cornerPieces(r: Roof, surface: string, roofs: { Roof }, out)
	local c = Envelope.CORNER
	for k, corner in { { r.x0, r.z0, 1, 1 }, { r.x1, r.z0, -1, 1 }, { r.x0, r.z1, 1, -1 }, { r.x1, r.z1, -1, -1 } } do
		local x, z, sx, sz = corner[1], corner[2], corner[3], corner[4]
		local shared = false
		for _, o in roofs do
			if o ~= r and x >= o.x0 - EPS and x <= o.x1 + EPS and z >= o.z0 - EPS and z <= o.z1 + EPS then
				shared = true
			end
		end
		if shared then
			continue
		end
		local xa, xb = x - sx * c.out, x + sx * (c.size - c.out)
		local za, zb = z - sz * c.out, z + sz * (c.size - c.out)
		local p = boxPiece(
			"Trim",
			string.format("%sCorner%d", r.id, k),
			r.room,
			Vector3.new(math.min(xa, xb), 0, math.min(za, zb)),
			Vector3.new(math.max(xa, xb), r.base, math.max(za, zb))
		)
		p.surface = surface
		table.insert(out, p)
	end
end

-- Cette méthode permet de trouver le bâtiment (pièce du rez) qui contient un point au sol lorsque l'on choisit la
-- façade d'un pignon.
local function roomAt(layout, x: number, z: number)
	for _, room in layout.rooms do
		if not room.outdoor and room.level == 0 and x > room.x0 and x < room.x1 and z > room.z0 and z < room.z1 then
			return room
		end
	end
	return nil
end

-- Cette méthode permet de produire les toits de la carte (pans, faîtage, pignons, rehausses, souches, angles) lorsque
-- la carte décrit des toits ; families donne les surfaces de chaque famille de bâtiment.
function Envelope.roofPieces(layout, geometry, roofs: { Roof }, families, out)
	for _, r in roofs do
		local family = families and r.family and families[r.family]
		local roofSurface = family and family.roof or "RustTin"
		local facade = family and family.facade or "Boards"
		panelPieces(r, roofSurface, family and family.ridge, out)
		-- Chaque pignon prend la façade du bâtiment qu'il ferme (atelier en brique, remise en bois sous le même toit)
		local _, _, at = frame(r)
		local ends = {}
		for e, v in { 0.25, r.length - 0.25 } do
			local point = at(r.width / 2, v, 0)
			local room = roomAt(layout, point.X, point.Z)
			local own = room and families and room.family and families[room.family]
			ends[e] = own and own.facade or facade
		end
		gablePieces(layout, r, ends, out)
		infillPieces(layout, geometry, r, facade, out)
		stackPieces(r, family, out)
		if family and family.corner then
			cornerPieces(r, family.corner, roofs, out)
		end
	end
end

-- Cette méthode permet de donner, pour une porte entre une pièce et le dehors, la pièce, le mur (ligne, sens vers le
-- dehors) et l'ouverture lorsque l'on habille les portes du dehors ; nil pour une porte intérieure.
local function exteriorDoor(layout, geometry, byId, door)
	if door.level ~= 0 or door.leaf or #door.rooms < 2 then
		return nil
	end
	local a, b = byId[door.rooms[1]], byId[door.rooms[2]]
	local room = if a
			and not a.outdoor
			and b
			and b.outdoor
		then a
		elseif b and not b.outdoor and a and a.outdoor then b
		else nil
	if not room then
		return nil
	end
	local line = if door.along == "X" then door.z else door.x
	local low = if door.along == "X" then room.z0 else room.x0
	local outward = if math.abs(line - low) < EPS then -1 else 1
	return room, line, outward, geometry.doorOpening(layout, door)
end

-- Cette méthode permet de construire un bloc posé contre un mur (u le long, y vertical, n en travers à partir de la
-- ligne du mur, positif vers le dehors) lorsque l'on habille une porte.
local function wallBox(
	kind: string,
	name: string,
	roomId: string,
	along: string,
	line: number,
	outward: number,
	u0,
	u1,
	y0,
	y1,
	n0,
	n1
)
	local a, b = line + outward * n0, line + outward * n1
	local t0, t1 = math.min(a, b), math.max(a, b)
	if along == "X" then
		return boxPiece(kind, name, roomId, Vector3.new(u0, y0, t0), Vector3.new(u1, y1, t1))
	end
	return boxPiece(kind, name, roomId, Vector3.new(t0, y0, u0), Vector3.new(t1, y1, u1))
end

-- Cette méthode permet de savoir si un tronçon de mur (u0..u1, sur la ligne d'une porte) reste libre d'autres
-- ouvertures et dans la pièce lorsque l'on y range un vantail de porte de grange.
local function wallFree(layout, geometry, room, door, u0: number, u1: number): boolean
	local lo = if door.along == "X" then room.x0 else room.z0
	local hi = if door.along == "X" then room.x1 else room.z1
	if u0 < lo + layout.WALL or u1 > hi - layout.WALL then
		return false
	end
	local line = if door.along == "X" then door.z else door.x
	for _, other in layout.doors do
		local otherLine = if other.along == "X" then other.z else other.x
		if other ~= door and other.along == door.along and math.abs(otherLine - line) < EPS then
			local o = geometry.doorOpening(layout, other)
			if o.u0 < u1 and u0 < o.u1 then
				return false
			end
		end
	end
	return true
end

-- Cette méthode permet de produire l'encadrement des portes du dehors (deux montants, un linteau, en saillie sur la
-- façade, hors de l'ouverture) et, devant les grandes ouvertures des granges, deux vantaux coulissants rangés de part
-- et d'autre sur leur rail (planches en Z) lorsque la famille du bâtiment en porte.
function Envelope.doorPieces(layout, geometry, families, out)
	local byId = geometry.roomsById(layout)
	local F, D = Envelope.FRAME, Envelope.BARN_DOOR
	for _, door in layout.doors do
		local room, line, outward, o = exteriorDoor(layout, geometry, byId, door)
		local family = room and families and room.family and families[room.family]
		if not family or not family.doorFrame then
			continue
		end
		local width = o.u1 - o.u0
		local j = if width >= F.wideFrom then F.wide else F.width
		local along = door.along
		for _, part in
			{
				{ "JambA", o.u0 - j, o.u0, o.y0, o.y1 + j },
				{ "JambB", o.u1, o.u1 + j, o.y0, o.y1 + j },
				{ "Lintel", o.u0 - j, o.u1 + j, o.y1, o.y1 + j },
			}
		do
			local p = wallBox(
				"Trim",
				door.id .. "Frame" .. part[1],
				room.id,
				along,
				line,
				outward,
				part[2],
				part[3],
				part[4],
				part[5],
				-F.into,
				F.out
			)
			p.surface = family.doorFrame
			table.insert(out, p)
		end
		if not family.barnDoors or width < D.minWidth then
			continue
		end
		local n0, n1 = F.out + 0.05, F.out + 0.05 + D.thickness
		local leafW = width / 2
		local top = o.y1 + 0.3
		local placed = 0
		local railFrom, railTo = math.huge, -math.huge
		for k, range in { { o.u0 - leafW, o.u0 }, { o.u1, o.u1 + leafW } } do
			if not wallFree(layout, geometry, room, door, range[1], range[2]) then
				continue
			end
			placed += 1
			railFrom, railTo = math.min(railFrom, range[1]), math.max(railTo, range[2])
			local name = string.format("%sLeaf%d", door.id, k)
			local leaf =
				wallBox("Trim", name, room.id, along, line, outward, range[1], range[2], o.y0 + 0.2, top, n0, n1)
			leaf.surface = family.barnDoors
			table.insert(out, leaf)
			-- Planches en Z : traverse basse, traverse haute, écharpe en diagonale
			local b = D.board
			for _, rail in { { "Low", o.y0 + 0.6 }, { "High", top - 0.6 - b } } do
				local p = wallBox(
					"Trim",
					name .. rail[1],
					room.id,
					along,
					line,
					outward,
					range[1] + 0.1,
					range[2] - 0.1,
					rail[2],
					rail[2] + b,
					n1,
					n1 + 0.12
				)
				p.surface = family.doorFrame
				table.insert(out, p)
			end
			local du, dy = range[2] - range[1] - 0.4, top - o.y0 - 1.4 - 2 * b
			local len = math.sqrt(du * du + dy * dy)
			local U = if along == "X" then Vector3.new(1, 0, 0) else Vector3.new(0, 0, 1)
			local N = if along == "X" then Vector3.new(0, 0, outward) else Vector3.new(outward, 0, 0)
			local dir = (U * du + Vector3.new(0, dy, 0)) / len
			local mid = (range[1] + range[2]) / 2
			local across = line + outward * (n1 + 0.06)
			local center = if along == "X"
				then Vector3.new(mid, (o.y0 + top) / 2, across)
				else Vector3.new(across, (o.y0 + top) / 2, mid)
			local brace =
				newPiece("Trim", name .. "Brace", room.id, center, Vector3.new(len, b, 0.12), { dir, cross(N, dir), N })
			brace.surface = family.doorFrame
			table.insert(out, brace)
		end
		if placed > 0 then
			local p = wallBox(
				"Trim",
				door.id .. "Rail",
				room.id,
				along,
				line,
				outward,
				math.min(railFrom, o.u0),
				math.max(railTo, o.u1),
				top,
				top + 0.35,
				F.out,
				n1 + 0.1
			)
			p.surface = "IronDark"
			table.insert(out, p)
		end
	end
end

-- Cette méthode permet de doubler la clôture du domaine d'une barrière en bois (poteaux réguliers, deux lisses) posée
-- côté intérieur, sans collision, lorsque la carte en décrit une (fence : surface, écart, recul, hauteurs).
function Envelope.fencePieces(layout, fence, pieces, out)
	if not fence then
		return
	end
	-- Poteaux déjà posés (par position) : deux tronçons de clôture qui se rejoignent partagent leur poteau d'about
	local posts: { [string]: boolean } = {}
	local byId = {}
	for _, room in layout.rooms do
		byId[room.id] = room
	end
	local post = 0.5
	for _, p in pieces do
		if p.kind ~= "Fence" or not p.room then
			continue
		end
		local room = byId[p.room]
		local alongX = p.size.X >= p.size.Z
		local length = if alongX then p.size.X else p.size.Z
		if length < 2 then
			continue
		end
		-- Côté intérieur : vers le centre de la zone
		local cx, cz = (room.x0 + room.x1) / 2, (room.z0 + room.z1) / 2
		local inward = if alongX then (if cz > p.center.Z then 1 else -1) else (if cx > p.center.X then 1 else -1)
		local face = (if alongX then p.center.Z + inward * p.size.Z / 2 else p.center.X + inward * p.size.X / 2)
		local mid = face + inward * (fence.inset + post / 2)
		local a = if alongX then p.center.X - length / 2 else p.center.Z - length / 2
		-- Cette méthode permet d'ajouter un bloc de la barrière (u le long de la clôture, y, épaisseur en travers).
		local function add(name: string, u0: number, u1: number, y0: number, y1: number, thick: number)
			local minV = if alongX then Vector3.new(u0, y0, mid - thick / 2) else Vector3.new(mid - thick / 2, y0, u0)
			local maxV = if alongX then Vector3.new(u1, y1, mid + thick / 2) else Vector3.new(mid + thick / 2, y1, u1)
			local piece = boxPiece("Trim", p.name .. name, p.room, minV, maxV)
			piece.surface = fence.surface
			table.insert(out, piece)
		end
		local count = math.max(1, math.floor(length / fence.spacing))
		for k = 0, count do
			local u = a + post / 2 + (length - post) * k / count
			local x, z = if alongX then u else mid, if alongX then mid else u
			local key = string.format("%d,%d", math.floor(x + 0.5), math.floor(z + 0.5))
			if not posts[key] then
				posts[key] = true
				add("Post" .. k, u - post / 2, u + post / 2, 0, fence.height, post)
			end
		end
		for i, y in fence.rails do
			add("Rail" .. i, a, a + length, y - 0.15, y + 0.15, 0.2)
		end
	end
end

return Envelope
