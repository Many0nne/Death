-- Géométrie pure de la carte : transforme une description (Shared.FarmLayout ; la maison v1 sert de fixture aux tests,
-- tests/fixtures/HouseLayout.luau) en blocs placés (centre, taille, tags, attributs) que Server.HouseBuilder n'a plus
-- qu'à instancier, et vérifie la cohérence de la description.
local Envelope = require(script.Parent.Envelope)
local HouseStyle = require(script.Parent.HouseStyle)
local MapTags = require(script.Parent.MapTags)

local Attr = MapTags.Attributes
local EPS = 1e-6

export type Piece = {
	kind: string,
	name: string,
	room: string?,
	group: string?,
	center: Vector3,
	size: Vector3,
	tags: { string },
	attributes: { [string]: any },
	light: { range: number, brightness: number }?,
	-- Habillage (HouseStyle.surfaces) ; sans surface, Server.HouseBuilder garde le gris du prototype
	surface: string?,
	-- Volume d'un meuble habillé : invisible, sans collision, porte les tags ; ses blocs visibles sont dans son groupe
	hitbox: boolean?,
	-- Petit objet d'un meuble (#38) : visible, sans collision ni ombre, transparent aux rayons
	small: boolean?,
	-- Forme Roblox (« Ball », « Cylinder » ou « Wedge » : coin, face verticale haute vers son +Z) ; sinon un bloc
	shape: string?,
	-- Variation de teinte de l'habillage (multiplie la couleur de la surface) : bosquets et pierres moins uniformes
	shade: number?,
	-- Volume d'un meuble habillé par la ferme (dress) : invisible mais plein (collisions et rayons comme en blocs gris),
	-- ses blocs visibles (type « Dressing ») ne gênent rien
	collider: boolean?,
	-- Bloc tourné : axes X, Y, Z du bloc dans le monde (CFrame.fromMatrix) ; size est alors sa taille dans ses axes
	basis: { Vector3 }?,
	-- Teinte grise du prototype à utiliser à la place de celle de son type (Server.HouseBuilder, COLORS) : tronc, terre
	-- battue, champ, planches
	tint: string?,
}

export type Rect = { u0: number, u1: number, y0: number, y1: number }

local HouseGeometry = {}

-- Réglages des lampes : portée et intensité des PointLight par type de lampe. height = hauteur du centre au-dessus du
-- sol (sinon sous le plafond) ; pole = largeur du poteau posé sous la lampe (lampadaire). Dehors, seules les lampes à
-- hauteur fixe sont permises (pas de plafond).
HouseGeometry.LAMP_STYLES = {
	Ceiling = { size = Vector3.new(2, 0.4, 2), range = 18, brightness = 1.2 },
	Chandelier = { size = Vector3.new(3, 1.5, 3), height = 8.5, range = 22, brightness = 1.5 },
	-- Applique (porche, façade) : au-dessus d'une porte, à un demi-mur de la façade (bord du volume de la zone)
	Wall = { size = Vector3.new(1.2, 1.2, 1.2), height = 8.5, range = 16, brightness = 1.3 },
	-- Lampadaire (rue, jardin) : tête sur un poteau
	Post = { size = Vector3.new(1.6, 1.2, 1.6), height = 9.5, range = 24, brightness = 1.5, pole = 0.6 },
	-- Lampe suspendue (grange) : pend à hauteur fixe sous un plafond haut, portée large
	Hanging = { size = Vector3.new(1.4, 1.4, 1.4), height = 9, range = 26, brightness = 1.6 },
}

-- Arbre en blocs (bois, verger, forêt hors carte) : tronc plein, houppier sans collision au-dessus ; un arbre de la
-- carte peut porter une échelle (scale) qui grandit tout l'arbre
HouseGeometry.TREE = { trunk = 2, height = 16, crown = 9, crownHeight = 8 }
-- Arbre mort géant (repère local) : tronc épais, deux branches nues
HouseGeometry.DEAD_TREE = { trunk = 4, height = 30, branch = 14, branchWidth = 1.6 }
-- Maïs : rangs hauts (plus haut que les yeux d'un personnage, ~5 studs), sans collision ; tronçons séparés par un
-- jour pour qu'un rang ne fasse pas un mur continu, décalés d'un rang à l'autre (aucun couloir de vue à travers les
-- rangs)
HouseGeometry.CORN = { height = 8, row = 1.2, spacing = 3.5, segment = 9, gap = 1.5, stagger = 4.1 }
-- Enfoncement des rochers et des buissons dans le sol (pas de bord en l'air sur une pente)
HouseGeometry.SINK = 0.5
-- Part du diamètre d'un buisson enfoncée dans le sol (une boule de 8 studs dépasse de 6,4 : plus haut que les yeux)
HouseGeometry.BUSH_SINK = 0.2
-- Feu posé au sommet du silo (repère de nuit) : côté du bloc lumineux, portée et intensité de sa lumière
HouseGeometry.BEACON = { size = 1.6, range = 30, brightness = 2 }
-- Silo (repère haut) : cylindre plein coiffé d'un dôme ; moulin à vent : tour en trois tronçons, toit, quatre ailes
HouseGeometry.WINDMILL = { tower = { { 6, 14 }, { 5, 12 }, { 4, 10 } }, cap = { 9, 5, 9 }, blade = { 30, 2.5, 0.6 } }
-- Grand élément extérieur (meuble, rocher) plus haut que FENCE_HEIGHT - JUMP_REACH : assez loin d'une clôture et d'un
-- bâtiment pour qu'aucun saut depuis son sommet n'y arrive (saut en course ≈ 13 studs à l'horizontale)
HouseGeometry.TALL_CLEARANCE = 16
-- Sommet du véhicule de fuite (caisse de la camionnette), marche possible vers un grand meuble voisin
HouseGeometry.CAR_TOP = 7.5
-- Barrière invisible posée sur l'eau : plus haute que tout ce qu'on peut escalader
HouseGeometry.BARRIER_HEIGHT = 60
-- Forêt hors de la carte : espacement des arbres et décalage d'un rang sur l'autre
HouseGeometry.FOREST_SPACING = 12
-- Teintes grises que la description peut imposer (tint d'un meuble ou d'un décor, ground d'une zone) : Server.HouseBuilder
-- a une couleur pour chacune
HouseGeometry.TINTS = { "Dirt", "Field", "Path", "Planks", "Stone", "Wood" }

-- Hauteur qu'un personnage atteint en sautant depuis un meuble (saut Roblox ≈ 7,2 studs, plus une marge) : dehors, un
-- meuble ne doit pas servir de marchepied par-dessus la clôture ou sur un toit.
HouseGeometry.JUMP_REACH = 7.5

-- Cette méthode permet de donner la hauteur du sol d'un niveau lorsque l'on place une pièce, une porte ou un meuble.
function HouseGeometry.floorY(layout, level: number): number
	return level * layout.LEVEL_HEIGHT
end

-- Cette méthode permet de donner la hauteur du relief (buttes, layout.hills) en un point du terrain lorsque l'on pose
-- un élément naturel, construit le Terrain ou mesure une ligne de vue : profil en cloche (cosinus), pente nulle au
-- sommet et au pied, la plus haute des buttes qui se recouvrent ; 0 hors des buttes.
function HouseGeometry.groundHeight(layout, x: number, z: number): number
	local h = 0
	for _, hill in layout.hills or {} do
		local dx, dz = x - hill.x, z - hill.z
		local d = math.sqrt(dx * dx + dz * dz)
		if d < hill.radius then
			h = math.max(h, hill.height * (0.5 + 0.5 * math.cos(math.pi * d / hill.radius)))
		end
	end
	return h
end

-- Cette méthode permet de donner la plus forte pente d'une butte (degrés) lorsque l'on vérifie qu'elle se gravit à pied.
function HouseGeometry.hillSlope(hill): number
	return math.deg(math.atan(hill.height * math.pi / (2 * hill.radius)))
end

-- Cette méthode permet de donner la hauteur du plafond (dessous de la dalle) d'une pièce lorsqu'elle couvre un ou
-- plusieurs niveaux.
function HouseGeometry.topY(layout, room): number
	return HouseGeometry.floorY(layout, room.level) + (room.levels or 1) * layout.LEVEL_HEIGHT - layout.SLAB
end

-- Cette méthode permet de savoir si une pièce occupe un niveau lorsqu'elle peut traverser plusieurs étages.
function HouseGeometry.spansLevel(room, level: number): boolean
	return level >= room.level and level < room.level + (room.levels or 1)
end

-- Cette méthode permet de retrouver les pièces par identifiant lorsque portes, lampes et meubles les référencent.
function HouseGeometry.roomsById(layout): { [string]: any }
	local byId = {}
	for _, room in layout.rooms do
		byId[room.id] = room
	end
	return byId
end

-- Cette méthode permet de savoir si une zone extérieure est close par une clôture d'un côté lorsque l'on construit
-- ses limites ou que l'on cherche ses passages vers les zones voisines.
local function fenced(room, side: string): boolean
	return room.outdoor == true and room.fence ~= nil and table.find(room.fence, side) ~= nil
end

-- Cette méthode permet de savoir si un côté d'une pièce longe une pièce de la maison lorsque l'on retire l'épaisseur
-- de son mur du volume d'une zone extérieure (la lumière du dehors s'arrête au milieu du seuil).
local function touchesIndoor(layout, room, side: string): boolean
	for _, other in layout.rooms do
		if other.outdoor or not (other.level <= room.level and room.level < other.level + (other.levels or 1)) then
			continue
		end
		local alongX = side == "South" or side == "North"
		local line = if side == "South"
			then room.z0
			elseif side == "North" then room.z1
			elseif side == "West" then room.x0
			else room.x1
		local facing = if side == "South"
			then other.z1
			elseif side == "North" then other.z0
			elseif side == "West" then other.x1
			else other.x0
		local a0, a1 = if alongX then room.x0 else room.z0, if alongX then room.x1 else room.z1
		local b0, b1 = if alongX then other.x0 else other.z0, if alongX then other.x1 else other.z1
		if math.abs(line - facing) < EPS and a0 < b1 - EPS and b0 < a1 - EPS then
			return true
		end
	end
	return false
end

-- Cette méthode permet de donner le rectangle intérieur (entre les murs) d'une pièce lorsque l'on y pose un objet ;
-- une zone extérieure ne perd une épaisseur de mur que du côté de ses clôtures et de la maison.
function HouseGeometry.interior(layout, room)
	-- Cette méthode permet de donner le retrait d'un côté lorsqu'il porte un mur ou une clôture.
	local function inset(side: string): number
		local walled = not room.outdoor or fenced(room, side) or touchesIndoor(layout, room, side)
		return if walled then layout.WALL else 0
	end
	return {
		x0 = room.x0 + inset("West"),
		x1 = room.x1 - inset("East"),
		z0 = room.z0 + inset("South"),
		z1 = room.z1 - inset("North"),
	}
end

-- Cette méthode permet de donner les finitions d'une pièce (sol, murs, plafond, marches, façade, soubassement)
-- lorsque l'on l'habille : famille de bâtiment ou sol de zone de la carte (layout.style), sinon HouseStyle par pièce.
local function finishOf(layout, room)
	local style = layout.style
	if style then
		if room.outdoor then
			local ground = style.grounds[room.ground or "Meadow"] or style.grounds.Meadow
			return { floor = ground, wall = ground, ceiling = ground, step = ground, facade = ground }
		end
		local family = room.family and style.families[room.family]
		if family then
			return {
				floor = family.floor,
				wall = family.wall,
				ceiling = family.ceiling,
				step = family.step or family.floor,
				facade = family.facade,
				plinth = family.plinth,
				family = family,
			}
		end
	end
	return HouseStyle.finish(room.id)
end
HouseGeometry.finish = finishOf

-- Cette méthode permet de créer un bloc à partir de ses coins lorsque la géométrie raisonne en intervalles.
local function piece(kind: string, name: string, room, minV: Vector3, maxV: Vector3): Piece
	return {
		kind = kind,
		name = name,
		room = room and room.id,
		center = (minV + maxV) / 2,
		size = maxV - minV,
		tags = {},
		attributes = room and { [Attr.RoomId] = room.id } or {},
	}
end

-- Cette méthode permet de lister les quatre murs d'une pièce lorsque l'on y perce les portes ; les murs sud et nord
-- courent sur toute la longueur, ceux d'ouest et d'est s'arrêtent aux angles pour ne pas se chevaucher.
function HouseGeometry.walls(layout, room)
	local w = layout.WALL
	return {
		{ side = "South", along = "X", line = room.z0, inner = room.z0 + w, u0 = room.x0, u1 = room.x1 },
		{ side = "North", along = "X", line = room.z1, inner = room.z1 - w, u0 = room.x0, u1 = room.x1 },
		{ side = "West", along = "Z", line = room.x0, inner = room.x0 + w, u0 = room.z0 + w, u1 = room.z1 - w },
		{ side = "East", along = "Z", line = room.x1, inner = room.x1 - w, u0 = room.z0 + w, u1 = room.z1 - w },
	}
end

-- Cette méthode permet de lister les murs réellement posés (quatre murs d'une pièce, clôtures d'une zone extérieure)
-- lorsque l'on construit la maison ou cherche ce qui fait face à une porte ; une clôture va d'un coin à l'autre.
function HouseGeometry.builtWalls(layout, room)
	local walls = HouseGeometry.walls(layout, room)
	if not room.outdoor then
		return walls
	end
	local w = layout.WALL
	local built = {}
	for _, wall in walls do
		if fenced(room, wall.side) then
			if wall.along == "Z" then
				wall.u0 = room.z0 + (if fenced(room, "South") then w else 0)
				wall.u1 = room.z1 - (if fenced(room, "North") then w else 0)
			end
			table.insert(built, wall)
		end
	end
	return built
end

-- Cette méthode permet de donner la hauteur des murs posés par une pièce lorsque l'on les découpe autour des portes :
-- jusqu'au plafond dans la maison, hauteur de clôture dehors.
local function wallTop(layout, room): number
	if room.outdoor then
		return HouseGeometry.floorY(layout, room.level) + layout.FENCE_HEIGHT
	end
	return HouseGeometry.topY(layout, room)
end

export type Link = { a: string, b: string, length: number, along: string, line: number, u0: number, u1: number }

-- Cette méthode permet de lister les passages libres entre zones extérieures voisines lorsque l'on parcourt la carte :
-- deux zones qui partagent un bord d'au moins une largeur de porte, sans clôture de part ni d'autre, sont reliées.
function HouseGeometry.outdoorLinks(layout): { Link }
	local links = {}
	local outdoor = {}
	for _, room in layout.rooms do
		if room.outdoor then
			table.insert(outdoor, room)
		end
	end
	for i, a in outdoor do
		for j = i + 1, #outdoor do
			local b = outdoor[j]
			if a.level ~= b.level then
				continue
			end
			-- Bord commun : côté de a, côté de b, ligne du bord et segment partagé (u le long du bord)
			local sideA, sideB, along, line, u0, u1 = nil, nil, "X", 0, 0, 0
			if math.abs(a.x1 - b.x0) < EPS or math.abs(b.x1 - a.x0) < EPS then
				sideA = if math.abs(a.x1 - b.x0) < EPS then "East" else "West"
				sideB = if sideA == "East" then "West" else "East"
				along, line = "Z", if sideA == "East" then a.x1 else a.x0
				u0, u1 = math.max(a.z0, b.z0), math.min(a.z1, b.z1)
			elseif math.abs(a.z1 - b.z0) < EPS or math.abs(b.z1 - a.z0) < EPS then
				sideA = if math.abs(a.z1 - b.z0) < EPS then "North" else "South"
				sideB = if sideA == "North" then "South" else "North"
				along, line = "X", if sideA == "North" then a.z1 else a.z0
				u0, u1 = math.max(a.x0, b.x0), math.min(a.x1, b.x1)
			end
			local length = u1 - u0
			if
				sideA
				and length >= layout.DOOR_WIDTH - EPS
				and not fenced(a, sideA)
				and not fenced(b, sideB :: string)
			then
				table.insert(
					links,
					{ a = a.id, b = b.id, length = length, along = along, line = line, u0 = u0, u1 = u1 }
				)
			end
		end
	end
	return links
end

-- Cette méthode permet de donner l'ouverture d'une porte dans le repère d'un mur (u le long du mur, y vertical)
-- lorsque la porte est percée dans ce mur.
function HouseGeometry.doorOpening(layout, door): Rect
	local half = (door.width or layout.DOOR_WIDTH) / 2
	local u = if door.along == "X" then door.x else door.z
	local y0 = HouseGeometry.floorY(layout, door.level)
	return { u0 = u - half, u1 = u + half, y0 = y0, y1 = y0 + (door.height or layout.DOOR_HEIGHT) }
end

-- Cette méthode permet de savoir si une porte est percée dans un mur donné lorsque l'on découpe les murs d'une pièce.
local function doorOnWall(door, wall): boolean
	local line = if door.along == "X" then door.z else door.x
	return door.along == wall.along and math.abs(line - wall.line) < EPS
end

-- Cette méthode permet de découper un mur en colonnes pleines autour de ses portes lorsqu'elles le percent ; deux
-- ouvertures qui se chevauchent le long du mur (même superposées sur deux niveaux) sont signalées comme erreur.
function HouseGeometry.splitWall(
	u0: number,
	u1: number,
	y0: number,
	y1: number,
	openings: { Rect }
): ({ Rect }, string?)
	local sorted = table.clone(openings)
	table.sort(sorted, function(a, b)
		return a.u0 < b.u0
	end)
	local rects: { Rect } = {}
	local cursor = u0
	local problem = nil
	for _, o in sorted do
		if o.u0 < cursor - EPS then
			problem = string.format("ouvertures qui se chevauchent vers u = %.2f", o.u0)
		end
		if o.u0 > cursor + EPS then
			table.insert(rects, { u0 = cursor, u1 = o.u0, y0 = y0, y1 = y1 })
		end
		if o.y0 > y0 + EPS then
			table.insert(rects, { u0 = o.u0, u1 = o.u1, y0 = y0, y1 = o.y0 })
		end
		if o.y1 < y1 - EPS then
			table.insert(rects, { u0 = o.u0, u1 = o.u1, y0 = o.y1, y1 = y1 })
		end
		cursor = math.max(cursor, o.u1)
	end
	if cursor < u1 - EPS then
		table.insert(rects, { u0 = cursor, u1 = u1, y0 = y0, y1 = y1 })
	end
	return rects, problem
end

-- Cette méthode permet de construire un bloc dans l'épaisseur d'un mur lorsque l'on connaît son rectangle (u, y).
local function wallPiece(kind: string, name: string, room, wall, r: Rect): Piece
	local a, b = math.min(wall.line, wall.inner), math.max(wall.line, wall.inner)
	if wall.along == "X" then
		return piece(kind, name, room, Vector3.new(r.u0, r.y0, a), Vector3.new(r.u1, r.y1, b))
	end
	return piece(kind, name, room, Vector3.new(a, r.y0, r.u0), Vector3.new(b, r.y1, r.u1))
end

-- Cette méthode permet de calculer les couloirs des deux volées d'une cage d'escalier lorsque la cage s'ouvre au sud :
-- volée basse à l'ouest (porte du bas), volée haute à l'est (porte du haut), en x monde.
function HouseGeometry.stairLanes(layout, room)
	local inner = HouseGeometry.interior(layout, room)
	local laneWidth = (inner.x1 - inner.x0 - layout.LANE_GAP) / 2
	local flightRise = layout.LEVEL_HEIGHT / 2
	local steps = math.floor(flightRise / layout.STEP_RISE + 0.5) - 1
	local flight = steps * layout.STEP_DEPTH
	local depth = inner.z1 - inner.z0
	return {
		low = { inner.x0, inner.x0 + laneWidth },
		high = { inner.x1 - laneWidth, inner.x1 },
		steps = steps,
		flightRise = flightRise,
		flight = flight,
		depth = depth,
		-- profondeur libre devant la volée basse, égale à celle du palier haut
		entry = depth - flight - layout.HALF_LANDING,
	}
end

-- Cette méthode permet de produire les marches, paliers et la cloison d'un escalier tournant lorsque la pièce est une
-- cage d'escalier ; tous les blocs partent du sol de la cage (aucun recoin où se coincer sous les marches).
local function stairPieces(layout, room, out: { Piece })
	local lanes = HouseGeometry.stairLanes(layout, room)
	local inner = HouseGeometry.interior(layout, room)
	local base = HouseGeometry.floorY(layout, room.level)
	local d, rise = layout.STEP_DEPTH, layout.STEP_RISE
	local z0 = inner.z0 + lanes.entry
	local finish = finishOf(layout, room)
	-- Cette méthode permet d'ajouter un bloc plein posé sur le sol de la cage lorsque l'on empile marches et paliers.
	local function add(kind, name, x0, x1, za, zb, height)
		local p = piece(kind, room.id .. name, room, Vector3.new(x0, base, za), Vector3.new(x1, base + height, zb))
		p.surface = if kind == "Partition" then finish.wall else finish.step
		table.insert(out, p)
	end
	for k = 1, lanes.steps do
		add("Step", "StepLow" .. k, lanes.low[1], lanes.low[2], z0 + (k - 1) * d, z0 + k * d, k * rise)
	end
	add("Landing", "HalfLanding", inner.x0, inner.x1, z0 + lanes.flight, inner.z1, lanes.flightRise)
	for j = 1, lanes.steps do
		local zb = z0 + (lanes.steps - j + 1) * d
		add("Step", "StepHigh" .. j, lanes.high[1], lanes.high[2], zb - d, zb, lanes.flightRise + j * rise)
	end
	add("Landing", "TopLanding", lanes.high[1], lanes.high[2], inner.z0, z0, layout.LEVEL_HEIGHT)
	add(
		"Partition",
		"Partition",
		lanes.low[2],
		lanes.high[1],
		inner.z0,
		z0 + lanes.flight,
		layout.LEVEL_HEIGHT + layout.RAILING
	)
end

-- Cette méthode permet de construire un bloc dans une tranche de l'épaisseur d'un mur (t0..t1 en travers du mur)
-- lorsque l'on sépare le revêtement intérieur de la façade.
local function wallSlice(kind: string, name: string, room, wall, r: Rect, t0: number, t1: number): Piece
	local a, b = math.min(t0, t1), math.max(t0, t1)
	if wall.along == "X" then
		return piece(kind, name, room, Vector3.new(r.u0, r.y0, a), Vector3.new(r.u1, r.y1, b))
	end
	return piece(kind, name, room, Vector3.new(a, r.y0, r.u0), Vector3.new(b, r.y1, r.u1))
end

-- Épaisseur du revêtement intérieur d'un mur de façade (le reste du mur porte la façade) et du revêtement de sol posé
-- sur une dalle
local SKIN = 0.1
local FLOOR_SKIN = 0.2

-- Cette méthode permet de savoir si le dehors d'un mur, à un point donné et à un niveau donné, est hors de la maison
-- lorsque l'on choisit entre revêtement intérieur et façade ; la cave n'a pas de façade (murs dans la terre).
local function facesOutside(layout, room, wall, u: number, level: number): boolean
	if level < 0 then
		return false
	end
	local outward = if wall.side == "South" or wall.side == "West" then -0.25 else 0.25
	local x = if wall.along == "X" then u else wall.line + outward
	local z = if wall.along == "X" then wall.line + outward else u
	for _, other in layout.rooms do
		if
			other ~= room
			and not other.outdoor
			and HouseGeometry.spansLevel(other, level)
			and x > other.x0
			and x < other.x1
			and z > other.z0
			and z < other.z1
		then
			return false
		end
	end
	return true
end

export type WallSegment = { u0: number, u1: number, y0: number, y1: number, level: number, outside: boolean }

-- Cette méthode permet de découper un pan de mur par niveau (cages d'escalier) puis par tronçon donnant dehors ou sur
-- une autre pièce lorsque l'on habille le mur (façade dehors, revêtement de la pièce dedans).
function HouseGeometry.wallSegments(layout, room, wall, r: Rect): { WallSegment }
	local segments = {}
	for level = room.level, room.level + (room.levels or 1) - 1 do
		local y0 = math.max(r.y0, HouseGeometry.floorY(layout, level))
		local y1 = math.min(r.y1, HouseGeometry.floorY(layout, level + 1))
		if level == room.level + (room.levels or 1) - 1 then
			y1 = r.y1
		end
		if y1 - y0 < EPS then
			continue
		end
		local start, current = r.u0, nil
		local u = r.u0
		while u < r.u1 - EPS do
			local nextU = math.min(u + 0.5, r.u1)
			local outside = facesOutside(layout, room, wall, (u + nextU) / 2, level)
			if current == nil then
				current = outside
			elseif outside ~= current then
				table.insert(segments, { u0 = start, u1 = u, y0 = y0, y1 = y1, level = level, outside = current })
				start, current = u, outside
			end
			u = nextU
		end
		table.insert(segments, { u0 = start, u1 = r.u1, y0 = y0, y1 = y1, level = level, outside = current == true })
	end
	return segments
end

-- Cette méthode permet de produire sol, plafond, murs percés, volume de pièce et escalier d'une pièce lorsque l'on
-- construit la maison ; une zone extérieure n'a ni plafond ni murs, seulement son terrain et ses clôtures. Les pans
-- de façade sont notés dans facades pour y poser les fenêtres.
local function roomPieces(layout, room, out: { Piece }, problems: { string }, facades: { any })
	local base = HouseGeometry.floorY(layout, room.level)
	local top = HouseGeometry.topY(layout, room)
	local finish = finishOf(layout, room)
	local floorBottom = base - layout.SLAB
	if not room.outdoor and room.level >= 0 then
		-- Dalle sur une pièce : son dessous sert de plafond à la pièce d'en dessous (béton au-dessus de la cave)
		floorBottom = base - FLOOR_SKIN
		local under = piece(
			"Floor",
			room.id .. "FloorUnder",
			room,
			Vector3.new(room.x0, base - layout.SLAB, room.z0),
			Vector3.new(room.x1, floorBottom, room.z1)
		)
		under.surface = if finish.family then finish.ceiling elseif room.level > 0 then "CeilingWhite" else "Concrete"
		table.insert(out, under)
	end
	local floor = piece(
		if room.outdoor then "Ground" else "Floor",
		room.id .. "Floor",
		room,
		Vector3.new(room.x0, floorBottom, room.z0),
		Vector3.new(room.x1, base, room.z1)
	)
	floor.surface = finish.floor
	floor.tint = room.ground
	table.insert(out, floor)
	if room.roof then
		local ceiling = piece(
			"Ceiling",
			room.id .. "Ceiling",
			room,
			Vector3.new(room.x0, top, room.z0),
			Vector3.new(room.x1, top + layout.SLAB, room.z1)
		)
		ceiling.surface = finish.ceiling
		table.insert(out, ceiling)
	end
	local wallKind = if room.outdoor then "Fence" else "Wall"
	for _, wall in HouseGeometry.builtWalls(layout, room) do
		local openings = {}
		for _, door in layout.doors do
			if table.find(door.rooms, room.id) and doorOnWall(door, wall) then
				local opening = HouseGeometry.doorOpening(layout, door)
				table.insert(openings, opening)
				if door.leaf then
					local leaf = wallPiece("DoorLeaf", door.id, room, wall, opening)
					table.insert(leaf.tags, door.leaf)
					leaf.attributes[Attr.DoorId] = door.id
					leaf.surface = HouseStyle.doorLeaves[door.leaf]
					table.insert(out, leaf)
				end
			end
		end
		local rects, problem = HouseGeometry.splitWall(wall.u0, wall.u1, base, wallTop(layout, room), openings)
		if problem then
			table.insert(problems, string.format("%s, mur %s : %s", room.id, wall.side, problem))
		end
		for i, r in rects do
			local name = string.format("%s%s%s%d", room.id, wallKind, wall.side, i)
			if room.outdoor then
				local fence = wallPiece(wallKind, name, room, wall, r)
				fence.surface = if layout.style then layout.style.kinds.Fence else HouseStyle.blocks.Fence
				table.insert(out, fence)
				continue
			end
			for j, seg in HouseGeometry.wallSegments(layout, room, wall, r) do
				local segName = if j == 1 then name else name .. "_" .. j
				if not seg.outside then
					local w = wallPiece(wallKind, segName, room, wall, seg)
					w.surface = finish.wall
					table.insert(out, w)
					continue
				end
				-- Façade : revêtement de la pièce côté intérieur, façade sur le reste de l'épaisseur
				local inward = if wall.inner > wall.line then 1 else -1
				local skin = wallSlice(wallKind, segName, room, wall, seg, wall.inner, wall.inner - inward * SKIN)
				skin.surface = finish.wall
				table.insert(out, skin)
				-- Soubassement de la famille (pierre, béton) : bas de la façade du rez, dans la même épaisseur (aucune saillie)
				local plinthTop = if finish.plinth and seg.level == 0
					then math.clamp(HouseGeometry.floorY(layout, 0) + finish.plinth.height, seg.y0, seg.y1)
					else seg.y0
				if plinthTop > seg.y0 + EPS then
					local low = { u0 = seg.u0, u1 = seg.u1, y0 = seg.y0, y1 = plinthTop }
					local plinth =
						wallSlice(wallKind, segName .. "Plinth", room, wall, low, wall.inner - inward * SKIN, wall.line)
					plinth.surface = finish.plinth.surface
					table.insert(out, plinth)
				end
				if seg.y1 > plinthTop + EPS then
					local high = { u0 = seg.u0, u1 = seg.u1, y0 = plinthTop, y1 = seg.y1 }
					local facade = wallSlice(
						wallKind,
						segName .. "Facade",
						room,
						wall,
						high,
						wall.inner - inward * SKIN,
						wall.line
					)
					facade.surface = finish.facade
					table.insert(out, facade)
				end
				table.insert(facades, { room = room, wall = wall, segment = seg, name = segName })
			end
		end
	end
	local inner = HouseGeometry.interior(layout, room)
	local zone =
		piece("Zone", room.id, room, Vector3.new(inner.x0, base, inner.z0), Vector3.new(inner.x1, top, inner.z1))
	table.insert(zone.tags, MapTags.Room)
	zone.attributes[Attr.RoomName] = room.name
	zone.attributes[Attr.WingId] = room.wing
	zone.attributes[Attr.Level] = room.level
	zone.attributes[Attr.Dark] = not room.lit
	zone.attributes[Attr.Outdoor] = room.outdoor == true
	table.insert(out, zone)
	if room.stairs then
		stairPieces(layout, room, out)
	end
end

-- Cette méthode permet de produire une lampe (bloc néon et sa lumière) lorsque la pièce est éclairée ; le lustre est en
-- plus un candidat de piège.
local function lampPiece(layout, room, lamp): Piece
	local style = HouseGeometry.LAMP_STYLES[lamp.kind or "Ceiling"]
	local base = HouseGeometry.floorY(layout, room.level)
	local centerY = if style.height then base + style.height else HouseGeometry.topY(layout, room) - style.size.Y / 2
	local center = Vector3.new(lamp.x, centerY, lamp.z)
	local p = piece("Lamp", lamp.id, room, center - style.size / 2, center + style.size / 2)
	p.light = { range = style.range, brightness = style.brightness }
	p.tags = { MapTags.Lamp, MapTags.wingLamps(room.wing), MapTags.roomLamps(room.id) }
	p.attributes[Attr.LampId] = lamp.id
	p.attributes[Attr.WingId] = room.wing
	if lamp.kind == "Chandelier" then
		table.insert(p.tags, MapTags.TrapCandidate)
		table.insert(p.tags, MapTags.trapKind(MapTags.TrapKinds.Chandelier))
		p.attributes[Attr.TrapKind] = MapTags.TrapKinds.Chandelier
	end
	return p
end

-- Cette méthode permet de produire un ancrage invisible posé au sol (ou sur un meuble) lorsque la suite du jeu doit
-- retrouver un emplacement par son tag.
local function anchorPiece(id: string, room, x: number, y: number, z: number, size: Vector3, tags: { string }): Piece
	local minV = Vector3.new(x - size.X / 2, y, z - size.Z / 2)
	local p = piece("Anchor", id, room, minV, minV + size)
	p.tags = tags
	p.attributes[Attr.AnchorId] = id
	return p
end

local ANCHOR_SIZE = Vector3.new(2, 0.2, 2)
local WET_FLOOR_SIZE = Vector3.new(4, 0.2, 4)

HouseGeometry.FACINGS = { "North", "South", "East", "West" }

-- Cette méthode permet de donner l'orientation d'un meuble ou d'une applique (son avant) lorsque l'on tourne ses blocs :
-- celle de la description, sinon dos au mur le plus proche (à égalité : sud, nord, ouest, est).
function HouseGeometry.propFacing(layout, room, x: number, z: number, sx: number, sz: number, facing: string?): string
	if facing then
		return facing
	end
	local inner = HouseGeometry.interior(layout, room)
	local best, bestDistance = "North", math.huge
	for _, c in
		{
			{ "North", z - sz / 2 - inner.z0 },
			{ "South", inner.z1 - (z + sz / 2) },
			{ "East", x - sx / 2 - inner.x0 },
			{ "West", inner.x1 - (x + sx / 2) },
		}
	do
		if c[2] < bestDistance - EPS then
			best, bestDistance = c[1], c[2]
		end
	end
	return best
end

-- Cette méthode permet de placer dans le monde un bloc décrit dans le repère d'un meuble (x latéral, z vers l'avant)
-- lorsque le meuble est tourné vers facing ; renvoie ses coins.
local function localBox(facing: string, cx: number, by: number, cz: number, part): (Vector3, Vector3)
	local x0, y0, z0 = part.min[1], part.min[2], part.min[3]
	local x1, y1, z1 = part.max[1], part.max[2], part.max[3]
	local ax0, ax1, az0, az1
	if facing == "North" then
		ax0, ax1, az0, az1 = x0, x1, z0, z1
	elseif facing == "South" then
		ax0, ax1, az0, az1 = -x1, -x0, -z1, -z0
	elseif facing == "East" then
		ax0, ax1, az0, az1 = z0, z1, -x1, -x0
	else
		ax0, ax1, az0, az1 = -z1, -z0, x0, x1
	end
	return Vector3.new(cx + ax0, by + y0, cz + az0), Vector3.new(cx + ax1, by + y1, cz + az1)
end

-- Angle de lacet (degrés, autour de y) qui amène l'avant d'un meuble (+z local) vers son orientation : localBox et
-- la rotation des blocs tournés donnent le même résultat.
local FACING_YAW = { North = 0, South = 180, East = 90, West = -90 }

-- Cette méthode permet de multiplier deux matrices 3×3 (lignes) lorsque l'on compose les rotations d'un bloc.
local function matMul(a, b)
	local m = {}
	for i = 1, 3 do
		m[i] = {}
		for j = 1, 3 do
			m[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j]
		end
	end
	return m
end

-- Cette méthode permet de donner la matrice d'une rotation de CFrame.Angles autour d'un axe (« X », « Y » ou « Z »)
-- lorsque l'on tourne un bloc ; une rotation nulle rend exactement l'identité.
local function rotation(axis: string, degrees: number)
	local r = math.rad(degrees)
	local c, s = math.cos(r), math.sin(r)
	if degrees % 360 == 0 then
		c, s = 1, 0
	elseif degrees % 360 == 90 then
		c, s = 0, 1
	elseif degrees % 360 == 180 then
		c, s = -1, 0
	elseif degrees % 360 == 270 then
		c, s = 0, -1
	end
	if axis == "X" then
		return { { 1, 0, 0 }, { 0, c, -s }, { 0, s, c } }
	elseif axis == "Y" then
		return { { c, 0, s }, { 0, 1, 0 }, { -s, 0, c } }
	end
	return { { c, -s, 0 }, { s, c, 0 }, { 0, 0, 1 } }
end

-- Cette méthode permet de donner la boîte englobante (coins min et max, alignés sur les axes du monde) d'un bloc,
-- tourné ou non, lorsque l'on vérifie qu'il reste à sa place.
function HouseGeometry.extent(p: Piece): (Vector3, Vector3)
	if not p.basis then
		return p.center - p.size / 2, p.center + p.size / 2
	end
	local b, s = p.basis, p.size / 2
	local half = Vector3.new(
		math.abs(b[1].X) * s.X + math.abs(b[2].X) * s.Y + math.abs(b[3].X) * s.Z,
		math.abs(b[1].Y) * s.X + math.abs(b[2].Y) * s.Y + math.abs(b[3].Y) * s.Z,
		math.abs(b[1].Z) * s.X + math.abs(b[2].Z) * s.Y + math.abs(b[3].Z) * s.Z
	)
	return p.center - half, p.center + half
end

-- Cette méthode permet de placer dans le monde un bloc décrit dans le repère d'un meuble ou d'une garniture (origine
-- cx, by, cz ; avant tourné vers facing) lorsque l'on construit ses blocs ; un bloc tourné (rot) ou rond (shape)
-- reçoit ses axes (basis), un bloc droit garde le calcul exact de localBox.
local function placePart(kind: string, room, facing: string, cx: number, by: number, cz: number, part): Piece
	if not part.rot and not part.shape then
		local minV, maxV = localBox(facing, cx, by, cz, part)
		return piece(kind, part.name, room, minV, maxV)
	end
	local x0, y0, z0 = part.min[1], part.min[2], part.min[3]
	local x1, y1, z1 = part.max[1], part.max[2], part.max[3]
	local yaw = rotation("Y", FACING_YAW[facing])
	local m = yaw
	if part.rot then
		m = matMul(
			m,
			matMul(rotation("X", part.rot[1]), matMul(rotation("Y", part.rot[2]), rotation("Z", part.rot[3])))
		)
	end
	-- Cylindre Roblox : axe sur X du bloc. Axe vertical = quart de tour autour de z, axe en profondeur = autour de y.
	local size = Vector3.new(x1 - x0, y1 - y0, z1 - z0)
	if part.shape == "Y" then
		m = matMul(m, rotation("Z", 90))
		size = Vector3.new(size.Y, size.X, size.Z)
	elseif part.shape == "Z" then
		m = matMul(m, rotation("Y", 90))
		size = Vector3.new(size.Z, size.Y, size.X)
	end
	local lx, ly, lz = (x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2
	local center = Vector3.new(cx + yaw[1][1] * lx + yaw[1][3] * lz, by + ly, cz + yaw[3][1] * lx + yaw[3][3] * lz)
	local p = piece(kind, part.name, room, center - size / 2, center + size / 2)
	p.basis = {
		Vector3.new(m[1][1], m[2][1], m[3][1]),
		Vector3.new(m[1][2], m[2][2], m[3][2]),
		Vector3.new(m[1][3], m[2][3], m[3][3]),
	}
	p.shape = if part.shape == "Ball" then "Ball" elseif part.shape then "Cylinder" else nil
	return p
end

-- Cette méthode permet de donner un nom libre dans un groupe lorsque plusieurs blocs d'un meuble ou d'une garniture
-- portent le même (livres, bouteilles) : Book, Book2, Book3…
local function uniqueName(used: { [string]: number }, name: string): string
	local n = (used[name] or 0) + 1
	used[name] = n
	return if n == 1 then name else name .. n
end

-- Cette méthode permet de retrouver l'habillage d'un meuble de la carte (dress : layout.style.dressings, sinon un meuble
-- de HouseStyle.furniture) lorsque l'on construit le meuble ou vérifie la description ; nil sans habillage connu.
function HouseGeometry.dressing(layout, name: string?)
	if not name then
		return nil
	end
	local own = layout.style and layout.style.dressings[name]
	return own or HouseStyle.furniture[name]
end

-- Cette méthode permet de produire un meuble et, s'il porte des clés, l'emplacement posé dessus lorsque l'on meuble
-- une pièce. Un meuble avec un style devient un groupe : un volume invisible (tags, attributs) et ses blocs visibles.
local function propPieces(layout, room, prop, out: { Piece }, groups)
	local base = HouseGeometry.floorY(layout, room.level) + (prop.y or 0)
	local sx, sy, sz = prop.size[1], prop.size[2], prop.size[3]
	local p = piece(
		"Prop",
		prop.id,
		room,
		Vector3.new(prop.x - sx / 2, base, prop.z - sz / 2),
		Vector3.new(prop.x + sx / 2, base + sy, prop.z + sz / 2)
	)
	if prop.trap then
		p.tags = { MapTags.TrapCandidate, MapTags.trapKind(prop.trap) }
		p.attributes[Attr.TrapKind] = prop.trap
	end
	if prop.tag then
		table.insert(p.tags, MapTags[prop.tag])
	end
	p.surface = prop.surface
		or (prop.tag and HouseStyle.blocks[prop.tag])
		or (prop.tint and layout.style and layout.style.tints[prop.tint])
		or "Wood"
	p.tint = prop.tint
	table.insert(out, p)
	local build = prop.style and HouseStyle.furniture[prop.style]
	if build then
		p.hitbox = true
		p.group = prop.id
		groups[prop.id] = { room = room.id, primary = prop.id, tags = {}, attributes = { [Attr.RoomId] = room.id } }
		local facing = HouseGeometry.propFacing(layout, room, prop.x, prop.z, sx, sz, prop.facing)
		local alongX = facing == "North" or facing == "South"
		local rnd = HouseStyle.random(HouseStyle.seed(prop.id))
		local used = { [prop.id] = 1 }
		for _, part in build(if alongX then sx else sz, sy, if alongX then sz else sx, rnd) do
			local detail = placePart("Detail", room, facing, prop.x, base, prop.z, part)
			detail.name = uniqueName(used, part.name)
			detail.group = prop.id
			detail.surface = part.surface
			detail.small = part.small
			table.insert(out, detail)
		end
	end
	local dress = HouseGeometry.dressing(layout, prop.dress)
	if dress and not build then
		-- Habillage de la ferme : le volume reste plein (invisible), ses blocs visibles ne gênent rien
		p.collider = true
		p.group = prop.id
		groups[prop.id] = { room = room.id, primary = prop.id, tags = {}, attributes = { [Attr.RoomId] = room.id } }
		local facing = HouseGeometry.propFacing(layout, room, prop.x, prop.z, sx, sz, prop.facing)
		local alongX = facing == "North" or facing == "South"
		local rnd = HouseStyle.random(HouseStyle.seed(prop.id))
		local used = { [prop.id] = 1 }
		for _, part in dress(if alongX then sx else sz, sy, if alongX then sz else sx, rnd) do
			local d = placePart("Dressing", room, facing, prop.x, base, prop.z, part)
			d.name = uniqueName(used, part.name)
			d.group = prop.id
			d.surface = part.surface
			d.small = part.small
			table.insert(out, d)
		end
	end
	if prop.keySpot then
		table.insert(
			out,
			anchorPiece(prop.id .. "KeySpot", room, prop.x, base + sy, prop.z, ANCHOR_SIZE, { MapTags.KeySpot })
		)
	end
end

-- Garniture murale : épaisseur maximale depuis le mur (cadre, patère, vélo ou outils appuyés)
HouseGeometry.WALL_CLUTTER_DEPTH = 1.2
-- Hauteur réservée au-dessus d'un emplacement de clés (les clés de #7 doivent rester visibles et ramassables) et
-- au-dessus d'un ancrage au sol (apparition, carrelage mouillé, sortie)
HouseGeometry.KEY_SPOT_CLEARANCE = 1.5
HouseGeometry.FLOOR_ANCHOR_CLEARANCE = 1

-- Cette méthode permet de calculer l'emplacement d'une garniture (pièce, orientation, origine de son repère, largeur,
-- hauteur, profondeur, support) lorsque l'on la pose sur un meuble, contre un mur ou au sol ; nil si la description
-- est incomplète (validate le signale).
function HouseGeometry.clutterSpot(layout, byId, propsById, c)
	if c.on then
		local prop = propsById[c.on]
		local room = prop and byId[prop.room]
		if not room then
			return nil
		end
		local sx, sz = prop.size[1], prop.size[3]
		local facing = HouseGeometry.propFacing(layout, room, prop.x, prop.z, sx, sz, prop.facing)
		local alongX = facing == "North" or facing == "South"
		local size = c.size or { if alongX then sx else sz, 1.5, if alongX then sz else sx }
		local at = c.at or { 0, 0 }
		local o = localBox(facing, prop.x, 0, prop.z, { min = { at[1], 0, at[2] }, max = { at[1], 0, at[2] } })
		return {
			room = room,
			facing = facing,
			x = o.X,
			y = HouseGeometry.floorY(layout, room.level) + (prop.y or 0) + prop.size[2],
			z = o.Z,
			w = size[1],
			h = size[2],
			d = size[3],
			support = prop.id,
		}
	end
	local room = byId[c.room]
	if not room or not c.size then
		return nil
	end
	local y = HouseGeometry.floorY(layout, room.level) + (c.y or 0)
	if c.wall then
		local inner = HouseGeometry.interior(layout, room)
		local w, h, d = c.size[1], c.size[2], c.size[3]
		local spot = { room = room, y = y, w = w, h = h, d = d, support = "Wall" }
		if c.wall == "North" then
			spot.facing, spot.x, spot.z = "South", c.at, inner.z1 - d / 2
		elseif c.wall == "South" then
			spot.facing, spot.x, spot.z = "North", c.at, inner.z0 + d / 2
		elseif c.wall == "East" then
			spot.facing, spot.x, spot.z = "West", inner.x1 - d / 2, c.at
		elseif c.wall == "West" then
			spot.facing, spot.x, spot.z = "East", inner.x0 + d / 2, c.at
		else
			return nil
		end
		return if spot.x and spot.z then spot else nil
	end
	local sx, h, sz = c.size[1], c.size[2], c.size[3]
	-- Au sol, les rangées d'objets suivent le grand côté de l'emplacement
	local facing = c.facing or (if sx >= sz then "North" else "East")
	local alongX = facing == "North" or facing == "South"
	return {
		room = room,
		facing = facing,
		x = c.x,
		y = y,
		z = c.z,
		w = if alongX then sx else sz,
		h = h,
		d = if alongX then sz else sx,
		support = "Floor",
	}
end

-- Cette méthode permet de produire les petits objets d'une garniture (#38) dans un groupe à son nom lorsque l'on
-- habille une pièce ; le groupe garde l'emplacement (box) pour les contrôles.
local function clutterPieces(spot, c, out: { Piece }, groups)
	local build = HouseStyle.clutter[c.set]
	if not spot or not build then
		return
	end
	local minV, maxV = localBox(spot.facing, spot.x, spot.y, spot.z, {
		min = { -spot.w / 2, 0, -spot.d / 2 },
		max = { spot.w / 2, spot.h, spot.d / 2 },
	})
	groups[c.id] = {
		room = spot.room.id,
		tags = {},
		attributes = { [Attr.RoomId] = spot.room.id },
		box = { min = minV, max = maxV },
		support = spot.support,
	}
	local used = {}
	for _, part in build(spot.w, spot.h, spot.d, HouseStyle.random(HouseStyle.seed(c.id))) do
		local p = placePart("Clutter", spot.room, spot.facing, spot.x, spot.y, spot.z, part)
		p.name = uniqueName(used, part.name)
		p.group = c.id
		p.surface = part.surface
		table.insert(out, p)
	end
end

local ANCHOR_TAGS = {
	MortalSpawn = { MapTags.MortalSpawn },
	DeathSpawn = { MapTags.DeathSpawn },
	WetFloor = { MapTags.TrapCandidate, MapTags.trapKind(MapTags.TrapKinds.WetFloor) },
	Exit = { MapTags.Exit },
	TippingPoint = { MapTags.TippingPoint },
}

-- Cette méthode permet de savoir si deux intervalles ouverts se recouvrent lorsque l'on cherche des chevauchements.
local function overlaps(a0: number, a1: number, b0: number, b1: number): boolean
	return a0 < b1 - EPS and b0 < a1 - EPS
end

-- Cette méthode permet de produire le véhicule de fuite en blocs lorsque sa pièce est construite : voiture, ou
-- camionnette (shape = « Van », caisse « Cargo » à l'arrière), capot vers l'est.
local function carPieces(layout, room, car, out: { Piece })
	local base = HouseGeometry.floorY(layout, room.level)
	-- Cette méthode permet d'ajouter un bloc du véhicule lorsque l'on donne sa position relative au centre au sol.
	local function add(name, cx, cy, cz, sx, sy, sz)
		local c = Vector3.new(car.x + cx, base + cy, car.z + cz)
		local s = Vector3.new(sx, sy, sz)
		local p = piece("Car", name, room, c - s / 2, c + s / 2)
		p.group = car.id
		local own = layout.style and layout.style.car
		p.surface = (own and own[name])
			or HouseStyle.car[name]
			or (if string.sub(name, 1, 5) == "Wheel" then "Rubber" else nil)
		table.insert(out, p)
	end
	if car.shape == "Van" then
		add("Body", 0, 2.25, 0, 14, 2.5, 6.5)
		add("Cabin", 4, 4.75, 0, 4, 2.5, 6)
		add("Cargo", -2.5, 5.5, 0, 9, 4, 6.5)
		for i, offset in { { 4.5, -3.5 }, { 4.5, 3.5 }, { -4.5, -3.5 }, { -4.5, 3.5 } } do
			add("Wheel" .. i, offset[1], 1.25, offset[2], 2.5, 2.5, 1)
		end
		add("Bumper", 7.15, 1.4, 0, 0.3, 0.8, 6)
		add("HeadlightLeft", 7.05, 2.8, -2.2, 0.1, 0.6, 1.2)
		add("HeadlightRight", 7.05, 2.8, 2.2, 0.1, 0.6, 1.2)
		return
	end
	add("Body", 0, 2.25, 0, 12, 2.5, 6)
	add("Cabin", -1, 4.75, 0, 6, 2.5, 5.5)
	for i, offset in { { 4, -3.25 }, { 4, 3.25 }, { -4, -3.25 }, { -4, 3.25 } } do
		add("Wheel" .. i, offset[1], 1.25, offset[2], 2.5, 2.5, 1)
	end
	add("Bumper", 6.15, 1.4, 0, 0.3, 0.8, 5.6)
	add("HeadlightLeft", 6.05, 2.8, -2, 0.1, 0.6, 1.2)
	add("HeadlightRight", 6.05, 2.8, 2, 0.1, 0.6, 1.2)
end

-- Cette méthode permet de produire un arbre en blocs (tronc plein, houppier sans collision) lorsque l'on pose les bois,
-- le verger ou la forêt hors carte ; room = nil pour un arbre du décor. scale grandit tout l'arbre, y relève sa base
-- (arbre sur une butte).
local function treePieces(layout, room, id: string, x: number, z: number, out: { Piece }, scale: number?, y: number?)
	local t = HouseGeometry.TREE
	local s = scale or 1
	local base = HouseGeometry.floorY(layout, if room then room.level else 0) + (y or 0)
	local half = t.trunk * math.sqrt(s) / 2
	local height = t.height * s
	local trunk = piece(
		"Trunk",
		id .. "Trunk",
		room,
		Vector3.new(x - half, base, z - half),
		Vector3.new(x + half, base + height, z + half)
	)
	table.insert(out, trunk)
	local c = t.crown * s / 2
	local crownHeight = t.crownHeight * s
	local crownBottom = base + height - crownHeight / 2
	local foliage = layout.style and layout.style.foliage
	if foliage then
		-- Houppier irrégulier (habillage de la carte) : une grosse boule de feuillage et deux plus petites décalées, tirées
		-- par arbre, dans le volume de l'ancien houppier (ni collision ni rayon, comme lui)
		local rnd = HouseStyle.random(HouseStyle.seed(id))
		local yaw = rnd() * 2 * math.pi
		-- Forêt hors carte (vue de loin, derrière la haie) : deux boules suffisent, budget de Parts
		local clumps = if room
			then { { 0, 0.55, 0.95 }, { 0.5, 0.38, 0.62 }, { 0.5, 0.42, 0.66 } }
			else { { 0.15, 0.55, 0.95 }, { 0.55, 0.4, 0.66 } }
		for k, clump in clumps do
			local angle = yaw + (k - 2) * 2.4
			local reach = clump[1] * c * (0.8 + 0.4 * rnd())
			local d = clump[3] * 2 * c * (0.9 + 0.2 * rnd())
			local center = Vector3.new(
				x + math.cos(angle) * reach,
				math.max(crownBottom + d / 2, crownBottom + crownHeight * clump[2]),
				z + math.sin(angle) * reach
			)
			local radius = Vector3.new(d, d, d) / 2
			local name = id .. "Crown" .. (if k == 1 then "" else tostring(k))
			local p = piece("Canopy", name, room, center - radius, center + radius)
			p.shape = "Ball"
			p.surface = foliage[math.floor(rnd() * #foliage) + 1]
			table.insert(out, p)
		end
		return
	end
	table.insert(
		out,
		piece(
			"Canopy",
			id .. "Crown",
			room,
			Vector3.new(x - c, crownBottom, z - c),
			Vector3.new(x + c, crownBottom + crownHeight, z + c)
		)
	)
end

-- Cette méthode permet de donner les axes d'un bloc tourné de `yaw` degrés autour de la verticale lorsque l'on pose un
-- rocher ou une aile de moulin (repère de CFrame.fromMatrix).
local function yawBasis(yaw: number): { Vector3 }
	local m = rotation("Y", yaw)
	return {
		Vector3.new(m[1][1], m[2][1], m[3][1]),
		Vector3.new(m[1][2], m[2][2], m[3][2]),
		Vector3.new(m[1][3], m[2][3], m[3][3]),
	}
end

-- Cette méthode permet de produire un bloc tourné ou rond centré en `center` lorsque l'on pose un élément naturel ou
-- un repère ; basis = axes du bloc, shape = forme Roblox (« Ball », « Cylinder ») ; size dans les axes du bloc.
local function orientedPiece(
	kind: string,
	name: string,
	room,
	center: Vector3,
	size: Vector3,
	basis: { Vector3 }?,
	shape: string?
): Piece
	local p = piece(kind, name, room, center - size / 2, center + size / 2)
	p.basis = basis
	p.shape = shape
	return p
end

-- Axes d'un cylindre debout (l'axe du cylindre Roblox est son X : quart de tour autour de z)
local UPRIGHT = { Vector3.new(0, 1, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1) }

-- Cette méthode permet de produire un arbre mort géant (repère local : tronc épais, deux branches nues en biais)
-- lorsque l'on pose les éléments du terrain.
local function deadTreePieces(room, f, base: number, out: { Piece })
	local t = HouseGeometry.DEAD_TREE
	local half = t.trunk / 2
	table.insert(
		out,
		piece(
			"Trunk",
			f.id .. "Trunk",
			room,
			Vector3.new(f.x - half, base, f.z - half),
			Vector3.new(f.x + half, base + t.height, f.z + half)
		)
	)
	for i, branch in { { 40, 0.62, 35 }, { -150, 0.8, 30 } } do
		local yaw, at, tilt = branch[1], branch[2], branch[3]
		local m = matMul(rotation("Y", yaw), rotation("Z", tilt))
		local basis = {
			Vector3.new(m[1][1], m[2][1], m[3][1]),
			Vector3.new(m[1][2], m[2][2], m[3][2]),
			Vector3.new(m[1][3], m[2][3], m[3][3]),
		}
		local reach = t.branch / 2
		local center = Vector3.new(f.x, base + t.height * at, f.z) + basis[1] * reach
		table.insert(
			out,
			orientedPiece(
				"Branch",
				f.id .. "Branch" .. i,
				room,
				center,
				Vector3.new(t.branch, t.branchWidth, t.branchWidth),
				basis
			)
		)
	end
end

-- Cette méthode permet de produire un repère haut (silo, moulin à vent) en blocs pleins regroupés dans un modèle
-- lorsque l'on pose les éléments du terrain ; le moulin tourne ses ailes vers `facing` (sud par défaut). dress
-- (habillage de la carte) : surfaces, cerclages et échelle du silo, ailes du moulin en lattes.
local function landmarkPieces(room, f, base: number, out: { Piece }, groups, dress)
	groups[f.id] = { room = room.id, primary = f.id .. "Body", tags = {}, attributes = { [Attr.RoomId] = room.id } }
	local start = #out + 1
	if f.kind == "Silo" then
		local r, h = f.radius, f.height
		table.insert(
			out,
			orientedPiece(
				"Landmark",
				f.id .. "Body",
				room,
				Vector3.new(f.x, base + h / 2, f.z),
				Vector3.new(h, 2 * r, 2 * r),
				UPRIGHT,
				"Cylinder"
			)
		)
		table.insert(
			out,
			orientedPiece(
				"Landmark",
				f.id .. "Dome",
				room,
				Vector3.new(f.x, base + h, f.z),
				Vector3.new(2 * r, 2 * r, 2 * r),
				nil,
				"Ball"
			)
		)
		if dress then
			local d = dress.silo
			out[#out - 1].surface = d.body
			out[#out].surface = d.dome
			-- Cerclages de fer (habillage sans collision) et échelle côté sud
			local k = 0
			local y = d.hoopStep
			while y < h - 2 do
				k += 1
				local hoop = orientedPiece(
					"Trim",
					f.id .. "Hoop" .. k,
					room,
					Vector3.new(f.x, base + y, f.z),
					Vector3.new(0.4, 2 * r + 0.3, 2 * r + 0.3),
					UPRIGHT,
					"Cylinder"
				)
				hoop.surface = d.hoops
				table.insert(out, hoop)
				y += d.hoopStep
			end
			local face = f.z - r - 0.35
			for i, dx in { -0.6, 0.6 } do
				local rail = piece(
					"Trim",
					f.id .. "LadderRail" .. i,
					room,
					Vector3.new(f.x + dx - 0.1, base + 1, face - 0.1),
					Vector3.new(f.x + dx + 0.1, base + h, face + 0.1)
				)
				rail.surface = d.ladder
				table.insert(out, rail)
			end
			local rung = 0
			for ry = 3, h - 1, 4 do
				rung += 1
				local p = piece(
					"Trim",
					f.id .. "LadderRung" .. rung,
					room,
					Vector3.new(f.x - 0.6, base + ry - 0.08, face - 0.06),
					Vector3.new(f.x + 0.6, base + ry + 0.08, face + 0.06)
				)
				p.surface = d.ladder
				table.insert(out, p)
			end
		end
		if f.beacon then
			-- Feu au sommet du dôme (repère de nuit) : une lumière sans tag Lamp (ni disjoncteur, ni ampoule à griller),
			-- trop haute pour éclairer le sol
			local bc = HouseGeometry.BEACON
			local center = Vector3.new(f.x, base + h + r + bc.size / 2, f.z)
			local half = Vector3.new(bc.size, bc.size, bc.size) / 2
			local beacon = piece("Beacon", f.id .. "Beacon", room, center - half, center + half)
			beacon.light = { range = bc.range, brightness = bc.brightness }
			table.insert(out, beacon)
		end
	else
		local w = HouseGeometry.WINDMILL
		local y = base
		for i, section in w.tower do
			local r, h = section[1], section[2]
			table.insert(
				out,
				orientedPiece(
					"Landmark",
					if i == 1 then f.id .. "Body" else f.id .. "Tower" .. i,
					room,
					Vector3.new(f.x, y + h / 2, f.z),
					Vector3.new(h, 2 * r, 2 * r),
					UPRIGHT,
					"Cylinder"
				)
			)
			y += h
		end
		local cap = w.cap
		table.insert(
			out,
			piece(
				"Landmark",
				f.id .. "Cap",
				room,
				Vector3.new(f.x - cap[1] / 2, y, f.z - cap[3] / 2),
				Vector3.new(f.x + cap[1] / 2, y + cap[2], f.z + cap[3] / 2)
			)
		)
		-- Ailes en croix devant le toit, dans le plan du mur tourné vers `facing`
		local yaw = ({ South = 0, North = 180, East = -90, West = 90 })[f.facing or "South"]
		local front = yawBasis(yaw)[3] * -(cap[3] / 2 + 0.6)
		local hub = Vector3.new(f.x, y + cap[2] / 2, f.z) + front
		for i, roll in { 45, -45 } do
			local m = matMul(rotation("Y", yaw), rotation("Z", roll))
			local basis = {
				Vector3.new(m[1][1], m[2][1], m[3][1]),
				Vector3.new(m[1][2], m[2][2], m[3][2]),
				Vector3.new(m[1][3], m[2][3], m[3][3]),
			}
			if not dress then
				table.insert(
					out,
					orientedPiece(
						"Landmark",
						f.id .. "Blade" .. i,
						room,
						hub,
						Vector3.new(w.blade[1], w.blade[2], w.blade[3]),
						basis
					)
				)
				continue
			end
			-- Habillage : un longeron fin par paire d'ailes, et pour chaque aile une échelle de lattes (deux montants,
			-- des traverses) d'un seul côté du longeron, en rotation (sans collision)
			local d = dress.mill
			local stock = orientedPiece(
				"Landmark",
				f.id .. "Blade" .. i,
				room,
				hub,
				Vector3.new(w.blade[1], 0.6, w.blade[3]),
				basis
			)
			stock.surface = d.stock
			table.insert(out, stock)
			local half = w.blade[1] / 2
			local r0, span = 2.5, half - 2.5
			for a, side in { 1, -1 } do
				local name = string.format("%sSail%d_%d", f.id, i, a)
				for k, e in { 0.5, w.blade[2] } do
					local rail = orientedPiece(
						"Trim",
						name .. "Rail" .. k,
						room,
						hub + basis[1] * side * (r0 + span / 2) + basis[2] * side * e,
						Vector3.new(span, 0.25, 0.25),
						basis
					)
					rail.surface = d.sail
					table.insert(out, rail)
				end
				for k = 1, d.slats do
					local along = r0 + span * (k - 0.5) / d.slats
					local slat = orientedPiece(
						"Trim",
						name .. "Slat" .. k,
						room,
						hub + basis[1] * side * along + basis[2] * side * (0.5 + w.blade[2]) / 2,
						Vector3.new(0.25, w.blade[2] - 0.3, 0.2),
						basis
					)
					slat.surface = d.sail
					table.insert(out, slat)
				end
			end
		end
		if dress then
			for i = start, start + #w.tower - 1 do
				out[i].surface = dress.mill.tower
			end
			out[start + #w.tower].surface = dress.mill.cap
		end
	end
	for i = start, #out do
		out[i].group = f.id
	end
end

-- Cette méthode permet de produire les rangs de maïs d'un champ (rect x0..x1, z0..z1) lorsque le champ est construit :
-- rangs orientés nord-sud, tronçons séparés par un jour décalé d'un rang à l'autre, tous sans collision (on traverse
-- le maïs, il cache la vue).
local function cornPieces(layout, room, f, out: { Piece })
	local c = HouseGeometry.CORN
	local base = HouseGeometry.floorY(layout, room.level)
	local k = 0
	local row = 0
	local x = f.x0 + c.row / 2
	while x + c.row / 2 <= f.x1 + EPS do
		local period = c.segment + c.gap
		local z = f.z0 - (row * c.stagger) % period
		row += 1
		while z < f.z1 - EPS do
			local z0, z1 = math.max(z, f.z0), math.min(z + c.segment, f.z1)
			if z1 - z0 >= 1 then
				k += 1
				local p = piece(
					"Corn",
					string.format("%sRow%d", f.id, k),
					room,
					Vector3.new(x - c.row / 2, base, z0),
					Vector3.new(x + c.row / 2, base + c.height, z1)
				)
				p.tags = { MapTags.Corn }
				table.insert(out, p)
			end
			z += period
		end
		x += c.spacing
	end
end

-- Cette méthode permet de produire un élément du terrain (arbre, rocher, buisson, souche, repère, maïs, eau, brume)
-- lorsque l'on construit sa zone ; l'eau reçoit une barrière invisible qui empêche d'y entrer. y relève la base d'un
-- élément posé sur une butte.
local function featurePieces(layout, room, f, out: { Piece }, groups)
	local base = HouseGeometry.floorY(layout, room.level) + (f.y or 0)
	if f.kind == "Tree" then
		treePieces(layout, room, f.id, f.x, f.z, out, f.scale, f.y)
	elseif f.kind == "DeadTree" then
		deadTreePieces(room, f, base, out)
	elseif f.kind == "Rock" then
		local s = f.size
		table.insert(
			out,
			orientedPiece(
				"Rock",
				f.id,
				room,
				Vector3.new(f.x, base - HouseGeometry.SINK + s[2] / 2, f.z),
				Vector3.new(s[1], s[2], s[3]),
				yawBasis(f.yaw or 0)
			)
		)
	elseif f.kind == "Bush" then
		local p = orientedPiece(
			"Bush",
			f.id,
			room,
			Vector3.new(f.x, base + f.size * (0.5 - HouseGeometry.BUSH_SINK), f.z),
			Vector3.new(f.size, f.size, f.size),
			nil,
			"Ball"
		)
		p.tags = { MapTags.Bush }
		table.insert(out, p)
		local style = layout.style
		if style then
			-- Habillage : feuillage tiré dans la palette, et une touffe plus petite décalée au pied (sans collision ni rayon)
			-- pour casser la boule
			local rnd = HouseStyle.random(HouseStyle.seed(f.id))
			p.surface = style.bushes[math.floor(rnd() * #style.bushes) + 1]
			local angle = rnd() * 2 * math.pi
			local d = f.size * (0.5 + 0.15 * rnd())
			local reach = f.size * 0.3
			local clump = orientedPiece(
				"Clump",
				f.id .. "Clump",
				room,
				Vector3.new(f.x + math.cos(angle) * reach, base + d * 0.3, f.z + math.sin(angle) * reach),
				Vector3.new(d, d, d),
				nil,
				"Ball"
			)
			table.insert(out, clump)
		end
	elseif f.kind == "Stump" then
		local d, h = f.size[1], f.size[2]
		table.insert(
			out,
			orientedPiece(
				"Stump",
				f.id,
				room,
				Vector3.new(f.x, base - HouseGeometry.SINK + h / 2, f.z),
				Vector3.new(h, d, d),
				UPRIGHT,
				"Cylinder"
			)
		)
	elseif f.kind == "Silo" or f.kind == "Windmill" then
		landmarkPieces(room, f, base, out, groups, layout.style and layout.style.landmarks)
	elseif f.kind == "Corn" then
		cornPieces(layout, room, f, out)
	elseif f.kind == "Water" then
		local water = piece("Water", f.id, room, Vector3.new(f.x0, base, f.z0), Vector3.new(f.x1, base + 0.3, f.z1))
		water.tags = { MapTags.Water }
		table.insert(out, water)
		table.insert(
			out,
			piece(
				"Barrier",
				f.id .. "Barrier",
				room,
				Vector3.new(f.x0, base, f.z0),
				Vector3.new(f.x1, base + HouseGeometry.BARRIER_HEIGHT, f.z1)
			)
		)
	elseif f.kind == "Mist" then
		table.insert(out, piece("Mist", f.id, room, Vector3.new(f.x0, base, f.z0), Vector3.new(f.x1, base + 1, f.z1)))
	end
end

-- Cette méthode permet de planter la forêt hors de la carte (scenery « Forest ») lorsque le décor est construit :
-- grille régulière, un rang sur deux décalé d'un demi-pas, légère variation par arbre (même forêt à chaque construction).
local function forestPieces(layout, s, out: { Piece })
	local step = HouseGeometry.FOREST_SPACING
	local rnd = HouseStyle.random(HouseStyle.seed(s.id))
	-- Le houppier reste dans le rectangle du décor : rien ne déborde au-dessus de la clôture
	local c = HouseGeometry.TREE.crown / 2
	local row = 0
	local z = s.z0 + step / 2
	while z < s.z1 - 1 do
		local x = s.x0 + step / 2 + (if row % 2 == 1 then step / 2 else 0)
		local k = 0
		while x < s.x1 - 1 do
			k += 1
			local jx, jz = (rnd() - 0.5) * step * 0.5, (rnd() - 0.5) * step * 0.5
			local tx = math.clamp(x + jx, s.x0 + c, s.x1 - c)
			local tz = math.clamp(z + jz, s.z0 + c, s.z1 - c)
			treePieces(layout, nil, string.format("%sTree%d_%d", s.id, row + 1, k), tx, tz, out)
			x += step
		end
		row += 1
		z += step
	end
end

-- Cette méthode permet de produire l'habillage d'une lampe (abat-jour, bras, platine, socle) lorsque la lampe est
-- construite ; ces blocs n'arrêtent ni le joueur, ni les rayons, ni la lumière.
local function fixturePieces(layout, room, lamp, p: Piece, out: { Piece })
	local kind = lamp.kind or "Ceiling"
	local floor = HouseGeometry.floorY(layout, room.level)
	local ceiling = if room.outdoor then nil else HouseGeometry.topY(layout, room) - p.center.Y
	local facing = if kind == "Wall"
		then HouseGeometry.propFacing(layout, room, lamp.x, lamp.z, p.size.X, p.size.Z, lamp.facing)
		else "North"
	for _, part in HouseStyle.fixture(kind, { p.size.X, p.size.Y, p.size.Z }, ceiling, p.center.Y - floor) do
		local minV, maxV = localBox(facing, lamp.x, p.center.Y, lamp.z, part)
		local f = piece("Fixture", lamp.id .. part.name, room, minV, maxV)
		f.surface = part.surface
		table.insert(out, f)
	end
end

-- Cette méthode permet de poser les fenêtres factices d'un pan de façade lorsque la maison est construite : régulièrement
-- espacées, loin des portes, jamais derrière un meuble haut adossé au mur.
local function windowPieces(layout, facade, props: { Piece }, out: { Piece })
	local W = HouseStyle.WINDOW
	local room, wall, seg = facade.room, facade.wall, facade.segment
	if room.stairs then
		return -- les marches longent les murs de la cage
	end
	-- Carte habillée par familles (layout.style) : fenêtres de la famille du bâtiment, aucune si elle n'en a pas
	local spec = nil
	if layout.style then
		local family = room.family and layout.style.families[room.family]
		spec = family and family.windows
		if not spec then
			return
		end
		W = spec
	end
	-- Volets : un battant ouvert de chaque côté du cadre, à prévoir dans la place disponible
	local shutter = if spec and spec.shutters then W.width / 2 else 0
	local floor = HouseGeometry.floorY(layout, seg.level)
	local y0, y1 = floor + W.sill, floor + W.sill + W.height
	if seg.y0 > y0 - W.frame + EPS or seg.y1 < y1 + W.frame - EPS then
		return -- linteau au-dessus d'une porte
	end
	local usable = seg.u1 - seg.u0 - 2 * (W.doorMargin + shutter)
	if usable < W.width + 2 * W.frame then
		return
	end
	local spacing = if spec then W.spacing else HouseStyle.windowSpacing[room.id] or W.spacing
	local count = math.max(1, math.floor(usable / spacing))
	local rnd = HouseStyle.random(HouseStyle.seed(facade.name))
	local lo, hi = math.min(wall.line, wall.inner), math.max(wall.line, wall.inner)
	local inward = if wall.inner > wall.line then 1 else -1
	local near0, near1 = math.min(wall.inner, wall.inner + inward * 2), math.max(wall.inner, wall.inner + inward * 2)
	for k = 1, count do
		local u = seg.u0 + W.doorMargin + shutter + usable * (k - 0.5) / count
		local a0, a1 = u - W.width / 2 - W.frame, u + W.width / 2 + W.frame
		local hidden = false
		for _, prop in props do
			if prop.room ~= room.id then
				continue
			end
			local pMin, pMax = prop.center - prop.size / 2, prop.center + prop.size / 2
			local across0, across1 =
				if wall.along == "X" then pMin.Z else pMin.X, if wall.along == "X" then pMax.Z else pMax.X
			local along0, along1 =
				if wall.along == "X" then pMin.X else pMin.Z, if wall.along == "X" then pMax.X else pMax.Z
			if overlaps(across0, across1, near0, near1) and overlaps(along0, along1, a0, a1) and pMax.Y > y0 then
				hidden = true
				break
			end
		end
		if hidden then
			continue
		end
		local frame = wallSlice(
			"Window",
			facade.name .. "WindowFrame" .. k,
			room,
			wall,
			{ u0 = a0, u1 = a1, y0 = y0 - W.frame, y1 = y1 + W.frame },
			lo - 0.03,
			hi + 0.03
		)
		frame.surface = if spec then spec.frameSurface else "WindowFrame"
		table.insert(out, frame)
		local pane = wallSlice(
			"Window",
			facade.name .. "Window" .. k,
			room,
			wall,
			{ u0 = u - W.width / 2, u1 = u + W.width / 2, y0 = y0, y1 = y1 },
			lo - 0.06,
			hi + 0.06
		)
		pane.surface = if spec then spec.glass else "WindowGlass"
		-- Ferme à l'abandon : une part des fenêtres est condamnée par des planches
		if spec and rnd() < (spec.boarded or 0) then
			pane.surface = "Boards"
		end
		table.insert(out, pane)
		if spec and spec.shutters then
			-- Volets ouverts contre la façade, de part et d'autre du cadre (côté dehors seulement)
			local outward = -inward
			for side, range in { { a0 - shutter, a0 }, { a1, a1 + shutter } } do
				local t0, t1 = wall.line + outward * 0.02, wall.line + outward * 0.14
				local leaf = wallSlice(
					"Window",
					facade.name .. "Shutter" .. k .. "_" .. side,
					room,
					wall,
					{ u0 = range[1], u1 = range[2], y0 = y0 - W.frame, y1 = y1 + W.frame },
					t0,
					t1
				)
				leaf.surface = spec.shutters
				table.insert(out, leaf)
			end
		end
	end
end

-- Éléments naturels dont la teinte varie d'un bloc à l'autre (habillage de la carte)
local SHADED = { Canopy = true, Bush = true, Clump = true, Rock = true, Stump = true, Trunk = true, Corn = true }

-- Cette méthode permet de calculer tous les blocs de la maison lorsque le serveur la construit ou qu'un test la vérifie ;
-- groups décrit les modèles (voiture, meubles habillés) et problems liste les incohérences relevées en chemin.
function HouseGeometry.build(layout)
	local byId = HouseGeometry.roomsById(layout)
	local pieces: { Piece } = {}
	local problems: { string } = {}
	local facades = {}
	local carRoom = byId[layout.car.room]
	local groups = {
		[layout.car.id] = {
			room = carRoom.id,
			primary = "Body",
			tags = { MapTags.EscapeCar },
			attributes = { [Attr.RoomId] = carRoom.id },
		},
	}
	for _, room in layout.rooms do
		roomPieces(layout, room, pieces, problems, facades)
	end
	for _, lamp in layout.lamps do
		local room = byId[lamp.room]
		local p = lampPiece(layout, room, lamp)
		table.insert(pieces, p)
		fixturePieces(layout, room, lamp, p, pieces)
		local style = HouseGeometry.LAMP_STYLES[lamp.kind or "Ceiling"]
		if style.pole then
			-- Poteau plein du sol jusque sous la tête du lampadaire : un meuble comme un autre (collisions, portes)
			local base = HouseGeometry.floorY(layout, room.level)
			local half = style.pole / 2
			local headBottom = p.center.Y - p.size.Y / 2
			local pole = piece(
				"Prop",
				lamp.id .. "Pole",
				room,
				Vector3.new(lamp.x - half, base, lamp.z - half),
				Vector3.new(lamp.x + half, headBottom, lamp.z + half)
			)
			pole.surface = HouseStyle.blocks.Pole
			table.insert(pieces, pole)
		end
	end
	local propsById = {}
	for _, prop in layout.props do
		propPieces(layout, byId[prop.room], prop, pieces, groups)
		propsById[prop.id] = prop
	end
	for _, c in layout.clutter or {} do
		clutterPieces(HouseGeometry.clutterSpot(layout, byId, propsById, c), c, pieces, groups)
	end
	-- Meubles (volumes) qui peuvent masquer une fenêtre
	local props = {}
	for _, p in pieces do
		if p.kind == "Prop" then
			table.insert(props, p)
		end
	end
	if not layout.plain then
		for _, facade in facades do
			windowPieces(layout, facade, props, pieces)
		end
	end
	for _, f in layout.features or {} do
		featurePieces(layout, byId[f.room], f, pieces, groups)
	end
	for _, d in layout.decor or {} do
		-- Tapis et autres décors posés au sol : visibles, sans collision
		local room = byId[d.room]
		local base = HouseGeometry.floorY(layout, room.level)
		local w, depth = d.size[1], d.size[2]
		local p = piece(
			"Decor",
			d.id,
			room,
			Vector3.new(d.x - w / 2, base, d.z - depth / 2),
			Vector3.new(d.x + w / 2, base + 0.06, d.z + depth / 2)
		)
		p.surface = d.surface
		p.tint = d.tint
		table.insert(pieces, p)
	end
	for _, anchor in layout.anchors do
		local room = byId[anchor.room]
		local size = if anchor.kind == "WetFloor" then WET_FLOOR_SIZE else ANCHOR_SIZE
		local p = anchorPiece(
			anchor.id,
			room,
			anchor.x,
			HouseGeometry.floorY(layout, room.level),
			anchor.z,
			size,
			table.clone(ANCHOR_TAGS[anchor.kind])
		)
		if anchor.kind == "WetFloor" then
			p.attributes[Attr.TrapKind] = MapTags.TrapKinds.WetFloor
		elseif anchor.kind == "TippingPoint" then
			p.attributes[Attr.TippingKind] = anchor.tipping
			p.attributes[Attr.DoorId] = anchor.door
		end
		table.insert(pieces, p)
	end
	carPieces(layout, carRoom, layout.car, pieces)
	for _, s in layout.scenery or {} do
		-- Décor hors de la carte (rue, terrains voisins, forêt) : un sol sans pièce, au niveau du terrain
		local y = HouseGeometry.floorY(layout, s.level or 0)
		local p = piece(s.kind, s.id, nil, Vector3.new(s.x0, y - layout.SLAB, s.z0), Vector3.new(s.x1, y, s.z1))
		p.surface = HouseStyle.blocks[s.kind]
		table.insert(pieces, p)
		if s.kind == "Forest" then
			forestPieces(layout, s, pieces)
		end
	end
	if layout.bounds then
		-- Limite invisible autour du terrain, bien plus haute que tout ce qu'on peut escalader (joueurs empilés, toits)
		local b = layout.bounds
		local y0, y1 = HouseGeometry.floorY(layout, 0), HouseGeometry.floorY(layout, 0) + b.height
		local t = layout.WALL * 2
		for name, r in
			{
				West = { b.x0 - t, b.x0, b.z0 - t, b.z1 + t },
				East = { b.x1, b.x1 + t, b.z0 - t, b.z1 + t },
				South = { b.x0, b.x1, b.z0 - t, b.z0 },
				North = { b.x0, b.x1, b.z1, b.z1 + t },
			}
		do
			table.insert(
				pieces,
				piece("Boundary", "Boundary" .. name, nil, Vector3.new(r[1], y0, r[3]), Vector3.new(r[2], y1, r[4]))
			)
		end
	end
	-- Enveloppe des bâtiments (#165) : toits, pignons, rehausses, angles, encadrements, portes de grange, barrière
	local roofs, roofProblems = Envelope.resolve(layout, HouseGeometry)
	for _, problem in roofProblems do
		table.insert(problems, problem)
	end
	local style = layout.style
	local envelope = {}
	Envelope.roofPieces(layout, HouseGeometry, roofs, style and style.families, envelope)
	if style then
		Envelope.doorPieces(layout, HouseGeometry, style.families, envelope)
		Envelope.fencePieces(layout, style.fence, pieces, envelope)
	end
	for _, p in envelope do
		table.insert(pieces, p)
	end
	if style then
		-- Habillage de la carte : surface par teinte ou par type pour les blocs qui n'en ont pas, teinte variée des
		-- éléments naturels (aucun bosquet uniforme)
		for _, p in pieces do
			if not p.surface then
				p.surface = (p.tint and style.tints[p.tint]) or style.kinds[p.kind]
			end
			if SHADED[p.kind] and not p.shade then
				local rnd = HouseStyle.random(HouseStyle.seed(p.name))
				p.shade = 0.86 + 0.24 * rnd()
			end
		end
	end
	if layout.plain then
		-- Prototype en blocs gris (docs/design.md « Prototype v2 ») : aucun habillage, la teinte vient du type de bloc
		for _, p in pieces do
			p.surface = nil
		end
	end
	return { pieces = pieces, groups = groups, problems = problems, roofs = roofs }
end

-- Cette méthode permet de résoudre les toits de la carte (rectangles, profil, débords) lorsque l'on mesure ce que les
-- bâtiments cachent sans construire tous les blocs.
function HouseGeometry.roofs(layout)
	return (Envelope.resolve(layout, HouseGeometry))
end

-- Cette méthode permet de donner la hauteur du dessus des toits en un point (nil hors des toits) lorsque l'on mesure
-- ce qu'un bâtiment cache à un œil placé haut.
HouseGeometry.roofTop = Envelope.roofTop

-- Cette méthode permet de vérifier qu'un rectangle est entièrement couvert par d'autres lorsque l'on contrôle qu'un
-- plafond absent est bien remplacé par le sol du niveau au-dessus.
function HouseGeometry.covered(rect, covers): boolean
	local xs, zs = { rect.x0, rect.x1 }, { rect.z0, rect.z1 }
	for _, c in covers do
		table.insert(xs, math.clamp(c.x0, rect.x0, rect.x1))
		table.insert(xs, math.clamp(c.x1, rect.x0, rect.x1))
		table.insert(zs, math.clamp(c.z0, rect.z0, rect.z1))
		table.insert(zs, math.clamp(c.z1, rect.z0, rect.z1))
	end
	table.sort(xs)
	table.sort(zs)
	for i = 1, #xs - 1 do
		for j = 1, #zs - 1 do
			if xs[i + 1] - xs[i] > EPS and zs[j + 1] - zs[j] > EPS then
				local cx, cz = (xs[i] + xs[i + 1]) / 2, (zs[j] + zs[j + 1]) / 2
				local hit = false
				for _, c in covers do
					if cx > c.x0 and cx < c.x1 and cz > c.z0 and cz < c.z1 then
						hit = true
						break
					end
				end
				if not hit then
					return false
				end
			end
		end
	end
	return true
end

-- Cette méthode permet de lister les voisins praticables de chaque pièce (portes sans battant, passages entre zones
-- extérieures) lorsque l'on parcourt la carte ; une voisine reliée deux fois y figure deux fois.
function HouseGeometry.neighbors(layout): { [string]: { string } }
	local graph = {}
	for _, room in layout.rooms do
		graph[room.id] = {}
	end
	-- Cette méthode permet d'ajouter un passage dans les deux sens lorsqu'une porte ou un bord libre relie deux pièces.
	local function link(a: string, b: string)
		if graph[a] and graph[b] then
			table.insert(graph[a], b)
			table.insert(graph[b], a)
		end
	end
	for _, door in layout.doors do
		if #door.rooms == 2 then
			link(door.rooms[1], door.rooms[2])
		end
	end
	for _, l in HouseGeometry.outdoorLinks(layout) do
		link(l.a, l.b)
	end
	return graph
end

-- Cette méthode permet de lister les pièces reliées par une porte intérieure ou un passage extérieur lorsque l'on
-- vérifie qu'on peut aller partout depuis une pièce.
function HouseGeometry.reachableRooms(layout, fromId: string): { [string]: boolean }
	local graph = HouseGeometry.neighbors(layout)
	local seen = { [fromId] = true }
	local queue = { fromId }
	while #queue > 0 do
		local current = table.remove(queue, 1)
		for _, other in graph[current] or {} do
			if not seen[other] then
				seen[other] = true
				table.insert(queue, other)
			end
		end
	end
	return seen
end

-- Cette méthode permet de vérifier une zone extérieure (à ciel ouvert, sur un seul niveau, clôtures sur des côtés
-- connus qui ne la séparent pas d'une autre zone extérieure) lorsque l'on valide la description.
local function checkOutdoorRoom(layout, room, errors: { string })
	if room.roof or (room.levels or 1) ~= 1 or room.stairs then
		table.insert(errors, room.id .. " : une zone extérieure est à ciel ouvert, sur un seul niveau")
	end
	for _, side in room.fence or {} do
		if not table.find({ "South", "North", "West", "East" }, side) then
			table.insert(errors, room.id .. " : côté de clôture inconnu " .. tostring(side))
		end
	end
	for _, other in layout.rooms do
		if other == room or not other.outdoor or other.level ~= room.level then
			continue
		end
		-- Côté de `room` qui touche `other` sur une longueur non nulle
		local touching = nil
		if overlaps(room.z0, room.z1, other.z0, other.z1) then
			if math.abs(room.x1 - other.x0) < EPS then
				touching = "East"
			elseif math.abs(room.x0 - other.x1) < EPS then
				touching = "West"
			end
		elseif overlaps(room.x0, room.x1, other.x0, other.x1) then
			if math.abs(room.z1 - other.z0) < EPS then
				touching = "North"
			elseif math.abs(room.z0 - other.z1) < EPS then
				touching = "South"
			end
		end
		if touching and fenced(room, touching) then
			table.insert(errors, string.format("%s : clôture %s contre la zone %s", room.id, touching, other.id))
		end
	end
	-- Terrain clos : derrière chaque côté sans clôture, tous les 0,5 stud, une autre pièce ou zone (pas le vide)
	for _, wall in HouseGeometry.walls(layout, room) do
		if fenced(room, wall.side) then
			continue
		end
		local outward = if wall.side == "South" or wall.side == "West" then -0.25 else 0.25
		local first, last =
			if wall.along == "X" then room.x0 else room.z0, if wall.along == "X" then room.x1 else room.z1
		for u = first + 0.25, last - 0.25, 0.5 do
			local x = if wall.along == "X" then u else wall.line + outward
			local z = if wall.along == "X" then wall.line + outward else u
			local closed = false
			for _, other in layout.rooms do
				if
					other ~= room
					and HouseGeometry.spansLevel(other, room.level)
					and x > other.x0
					and x < other.x1
					and z > other.z0
					and z < other.z1
				then
					closed = true
					break
				end
			end
			if not closed then
				table.insert(
					errors,
					string.format("%s : bord %s ouvert sur le vide vers (%.2f, %.2f)", room.id, wall.side, x, z)
				)
				break
			end
		end
	end
end

-- Cette méthode permet de vérifier les pièces (taille, chevauchement, plafond, aile) lorsque l'on valide la
-- description.
local function checkRooms(layout, errors: { string })
	local seen = {}
	for _, room in layout.rooms do
		if seen[room.id] then
			table.insert(errors, "pièce en double : " .. room.id)
		end
		seen[room.id] = true
		if not layout.wings[room.wing or ""] then
			table.insert(errors, room.id .. " : aile électrique inconnue " .. tostring(room.wing))
		end
		for level = room.level, room.level + (room.levels or 1) - 1 do
			if not layout.levels[level] then
				table.insert(errors, room.id .. " : niveau inconnu " .. tostring(level))
			end
		end
		if room.x1 - room.x0 < 8 or room.z1 - room.z0 < 8 then
			table.insert(errors, room.id .. " : pièce de moins de 8 studs de côté")
		end
		local above = room.level + (room.levels or 1)
		local covers = {}
		for _, other in layout.rooms do
			if
				other ~= room
				and overlaps(room.x0, room.x1, other.x0, other.x1)
				and overlaps(room.z0, room.z1, other.z0, other.z1)
			then
				for level = room.level, above - 1 do
					if HouseGeometry.spansLevel(other, level) then
						table.insert(
							errors,
							string.format("%s et %s se chevauchent au niveau %d", room.id, other.id, level)
						)
						break
					end
				end
				if other.level == above then
					table.insert(covers, other)
				end
			end
		end
		if room.outdoor then
			checkOutdoorRoom(layout, room, errors)
		elseif room.roof and #covers > 0 then
			table.insert(errors, room.id .. " : plafond posé sous une pièce du niveau au-dessus (dalle en double)")
		elseif not room.roof and not HouseGeometry.covered(room, covers) then
			table.insert(errors, room.id .. " : sans plafond et pas entièrement couverte par le niveau au-dessus")
		end
	end
end

-- Cette méthode permet de vérifier que chaque porte est percée dans un mur des pièces qu'elle relie, à leur niveau et
-- sous leur plafond, lorsque l'on valide la description.
local function checkDoors(layout, byId, errors: { string })
	for _, door in layout.doors do
		if #door.rooms ~= 2 and not (#door.rooms == 1 and door.leaf) then
			table.insert(
				errors,
				door.id .. " : une porte relie deux pièces (ou une pièce et l'extérieur, avec battant)"
			)
		end
		local opening = HouseGeometry.doorOpening(layout, door)
		for _, roomId in door.rooms do
			local room = byId[roomId]
			if not room then
				table.insert(errors, door.id .. " : pièce inconnue " .. tostring(roomId))
				continue
			end
			local onWall = nil
			for _, wall in HouseGeometry.walls(layout, room) do
				if doorOnWall(door, wall) then
					onWall = wall
				end
			end
			if not onWall then
				table.insert(errors, door.id .. " : pas sur un mur de " .. roomId)
			elseif #door.rooms == 1 and room.outdoor and not fenced(room, onWall.side) then
				table.insert(errors, door.id .. " : battant sans clôture autour dans " .. roomId)
			elseif opening.u0 < onWall.u0 + layout.WALL - EPS or opening.u1 > onWall.u1 - layout.WALL + EPS then
				table.insert(errors, door.id .. " : déborde du mur de " .. roomId)
			end
			if not HouseGeometry.spansLevel(room, door.level) then
				table.insert(errors, door.id .. " : niveau absent de " .. roomId)
			elseif opening.y1 > wallTop(layout, room) + EPS then
				table.insert(errors, door.id .. " : plus haute que le mur (ou la clôture) de " .. roomId)
			end
		end
		if #door.rooms == 1 then
			-- Porte extérieure : aucune autre pièce ne doit avoir de mur (ou de clôture) sur la même ligne, en face de
			-- l'ouverture ; une zone extérieure sans clôture de ce côté laisse le passage
			for _, other in layout.rooms do
				if other.id ~= door.rooms[1] and HouseGeometry.spansLevel(other, door.level) then
					for _, wall in HouseGeometry.builtWalls(layout, other) do
						if doorOnWall(door, wall) and overlaps(opening.u0, opening.u1, wall.u0, wall.u1) then
							table.insert(
								errors,
								door.id .. " : porte extérieure sur un mur partagé avec " .. other.id
							)
						end
					end
				end
			end
		end
	end
end

-- Cette méthode permet de vérifier qu'une cage d'escalier a une porte en bas de la volée basse et une en haut de la
-- volée haute lorsque l'on valide la description.
local function checkStairs(layout, errors: { string })
	for _, room in layout.rooms do
		if not room.stairs then
			continue
		end
		if room.stairs ~= "South" or room.levels ~= 2 then
			table.insert(errors, room.id .. " : seule une cage sur deux niveaux ouverte au sud est gérée")
			continue
		end
		local lanes = HouseGeometry.stairLanes(layout, room)
		if lanes.entry < 4 then
			table.insert(errors, room.id .. " : cage trop courte pour ses volées")
		end
		local found = { low = false, high = false }
		for _, door in layout.doors do
			if table.find(door.rooms, room.id) and door.along == "X" and math.abs(door.z - room.z0) < EPS then
				local o = HouseGeometry.doorOpening(layout, door)
				for key, level in { low = room.level, high = room.level + 1 } do
					local lane = lanes[key]
					if door.level == level and o.u0 >= lane[1] - EPS and o.u1 <= lane[2] + EPS then
						found[key] = true
					end
				end
			end
		end
		if not (found.low and found.high) then
			table.insert(
				errors,
				room.id .. " : il faut une porte au sud en bas de la volée basse et en haut de la volée haute"
			)
		end
	end
end

-- Cette méthode permet de savoir si deux blocs du plan se recouvrent lorsque l'on cherche un meuble ou un ancrage mal
-- placé.
local function piecesOverlap(a: Piece, b: Piece): boolean
	local aMin, aMax = HouseGeometry.extent(a)
	local bMin, bMax = HouseGeometry.extent(b)
	return overlaps(aMin.X, aMax.X, bMin.X, bMax.X)
		and overlaps(aMin.Y, aMax.Y, bMin.Y, bMax.Y)
		and overlaps(aMin.Z, aMax.Z, bMin.Z, bMax.Z)
end

-- Cette méthode permet de trouver la porte qu'une boîte (coins minV, maxV) d'une pièce encombre lorsque l'on vérifie
-- un meuble ou une garniture : toute la largeur de la porte plus 0,5 stud, sur 3 studs de chaque côté du mur, sur la
-- hauteur de l'ouverture ; rend les identifiants des portes encombrées. anyRoom : toutes les portes du niveau (élément
-- naturel, qui peut déborder de sa zone).
local function blockedDoors(layout, room, minV: Vector3, maxV: Vector3, anyRoom: boolean?): { string }
	local blocked = {}
	for _, door in layout.doors do
		-- Une porte extérieure (un seul côté décrit) se dégage aussi du côté dehors, quelle que soit la zone
		local concerned = anyRoom == true or table.find(door.rooms, room.id) ~= nil or #door.rooms == 1
		if concerned and HouseGeometry.spansLevel(room, door.level) then
			local o = HouseGeometry.doorOpening(layout, door)
			local line = if door.along == "X" then door.z else door.x
			local u0, u1 = o.u0 - 0.5, o.u1 + 0.5
			local blocks = if door.along == "X"
				then overlaps(minV.X, maxV.X, u0, u1) and overlaps(minV.Z, maxV.Z, line - 3, line + 3)
				else overlaps(minV.Z, maxV.Z, u0, u1) and overlaps(minV.X, maxV.X, line - 3, line + 3)
			if blocks and overlaps(minV.Y, maxV.Y, o.y0, o.y1) then
				table.insert(blocked, door.id)
			end
		end
	end
	return blocked
end

-- Cette méthode permet de savoir si une boîte (coins minV, maxV) tient dans le volume intérieur d'une pièce lorsque
-- l'on vérifie un meuble, une lampe ou une garniture.
local function insideRoom(layout, room, minV: Vector3, maxV: Vector3): boolean
	local inner = HouseGeometry.interior(layout, room)
	return minV.X >= inner.x0 - EPS
		and maxV.X <= inner.x1 + EPS
		and minV.Z >= inner.z0 - EPS
		and maxV.Z <= inner.z1 + EPS
		and minV.Y >= HouseGeometry.floorY(layout, room.level) - EPS
		and maxV.Y <= HouseGeometry.topY(layout, room) + EPS
end

-- Tolérance des contrôles d'inclusion : un Vector3 est en flottants 32 bits (cotes comme 0,075 arrondies vers 1e-6)
local CONTAINS_TOLERANCE = 1e-3
-- Débord permis à l'habillage d'un meuble de la ferme hors de son volume (il ne gêne pas le joueur) : sur les côtés,
-- au-dessus (montants d'un puits, chapeau d'épouvantail), en dessous (bas d'une roue ou d'une traverse inclinée)
HouseGeometry.DRESSING_SLACK = { side = 1.2, above = 4, below = 0.5 }

-- Cette méthode permet de savoir si une boîte (coins minV, maxV) déborde d'une autre lorsque l'on vérifie qu'un bloc
-- reste dans son meuble ou dans son emplacement.
local function outside(minV: Vector3, maxV: Vector3, bMin: Vector3, bMax: Vector3): boolean
	local t = CONTAINS_TOLERANCE
	return minV.X < bMin.X - t
		or minV.Y < bMin.Y - t
		or minV.Z < bMin.Z - t
		or maxV.X > bMax.X + t
		or maxV.Y > bMax.Y + t
		or maxV.Z > bMax.Z + t
end

-- Cette méthode permet de savoir si deux boîtes (coins) se recouvrent lorsque l'on cherche une garniture mal placée.
local function boxesOverlap(aMin: Vector3, aMax: Vector3, bMin: Vector3, bMax: Vector3): boolean
	return overlaps(aMin.X, aMax.X, bMin.X, bMax.X)
		and overlaps(aMin.Y, aMax.Y, bMin.Y, bMax.Y)
		and overlaps(aMin.Z, aMax.Z, bMin.Z, bMax.Z)
end

-- Blocs posés dans une pièce dont on vérifie l'emprise (dedans), et parmi eux ceux qui arrêtent le joueur (portes
-- dégagées, aucun chevauchement, ancrages au sol hors de leur emprise)
local PLACED_KINDS = {
	Prop = true,
	Car = true,
	Lamp = true,
	Anchor = true,
	Fixture = true,
	Decor = true,
	Trunk = true,
	Barrier = true,
	Water = true,
	Corn = true,
	Mist = true,
}
PLACED_KINDS.Rock = true
PLACED_KINDS.Bush = true
PLACED_KINDS.Stump = true
PLACED_KINDS.Landmark = true
local SOLID_KINDS =
	{ Prop = true, Car = true, Trunk = true, Barrier = true, Rock = true, Stump = true, Landmark = true }
local TALL_KINDS = { Trunk = true, Barrier = true }
-- Éléments naturels et repères : posés n'importe où dehors (Shared.Scatter), à cheval sur deux zones au besoin
local NATURAL_KINDS = { Trunk = true, Rock = true, Bush = true, Stump = true, Landmark = true }

-- Cette méthode permet de créer un index spatial de blocs (cases de `cell` studs au sol) lorsque l'on cherche les
-- chevauchements parmi des centaines d'éléments sans tout comparer à tout.
local function spatialIndex(cell: number)
	local index = { cells = {} :: { [number]: { Piece } }, seen = 0 }
	-- Cette méthode permet de parcourir les cases couvertes par une boîte lorsque l'on range ou cherche un bloc.
	local function each(minV: Vector3, maxV: Vector3, fn: (number) -> ())
		for i = math.floor(minV.X / cell), math.floor(maxV.X / cell) do
			for j = math.floor(minV.Z / cell), math.floor(maxV.Z / cell) do
				fn(i * 100003 + j)
			end
		end
	end
	-- Cette méthode permet de ranger un bloc dans les cases de son emprise lorsqu'il vient d'être vérifié.
	function index.add(self, p: Piece, minV: Vector3, maxV: Vector3)
		each(minV, maxV, function(key)
			local list = self.cells[key]
			if not list then
				list = {}
				self.cells[key] = list
			end
			table.insert(list, p)
		end)
	end
	-- Cette méthode permet de lister une fois chacun les blocs rangés près d'une boîte lorsque l'on cherche un chevauchement.
	function index.near(self, minV: Vector3, maxV: Vector3): { Piece }
		local found, mark = {}, {}
		each(minV, maxV, function(key)
			for _, p in self.cells[key] or {} do
				if not mark[p] then
					mark[p] = true
					table.insert(found, p)
				end
			end
		end)
		return found
	end
	return index
end

-- Cette méthode permet de vérifier l'emprise d'un élément naturel (coins minV, maxV) lorsque l'on valide le terrain :
-- dans la limite du terrain, hors de tout bâtiment ; renvoie le problème ou nil.
local function naturalPlacement(layout, minV: Vector3, maxV: Vector3, touching: boolean?): string?
	local b = layout.bounds
	-- Un bloc solide garde l'épaisseur du mur ; une allée ou un ancrage peut venir jusqu'au mur
	local m = if touching then 0 else layout.WALL
	if b and (minV.X < b.x0 - EPS or maxV.X > b.x1 + EPS or minV.Z < b.z0 - EPS or maxV.Z > b.z1 + EPS) then
		return "hors de la limite du terrain"
	end
	for _, room in layout.rooms do
		if
			not room.outdoor
			and room.level <= 0
			and overlaps(minV.X, maxV.X, room.x0 - m, room.x1 + m)
			and overlaps(minV.Z, maxV.Z, room.z0 - m, room.z1 + m)
		then
			return "dans le bâtiment " .. room.id
		end
	end
	return nil
end

-- Cette méthode permet de vérifier les blocs posés dans les pièces (dedans, sans boucher une porte ni se chevaucher,
-- ancrages au sol hors des meubles) lorsque l'on valide la description.
local function checkFurniture(layout, byId, plan, errors: { string })
	local solids = spatialIndex(16)
	local floorAnchors = {}
	local hitboxes = {}
	local colliders = {}
	for _, p in plan.pieces do
		if p.hitbox and p.group then
			hitboxes[p.group] = p
		elseif p.collider and p.group then
			colliders[p.group] = p
		end
	end
	for _, p in plan.pieces do
		if p.kind == "Anchor" and not table.find(p.tags, MapTags.KeySpot) then
			table.insert(floorAnchors, p)
		end
		if p.kind == "Dressing" then
			-- Habillage d'un meuble de la ferme : près de son volume (il peut déborder un peu, sans collision : traverse de
			-- croix, toit de puits, bas d'une roue), et comme lui dans sa pièce (dedans) ou hors des bâtiments (dehors)
			local box = colliders[p.group or ""]
			if not box then
				table.insert(errors, p.name .. " : habillage sans meuble")
			else
				local minV, maxV = HouseGeometry.extent(p)
				local s = HouseGeometry.DRESSING_SLACK
				local bMin = box.center - box.size / 2 - Vector3.new(s.side, s.below, s.side)
				local bMax = box.center + box.size / 2 + Vector3.new(s.side, s.above, s.side)
				if outside(minV, maxV, bMin, bMax) then
					table.insert(errors, string.format("%s/%s : habillage loin de son meuble", box.name, p.name))
				end
				local room = byId[box.room]
				local floor = HouseGeometry.floorY(layout, room.level)
				local low = Vector3.new(minV.X, math.max(minV.Y, floor), minV.Z)
				local problem = if room.outdoor
					then naturalPlacement(layout, low, maxV, true)
					elseif not insideRoom(layout, room, low, maxV) then "sort de " .. room.id
					else nil
				if problem then
					table.insert(errors, string.format("%s/%s : habillage %s", box.name, p.name, problem))
				end
			end
			continue
		end
		if p.kind == "Detail" then
			-- Un bloc d'habillage reste dans le volume de son meuble : les contrôles ci-dessous portent sur ce volume
			local box = hitboxes[p.group or ""]
			if not box then
				table.insert(errors, p.name .. " : bloc d'habillage sans meuble")
			else
				local minV, maxV = HouseGeometry.extent(p)
				local bMin, bMax = box.center - box.size / 2, box.center + box.size / 2
				if outside(minV, maxV, bMin, bMax) then
					table.insert(errors, string.format("%s/%s : déborde de son meuble", box.name, p.name))
				end
			end
			continue
		end
		if not PLACED_KINDS[p.kind] or not p.room then
			continue
		end
		local room = byId[p.room]
		local minV, maxV = HouseGeometry.extent(p)
		-- Élément naturel, meuble ou allée dehors : n'importe où dehors (il peut déborder sur la zone voisine), jamais sur
		-- un bâtiment
		local free = NATURAL_KINDS[p.kind] == true
			or (room.outdoor == true and (p.kind == "Prop" or p.kind == "Decor" or p.kind == "Anchor"))
		if free then
			local problem = naturalPlacement(layout, minV, maxV, p.kind == "Decor" or p.kind == "Anchor")
			if problem then
				table.insert(errors, p.name .. " : " .. problem)
			end
		else
			-- Un tronc ou une barrière dépasse la hauteur d'une zone extérieure : seule son emprise au sol est vérifiée
			local top = if TALL_KINDS[p.kind] then math.min(maxV.Y, HouseGeometry.topY(layout, room)) else maxV.Y
			if not insideRoom(layout, room, minV, Vector3.new(maxV.X, top, maxV.Z)) then
				table.insert(errors, p.name .. " : sort de " .. room.id)
			end
		end
		if not SOLID_KINDS[p.kind] then
			continue
		end
		for _, door in blockedDoors(layout, room, minV, maxV, free) do
			table.insert(errors, p.name .. " : bouche la porte " .. door)
		end
		for _, other in solids:near(minV, maxV) do
			if not (other.group ~= nil and other.group == p.group) and piecesOverlap(p, other) then
				table.insert(errors, p.name .. " chevauche " .. other.name)
			end
		end
		solids:add(p, minV, maxV)
	end
	-- Apparitions, carrelage mouillé et sortie : au sol, hors des meubles (on doit pouvoir s'y tenir)
	for _, anchor in floorAnchors do
		local minV, maxV = HouseGeometry.extent(anchor)
		for _, solid in solids:near(minV, maxV) do
			if piecesOverlap(anchor, solid) then
				table.insert(errors, anchor.name .. " est dans " .. solid.name)
			end
		end
	end
end

-- Blocs qu'une garniture ne doit pas traverser : meubles, voiture, lampes, fenêtres, murs et escaliers
local CLUTTER_BLOCKERS = {
	Prop = true,
	Car = true,
	Lamp = true,
	Fixture = true,
	Window = true,
	Wall = true,
	Partition = true,
	Step = true,
	Landing = true,
	DoorLeaf = true,
}

-- Cette méthode permet de vérifier les garnitures (#38) lorsque l'on valide la description : chaque objet reste dans son
-- emplacement, l'emplacement reste dans la pièce sans boucher de porte, sans traverser un meuble, un mur, une fenêtre
-- ou une autre garniture, sans couvrir un emplacement de clés ni un ancrage au sol ; au sol, une marche de haut au
-- plus (sans collision, il ne doit rien cacher qu'on enjambe) ; au mur, une faible épaisseur.
local function checkClutter(layout, byId, plan, errors: { string })
	local blockers = {}
	for _, p in plan.pieces do
		if CLUTTER_BLOCKERS[p.kind] then
			local minV, maxV = HouseGeometry.extent(p)
			table.insert(blockers, { name = p.name, room = p.room, min = minV, max = maxV })
		elseif p.kind == "Anchor" then
			local keySpot = table.find(p.tags, MapTags.KeySpot) ~= nil
			local lift = if keySpot then HouseGeometry.KEY_SPOT_CLEARANCE else HouseGeometry.FLOOR_ANCHOR_CLEARANCE
			local minV, maxV = HouseGeometry.extent(p)
			table.insert(blockers, { name = p.name, min = minV, max = maxV + Vector3.new(0, lift, 0), anchor = true })
		end
	end
	local counts = {}
	for _, p in plan.pieces do
		if p.kind == "Clutter" then
			local g = plan.groups[p.group]
			counts[p.group] = (counts[p.group] or 0) + 1
			local minV, maxV = HouseGeometry.extent(p)
			if outside(minV, maxV, g.box.min, g.box.max) then
				table.insert(errors, string.format("%s/%s : déborde de son emplacement", p.group, p.name))
			end
		end
	end
	local placed = {}
	for _, c in layout.clutter or {} do
		local g = plan.groups[c.id]
		if not g then
			continue
		end
		local room = byId[g.room]
		local minV, maxV = g.box.min, g.box.max
		if not counts[c.id] then
			table.insert(errors, c.id .. " : garniture vide (" .. c.set .. ")")
		end
		if not insideRoom(layout, room, minV, maxV) then
			table.insert(errors, c.id .. " : sort de " .. room.id)
		end
		for _, door in blockedDoors(layout, room, minV, maxV) do
			table.insert(errors, c.id .. " : bouche la porte " .. door)
		end
		for _, b in blockers do
			if boxesOverlap(minV, maxV, b.min, b.max) then
				local verb = if b.anchor then " couvre " else " chevauche "
				table.insert(errors, c.id .. verb .. b.name)
			end
		end
		for _, other in placed do
			if boxesOverlap(minV, maxV, other.min, other.max) then
				table.insert(errors, c.id .. " chevauche " .. other.id)
			end
		end
		table.insert(placed, { id = c.id, min = minV, max = maxV })
		if g.support == "Floor" and maxV.Y - minV.Y > layout.STEP_RISE + EPS then
			table.insert(errors, c.id .. " : garniture au sol plus haute qu'une marche")
		end
		if g.support == "Wall" and c.size[3] > HouseGeometry.WALL_CLUTTER_DEPTH + EPS then
			table.insert(errors, c.id .. " : garniture murale trop épaisse")
		end
	end
end

-- Cette méthode permet de vérifier les passages dehors lorsque l'on valide la description : un bord libre entre deux
-- zones garde une largeur de porte sans meuble, et aucun meuble de jardin ne sert de marchepied vers un lampadaire.
local function checkOutdoorPassages(layout, byId, plan, errors: { string })
	local solids = {}
	local steps = {} -- blocs sur lesquels on peut monter (marchepied) : pas un tronc ni une barrière
	for _, p in plan.pieces do
		if SOLID_KINDS[p.kind] and p.room and byId[p.room].outdoor then
			table.insert(solids, p)
			if p.kind == "Prop" or p.kind == "Car" then
				table.insert(steps, p)
			end
		end
	end
	for _, link in HouseGeometry.outdoorLinks(layout) do
		-- Intervalles bouchés le long du bord, sur 3 studs de part et d'autre
		local blocked = {}
		for _, p in solids do
			-- Un élément naturel peut déborder de sa zone : tout bloc dehors qui touche la bande du passage compte
			if p.room ~= link.a and p.room ~= link.b and not NATURAL_KINDS[p.kind] and p.kind ~= "Prop" then
				continue
			end
			local minV, maxV = HouseGeometry.extent(p)
			local across0, across1 =
				if link.along == "X" then minV.Z else minV.X, if link.along == "X" then maxV.Z else maxV.X
			if overlaps(across0, across1, link.line - 3, link.line + 3) then
				local a0 = if link.along == "X" then minV.X else minV.Z
				local a1 = if link.along == "X" then maxV.X else maxV.Z
				if overlaps(a0, a1, link.u0, link.u1) then
					table.insert(blocked, { u0 = math.max(a0, link.u0), u1 = math.min(a1, link.u1), y0 = 0, y1 = 1 })
				end
			end
		end
		local free = HouseGeometry.splitWall(link.u0, link.u1, 0, 1, blocked)
		local widest = 0
		for _, r in free do
			if r.y0 == 0 and r.y1 == 1 then
				widest = math.max(widest, r.u1 - r.u0)
			end
		end
		if widest < layout.DOOR_WIDTH - EPS then
			table.insert(errors, string.format("passage %s ↔ %s bouché par un meuble", link.a, link.b))
		end
	end
	for _, lamp in layout.lamps do
		local style = HouseGeometry.LAMP_STYLES[lamp.kind or "Ceiling"]
		if not (style and style.pole) then
			continue
		end
		local poleTop = HouseGeometry.floorY(layout, byId[lamp.room].level) + style.height - style.size.Y / 2
		for _, p in steps do
			local minV, maxV = p.center - p.size / 2, p.center + p.size / 2
			local dx = math.max(minV.X - lamp.x, lamp.x - maxV.X, 0)
			local dz = math.max(minV.Z - lamp.z, lamp.z - maxV.Z, 0)
			if
				p.name ~= lamp.id .. "Pole"
				and dx * dx + dz * dz < 36
				and maxV.Y + HouseGeometry.JUMP_REACH > poleTop
			then
				table.insert(errors, p.name .. " : marchepied vers le lampadaire " .. lamp.id)
			end
		end
	end
end

-- Cette méthode permet de vérifier les lampes (pièces éclairées seulement, au moins une par pièce éclairée) lorsque
-- l'on valide la description.
local function checkLamps(layout, byId, errors: { string })
	local count = {}
	for _, lamp in layout.lamps do
		local room = byId[lamp.room]
		if not room then
			table.insert(errors, lamp.id .. " : pièce inconnue " .. tostring(lamp.room))
		elseif not room.lit then
			table.insert(errors, lamp.id .. " : lampe dans une zone sombre (" .. room.id .. ")")
		else
			count[room.id] = (count[room.id] or 0) + 1
		end
	end
	for _, room in layout.rooms do
		if room.lit and not count[room.id] then
			table.insert(errors, room.id .. " : pièce éclairée sans lampe")
		end
	end
end

-- Éléments du terrain : arbre, rocher, buisson, souche et repère posés en un point (x, z), les autres sur un rectangle
-- (x0..x1, z0..z1)
local FEATURE_KINDS = {
	Tree = "point",
	DeadTree = "point",
	Rock = "point",
	Bush = "point",
	Stump = "point",
	Silo = "point",
	Windmill = "point",
	Corn = "rect",
	Water = "rect",
	Mist = "rect",
}

-- Cette méthode permet de savoir si une valeur est un nombre strictement positif lorsque l'on valide une taille.
local function positive(v: any): boolean
	return type(v) == "number" and v > 0
end

-- Tailles attendues par type d'élément : rocher { x, hauteur, z }, souche { diamètre, hauteur }, buisson et silo
local FEATURE_SIZES: { [string]: (any) -> boolean } = {
	Rock = function(f)
		return type(f.size) == "table" and positive(f.size[1]) and positive(f.size[2]) and positive(f.size[3])
	end,
	Stump = function(f)
		return type(f.size) == "table" and positive(f.size[1]) and positive(f.size[2])
	end,
	Bush = function(f)
		return positive(f.size)
	end,
	Silo = function(f)
		return positive(f.radius) and positive(f.height)
	end,
}

-- Pente la plus forte permise pour une butte (Humanoid.MaxSlopeAngle vaut 89° ; marge pour le pathfinding et le confort)
HouseGeometry.MAX_HILL_SLOPE = 30

-- Cette méthode permet de savoir si l'on peut monter sur un meuble extérieur lorsque l'on vérifie qu'il ne sert pas de
-- marchepied : on y saute depuis le sol (sommet à portée de saut), ou depuis un meuble, un rocher ou une souche plus bas
-- posé contre lui (à moins de 3 studs).
local function climbable(layout, prop): boolean
	local top = (prop.y or 0) + prop.size[2]
	if top <= HouseGeometry.JUMP_REACH then
		return true
	end
	-- Cette méthode permet de savoir si un élément d'emprise (x, z, demi-côtés hx, hz) et de sommet h sert de marche.
	local function step(x: number, z: number, hx: number, hz: number, h: number): boolean
		local dx = math.max(math.abs(x - prop.x) - hx - prop.size[1] / 2, 0)
		local dz = math.max(math.abs(z - prop.z) - hz - prop.size[3] / 2, 0)
		return h < top and h + HouseGeometry.JUMP_REACH >= top and dx * dx + dz * dz < 9
	end
	for _, other in layout.props do
		if
			other ~= prop
			and step(other.x, other.z, other.size[1] / 2, other.size[3] / 2, (other.y or 0) + other.size[2])
		then
			return true
		end
	end
	for _, f in layout.features or {} do
		if (f.kind == "Rock" or f.kind == "Stump") and type(f.size) == "table" then
			local reach = if f.kind == "Rock" then math.sqrt(f.size[1] ^ 2 + f.size[3] ^ 2) / 2 else f.size[1] / 2
			local h = (f.y or 0) + f.size[2] - HouseGeometry.SINK
			if step(f.x, f.z, reach, reach, h) then
				return true
			end
		end
	end
	-- Véhicule de fuite : toit de la cabine à 7,5 studs environ
	local car = layout.car
	if car and step(car.x, car.z, 7.5, 3.5, HouseGeometry.CAR_TOP) then
		return true
	end
	return false
end

-- Cette méthode permet de savoir si un grand élément extérieur (centre x, z, demi-emprises hx, hz) est trop près d'une
-- clôture (bord du terrain) ou d'un bâtiment lorsque l'on vérifie qu'on ne peut pas sauter de son sommet par-dessus
-- la clôture ou sur un toit.
local function tallTooClose(layout, x: number, z: number, hx: number, hz: number): boolean
	local gap = HouseGeometry.TALL_CLEARANCE
	local b = layout.bounds
	if b and (x - hx - b.x0 < gap or b.x1 - (x + hx) < gap or z - hz - b.z0 < gap or b.z1 - (z + hz) < gap) then
		return true
	end
	for _, room in layout.rooms do
		if not room.outdoor and room.level <= 0 then
			local dx = math.max(room.x0 - (x + hx), (x - hx) - room.x1, 0)
			local dz = math.max(room.z0 - (z + hz), (z - hz) - room.z1, 0)
			if dx * dx + dz * dz < gap * gap then
				return true
			end
		end
	end
	return false
end

-- Cette méthode permet de savoir si un élément décrit un rectangle non vide lorsque l'on valide le terrain.
local function validRect(f): boolean
	return type(f.x0) == "number"
		and type(f.x1) == "number"
		and type(f.z0) == "number"
		and type(f.z1) == "number"
		and f.x1 > f.x0
		and f.z1 > f.z0
end

-- Cette méthode permet de vérifier les types (lampe, ancrage, piège, tag de meuble) lorsque l'on valide la
-- description : un type inconnu ferait échouer la construction ou perdrait un tag sans bruit.
local function checkKinds(layout, errors: { string })
	local byId = HouseGeometry.roomsById(layout)
	for _, lamp in layout.lamps do
		local style = HouseGeometry.LAMP_STYLES[lamp.kind or "Ceiling"]
		if not style then
			table.insert(errors, lamp.id .. " : type de lampe inconnu " .. tostring(lamp.kind))
		elseif byId[lamp.room] and byId[lamp.room].outdoor and not style.height then
			table.insert(errors, lamp.id .. " : lampe de plafond dehors")
		end
	end
	for _, f in layout.features or {} do
		local room = byId[f.room]
		if not FEATURE_KINDS[f.kind] then
			table.insert(errors, tostring(f.id) .. " : type d'élément du terrain inconnu " .. tostring(f.kind))
		elseif not room then
			table.insert(errors, tostring(f.id) .. " : pièce inconnue " .. tostring(f.room))
		elseif not room.outdoor then
			table.insert(errors, tostring(f.id) .. " : élément du terrain hors d'une zone extérieure")
		elseif FEATURE_KINDS[f.kind] == "point" and (type(f.x) ~= "number" or type(f.z) ~= "number") then
			table.insert(errors, tostring(f.id) .. " : position x, z absente")
		elseif FEATURE_KINDS[f.kind] == "rect" and not validRect(f) then
			table.insert(errors, tostring(f.id) .. " : rectangle x0..x1, z0..z1 absent ou vide")
		elseif FEATURE_SIZES[f.kind] and not FEATURE_SIZES[f.kind](f) then
			table.insert(errors, tostring(f.id) .. " : taille absente ou invalide (" .. f.kind .. ")")
		end
	end
	-- Un rocher ou une souche au cœur d'un buisson (sans collision) serait un obstacle invisible
	for _, f in layout.features or {} do
		if (f.kind == "Rock" or f.kind == "Stump") and type(f.x) == "number" then
			for _, b in layout.features do
				if b.kind == "Bush" and positive(b.size) and (f.x - b.x) ^ 2 + (f.z - b.z) ^ 2 < (b.size / 2) ^ 2 then
					table.insert(errors, tostring(f.id) .. " : caché dans le buisson " .. tostring(b.id))
				end
			end
		end
	end
	for _, hill in layout.hills or {} do
		if HouseGeometry.hillSlope(hill) > HouseGeometry.MAX_HILL_SLOPE then
			table.insert(
				errors,
				string.format(
					"%s : pente de %.0f° (à pied : %d° au plus)",
					hill.id,
					HouseGeometry.hillSlope(hill),
					HouseGeometry.MAX_HILL_SLOPE
				)
			)
		end
	end
	-- Cette méthode permet de signaler une teinte inconnue lorsque l'on valide un meuble, un décor ou une zone.
	local function checkTint(id: string, tint: string?)
		if tint and not table.find(HouseGeometry.TINTS, tint) then
			table.insert(errors, id .. " : teinte inconnue " .. tostring(tint))
		end
	end
	for _, room in layout.rooms do
		checkTint(room.id, room.ground)
	end
	for _, prop in layout.props do
		checkTint(prop.id, prop.tint)
	end
	for _, d in layout.decor or {} do
		checkTint(tostring(d.id), d.tint)
	end
	if layout.car.shape and layout.car.shape ~= "Van" then
		table.insert(errors, layout.car.id .. " : forme de véhicule inconnue " .. tostring(layout.car.shape))
	end
	for _, s in layout.scenery or {} do
		if
			s.kind == "Forest" and (s.x1 - s.x0 < HouseGeometry.TREE.crown or s.z1 - s.z0 < HouseGeometry.TREE.crown)
		then
			table.insert(errors, tostring(s.id) .. " : forêt plus étroite qu'un houppier")
		end
		if s.kind ~= "Street" and s.kind ~= "Lawn" and s.kind ~= "Forest" then
			table.insert(errors, tostring(s.id) .. " : type de décor inconnu " .. tostring(s.kind))
		end
		for _, room in layout.rooms do
			if
				HouseGeometry.spansLevel(room, s.level or 0)
				and overlaps(s.x0, s.x1, room.x0, room.x1)
				and overlaps(s.z0, s.z1, room.z0, room.z1)
			then
				table.insert(errors, tostring(s.id) .. " : décor posé sur la carte (" .. room.id .. ")")
			end
		end
	end
	for _, anchor in layout.anchors do
		if not ANCHOR_TAGS[anchor.kind] then
			table.insert(errors, anchor.id .. " : type d'ancrage inconnu " .. tostring(anchor.kind))
		elseif anchor.kind == "TippingPoint" and not MapTags.TippingKinds[anchor.tipping or ""] then
			table.insert(errors, anchor.id .. " : type de point de bascule inconnu " .. tostring(anchor.tipping))
		end
	end
	for _, prop in layout.props do
		if prop.trap and not MapTags.TrapKinds[prop.trap] then
			table.insert(errors, prop.id .. " : type de piège inconnu " .. tostring(prop.trap))
		end
		if prop.tag and type(MapTags[prop.tag]) ~= "string" then
			table.insert(errors, prop.id .. " : tag inconnu " .. tostring(prop.tag))
		end
		if prop.style and not HouseStyle.furniture[prop.style] then
			table.insert(errors, prop.id .. " : style de meuble inconnu " .. tostring(prop.style))
		end
		if prop.facing and not table.find(HouseGeometry.FACINGS, prop.facing) then
			table.insert(errors, prop.id .. " : orientation inconnue " .. tostring(prop.facing))
		end
		local room = byId[prop.room]
		if
			room
			and room.outdoor
			and (prop.y or 0) + prop.size[2] + HouseGeometry.JUMP_REACH > layout.FENCE_HEIGHT - EPS
			and climbable(layout, prop)
			and tallTooClose(layout, prop.x, prop.z, prop.size[1] / 2, prop.size[3] / 2)
		then
			table.insert(
				errors,
				prop.id .. " : meuble extérieur assez haut pour franchir la clôture ou monter sur un toit"
			)
		end
	end
	for _, f in layout.features or {} do
		if
			f.kind == "Rock"
			and type(f.size) == "table"
			and (f.y or 0) + f.size[2] - HouseGeometry.SINK + HouseGeometry.JUMP_REACH > layout.FENCE_HEIGHT - EPS
		then
			-- Rocher tourné : sa plus grande demi-diagonale sert d'emprise
			local reach = math.sqrt(f.size[1] ^ 2 + f.size[3] ^ 2) / 2
			if tallTooClose(layout, f.x, f.z, reach, reach) then
				table.insert(errors, f.id .. " : rocher assez haut pour franchir la clôture ou monter sur un toit")
			end
		end
	end
	local props = {}
	for _, prop in layout.props do
		props[prop.id] = prop
	end
	for _, c in layout.clutter or {} do
		if not HouseStyle.clutter[c.set] then
			table.insert(errors, tostring(c.id) .. " : garniture inconnue " .. tostring(c.set))
		end
		if c.on then
			local prop = props[c.on]
			if not prop then
				table.insert(errors, tostring(c.id) .. " : meuble inconnu " .. tostring(c.on))
			elseif prop.trap then
				-- Un piège fait tomber le meuble : ce qui est posé dessus resterait en l'air
				table.insert(errors, tostring(c.id) .. " : posée sur un candidat de piège (" .. prop.id .. ")")
			end
		else
			if not byId[c.room] then
				table.insert(errors, tostring(c.id) .. " : pièce inconnue " .. tostring(c.room))
			end
			if type(c.size) ~= "table" then
				table.insert(errors, tostring(c.id) .. " : garniture sans taille")
			end
			if c.wall and (not table.find(HouseGeometry.FACINGS, c.wall) or type(c.at) ~= "number") then
				table.insert(errors, tostring(c.id) .. " : mur inconnu ou position le long du mur absente")
			end
		end
		if c.facing and not table.find(HouseGeometry.FACINGS, c.facing) then
			table.insert(errors, tostring(c.id) .. " : orientation inconnue " .. tostring(c.facing))
		end
	end
end

-- Cette méthode permet de vérifier que toute la carte tient dans la limite du terrain et que le décor reste dehors
-- lorsque l'on valide la description.
local function checkBounds(layout, errors: { string })
	local b = layout.bounds
	if not b then
		return
	end
	for _, room in layout.rooms do
		if room.x0 < b.x0 - EPS or room.x1 > b.x1 + EPS or room.z0 < b.z0 - EPS or room.z1 > b.z1 + EPS then
			table.insert(errors, room.id .. " : hors de la limite du terrain")
		end
	end
	for _, s in layout.scenery or {} do
		if overlaps(s.x0, s.x1, b.x0, b.x1) and overlaps(s.z0, s.z1, b.z0, b.z1) then
			table.insert(errors, tostring(s.id) .. " : décor dans la limite du terrain")
		end
	end
end

-- Cette méthode permet de vérifier que bâtiments, meubles, ancrages, lampes, véhicule, décors au sol, maïs et eau sont
-- posés à plat, hors des buttes, lorsque l'on valide la description (seuls les éléments naturels et les repères
-- suivent le relief, par leur champ y).
local function checkGround(layout, errors: { string })
	if not layout.hills or #layout.hills == 0 then
		return
	end
	-- Cette méthode permet de signaler un rectangle au sol qui touche une butte lorsque l'on vérifie un élément posé à plat.
	local function flat(id: string, x0: number, x1: number, z0: number, z1: number)
		for _, hill in layout.hills do
			local dx = math.max(x0 - hill.x, hill.x - x1, 0)
			local dz = math.max(z0 - hill.z, hill.z - z1, 0)
			if dx * dx + dz * dz < hill.radius * hill.radius then
				table.insert(errors, id .. " : posé sur la butte " .. hill.id .. " (il faut un sol plat)")
				return
			end
		end
	end
	for _, room in layout.rooms do
		if not room.outdoor then
			flat(room.id, room.x0, room.x1, room.z0, room.z1)
		end
	end
	for _, prop in layout.props do
		flat(
			prop.id,
			prop.x - prop.size[1] / 2,
			prop.x + prop.size[1] / 2,
			prop.z - prop.size[3] / 2,
			prop.z + prop.size[3] / 2
		)
	end
	for _, list in { layout.anchors, layout.lamps, { layout.car } } do
		for _, a in list do
			flat(a.id, a.x - 1, a.x + 1, a.z - 1, a.z + 1)
		end
	end
	for _, d in layout.decor or {} do
		flat(d.id, d.x - d.size[1] / 2, d.x + d.size[1] / 2, d.z - d.size[2] / 2, d.z + d.size[2] / 2)
	end
	for _, f in layout.features or {} do
		if FEATURE_KINDS[f.kind] == "rect" and validRect(f) then
			flat(f.id, f.x0, f.x1, f.z0, f.z1)
		end
	end
end

-- Cette méthode permet de vérifier l'habillage décrit (famille connue pour chaque bâtiment, habillage connu pour chaque
-- meuble, jamais un style et un habillage à la fois) lorsque l'on valide la description.
local function checkStyle(layout, errors: { string })
	local families = layout.style and layout.style.families or {}
	for _, room in layout.rooms do
		if room.family and not families[room.family] then
			table.insert(errors, room.id .. " : famille de bâtiment inconnue " .. tostring(room.family))
		end
	end
	for _, prop in layout.props do
		if prop.dress and not HouseGeometry.dressing(layout, prop.dress) then
			table.insert(errors, prop.id .. " : habillage inconnu " .. tostring(prop.dress))
		elseif prop.dress and prop.style then
			table.insert(errors, prop.id .. " : style et habillage à la fois")
		end
	end
end

-- Cette méthode permet de vérifier que deux blocs d'une même pièce ne portent pas le même nom lorsque l'on valide la
-- description (un FindFirstChild par nom doit trouver le bon bloc).
local function checkNames(plan, errors: { string })
	local seen = {}
	for _, p in plan.pieces do
		local key = (p.group or p.room or "") .. "/" .. p.name
		if seen[key] then
			table.insert(errors, "nom de bloc en double : " .. key)
		end
		seen[key] = true
	end
end

-- Cette méthode permet de relever les incohérences de la description lorsque les tests ou le générateur la vérifient ;
-- renvoie les erreurs (vide = constructible et praticable) et le plan calculé, ou nil s'il est incalculable.
function HouseGeometry.validate(layout): ({ string }, any)
	local errors: { string } = {}
	for _, key in { "rooms", "doors", "lamps", "props", "anchors", "car" } do
		if type(layout[key]) ~= "table" then
			table.insert(errors, "description sans " .. key)
		end
	end
	if #errors > 0 then
		return errors, nil
	end
	local byId = HouseGeometry.roomsById(layout)
	checkRooms(layout, errors)
	checkDoors(layout, byId, errors)
	checkKinds(layout, errors)
	checkStyle(layout, errors)
	for _, list in { layout.lamps, layout.props, layout.anchors, { layout.car } } do
		for _, item in list do
			if not byId[item.room] then
				table.insert(errors, tostring(item.id) .. " : pièce inconnue " .. tostring(item.room))
			end
		end
	end
	if #errors > 0 then
		return errors, nil
	end
	checkStairs(layout, errors)
	checkLamps(layout, byId, errors)
	local plan = HouseGeometry.build(layout)
	for _, problem in plan.problems do
		table.insert(errors, problem)
	end
	checkNames(plan, errors)
	for _, p in plan.pieces do
		if p.surface and not HouseStyle.surfaces[p.surface] then
			table.insert(errors, p.name .. " : surface inconnue " .. p.surface)
		end
	end
	checkFurniture(layout, byId, plan, errors)
	checkClutter(layout, byId, plan, errors)
	checkOutdoorPassages(layout, byId, plan, errors)
	checkBounds(layout, errors)
	checkGround(layout, errors)
	local reachable = HouseGeometry.reachableRooms(layout, layout.rooms[1].id)
	for _, room in layout.rooms do
		if not reachable[room.id] then
			table.insert(errors, room.id .. " : inaccessible depuis " .. layout.rooms[1].id)
		end
	end
	return errors, plan
end

return HouseGeometry
