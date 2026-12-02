-- Description pure de la carte v2 : une ferme isolée, la nuit, en blocs gris (docs/design.md « Première carte v2 »),
-- disposée selon les règles des cartes du genre (docs/carte-regles.md, #159). Même schéma que la maison v1
-- (tests/fixtures/HouseLayout.luau) : pièces et zones extérieures, portes, lampes, meubles, ancrages, plus le terrain
-- (arbres, rochers, buissons, souches, maïs, eau, brume, buttes, repères). Shared.HouseGeometry en tire des blocs,
-- Server.HouseBuilder les construit ; rien n'est gardé dans Studio.
-- Repère, en studs : x vers l'est, z vers le nord, y vers le haut ; un niveau fait 12 studs, dalle comprise.
--
-- Plan (z vers le haut du schéma ; portail au sud-est, lisière des apparitions au nord) :
--   z 236..340 : [Butte du moulin 0..120 ][Lisière nord, grange 120..256       ][Étang, silo, cabane 256..340]
--   z 132..236 : [Maïs 0..60][Étable 60..96][Cour 96..264 : camionnette, maison du commis][Hangar 264..340]
--   z  64..132 : [Bergerie 0..104          ][Corps de ferme 104..200][Charretterie, atelier 200..340   ]
--   z   0.. 64 : [Pré du sud, butte, mare 0..112][Potager, poulailler 112..200][Entrée : grenier, porcherie 200..340]
-- Les zones extérieures sont des régions nommées, découpées automatiquement en rectangles autour des bâtiments
-- (outdoorPieces) ; les portes vers le dehors sont résolues vers la zone qui les borde. Les éléments naturels sont
-- posés par Shared.Scatter (graine fixe : même carte à chaque construction).
local FarmStyle = require(script.Parent.FarmStyle)
local HouseGeometry = require(script.Parent.HouseGeometry)
local Scatter = require(script.Parent.Scatter)

local FarmLayout = {}

-- Habillage (#165, Shared.FarmStyle) : familles de bâtiments, sols, nature, meubles. Les données d'apparence de cette
-- description (family des pièces, roofs, dress des meubles) ne déplacent rien : emprises, portes et passages restent
-- ceux de #159.
FarmLayout.style = FarmStyle

FarmLayout.LEVEL_HEIGHT = 12 -- d'un sol au suivant, dalle comprise
FarmLayout.SLAB = 1 -- épaisseur des dalles (sol, plafond)
FarmLayout.WALL = 0.5 -- épaisseur de mur posée par chaque pièce
FarmLayout.DOOR_WIDTH = 5
FarmLayout.DOOR_HEIGHT = 8
-- Clôture du domaine : plus haute qu'un saut depuis un meuble extérieur proche (4 studs au plus)
FarmLayout.FENCE_HEIGHT = 12
-- Limite du terrain : un mur invisible de cette hauteur l'entoure
FarmLayout.bounds = { x0 = 0, x1 = 340, z0 = 0, z1 = 340, height = 60 }
-- Escaliers tournants : mêmes réglages que la maison v1
FarmLayout.STEP_RISE = 1
FarmLayout.STEP_DEPTH = 1.5
FarmLayout.HALF_LANDING = 5
FarmLayout.LANE_GAP = 1
FarmLayout.RAILING = 3

FarmLayout.levels = { [0] = "Rez-de-chaussée", [1] = "Étage" }

-- Circuits électriques (disjoncteur de la v1, gardé tant que Server.LightService le lit)
FarmLayout.wings = {
	House = "Corps de ferme",
	Farm = "Cour et dépendances",
}

-- Relief : buttes en cloche (HouseGeometry.groundHeight), construites en Terrain par Server.HouseBuilder. Elles
-- coupent les vues longues de la butte du moulin vers la cour et du pré du sud vers l'entrée (règle 13).
FarmLayout.hills = {
	{ id = "MillHill", x = 42, z = 296, radius = 38, height = 11 },
	{ id = "MeadowHill", x = 46, z = 34, radius = 30, height = 8 },
}

-- Camionnette de fuite, au centre de la carte (cour), capot vers l'est
local CAR = { x = 176, z = 190 }

---------------------------------------------------------------------------------------------------------------------
-- Bâtiments (pièces intérieures)
---------------------------------------------------------------------------------------------------------------------

-- Cette méthode permet de décrire une pièce d'un bâtiment lorsque l'on pose les bâtiments.
local function indoor(
	id: string,
	name: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	extra: { [string]: any }?
)
	local room: { [string]: any } = {
		id = id,
		name = name,
		level = 0,
		x0 = x0,
		x1 = x1,
		z0 = z0,
		z1 = z1,
		wing = "Farm",
		lit = false,
	}
	local fields: { [string]: any } = extra or {}
	for key, value in fields do
		room[key] = value
	end
	return room
end

local HOUSE = { wing = "House", family = "Farmhouse" }
-- Cette méthode permet d'ajouter des champs à une table d'options lorsque plusieurs pièces partagent les mêmes.
local function with(base: { [string]: any }, extra: { [string]: any }): { [string]: any }
	local t = table.clone(base)
	for key, value in extra do
		t[key] = value
	end
	return t
end

-- Familles des bâtiments (habillage, Shared.FarmStyle)
local BARN = { family = "Barn" }
local STABLE = { family = "Stable" }
local BUNK = { roof = true, family = "Bunkhouse" }

local INDOOR = {
	-- Corps de ferme (x 120..184, z 84..132), rez-de-chaussée : salle commune, séjour, couloir, cellier, escalier,
	-- arrière-cuisine de plain-pied sous son propre toit
	indoor("Common", "Salle commune", 120, 152, 84, 108, with(HOUSE, { lit = true })),
	indoor("Parlour", "Séjour", 120, 152, 108, 132, HOUSE),
	indoor("Hall", "Couloir", 152, 184, 84, 98, HOUSE),
	indoor("Pantry", "Cellier", 152, 166, 98, 132, HOUSE),
	indoor("Stairs", "Escalier", 166, 184, 98, 118, with(HOUSE, { levels = 2, roof = true, stairs = "South" })),
	indoor("Scullery", "Arrière-cuisine", 166, 184, 118, 132, with(HOUSE, { roof = true })),
	-- Corps de ferme, étage
	indoor("Landing", "Palier", 152, 184, 84, 98, with(HOUSE, { level = 1, roof = true })),
	indoor("BedroomSouth", "Chambre sud", 120, 152, 84, 108, with(HOUSE, { level = 1, roof = true })),
	indoor("BedroomNorth", "Chambre nord", 120, 152, 108, 132, with(HOUSE, { level = 1, roof = true })),
	indoor("Storeroom", "Réserve à grain", 152, 166, 98, 132, with(HOUSE, { level = 1, roof = true })),

	-- Grange (x 136..236, z 236..296) : nef sur deux niveaux, remise sous une mezzanine, sellerie, escalier
	indoor("Nave", "Grange", 136, 200, 236, 296, { lit = true, levels = 2, roof = true, family = "Barn" }),
	indoor("Bays", "Remise à foin", 200, 236, 236, 272, BARN),
	indoor("Mezzanine", "Mezzanine", 200, 236, 236, 272, with(BARN, { level = 1, roof = true })),
	indoor("Tack", "Sellerie", 200, 220, 272, 296, with(BARN, { roof = true })),
	indoor(
		"BarnStairs",
		"Escalier de la grange",
		220,
		236,
		272,
		296,
		with(BARN, { levels = 2, roof = true, stairs = "South" })
	),

	-- Étable (x 60..96, z 132..236) : salle haute, cases sous le fenil, laiterie, escalier du fenil
	indoor("StableHall", "Étable", 60, 96, 132, 172, with(STABLE, { levels = 2, roof = true })),
	indoor("Stalls", "Cases de l'étable", 60, 96, 172, 216, STABLE),
	indoor("Loft", "Fenil", 60, 96, 172, 216, with(STABLE, { level = 1, roof = true })),
	indoor(
		"StableStairs",
		"Escalier du fenil",
		60,
		76,
		216,
		236,
		with(STABLE, { levels = 2, roof = true, stairs = "South" })
	),
	indoor("Dairy", "Laiterie", 76, 96, 216, 236, with(STABLE, { roof = true })),

	-- Maison du commis (x 204..240, z 144..176), dans la cour : cuisine, dortoir, lavoir
	indoor("BunkKitchen", "Cuisine du commis", 204, 222, 144, 176, BUNK),
	indoor("Bunkroom", "Dortoir", 222, 244, 144, 162, BUNK),
	indoor("Washroom", "Lavoir", 222, 244, 162, 176, BUNK),

	-- Hangar à machines, ouvert côté cour
	indoor("Hangar", "Hangar", 264, 332, 146, 202, { roof = true, family = "Hangar" }),
	-- Atelier et sa remise à outils
	indoor("Workshop", "Atelier", 276, 308, 72, 112, { roof = true, family = "Workshop" }),
	indoor("ToolShed", "Remise à outils", 308, 324, 72, 112, { roof = true, family = "ToolShed" }),
	-- Charretterie : abri ouvert au sud
	indoor("CartShed", "Charretterie", 210, 254, 96, 122, { roof = true, family = "Shed" }),
	-- Bergerie : grande salle, enclos intérieurs
	indoor("Sheepfold", "Bergerie", 8, 72, 72, 116, { roof = true, family = "Sheepfold" }),
	-- Grenier à grain, porcherie, poulailler, cabane de l'étang
	indoor("Granary", "Grenier", 212, 252, 32, 64, { roof = true, family = "Granary" }),
	indoor("Pigsty", "Porcherie", 288, 330, 16, 48, { roof = true, family = "Pigsty" }),
	indoor("Henhouse", "Poulailler", 150, 184, 42, 64, { roof = true, family = "Henhouse" }),
	indoor("Cabin", "Cabane", 290, 318, 312, 332, { roof = true, family = "Cabin" }),
}

-- Toits (habillage, #165 ; Shared.Envelope) : chaque pièce du haut est sous un toit, qui couvre le rectangle de ses
-- pièces et se pose sur leur plus haute dalle (rehausse de façade au-dessus d'une pièce plus basse). ridge : sens du
-- faîtage ; shape : Gable (deux pans, pitch en degrés), Gambrel (toit brisé de grange : pente basse sur lowerRun studs,
-- puis pente haute), LeanTo (appentis, bas du côté fall). Les toits ne gênent ni le passage ni l'escalade, mais ils
-- cachent les repères hauts : pentes douces sur les bâtiments bas (charretterie, hangar), pour garder silo ou moulin
-- en vue depuis plus de 35 % des points dehors (lune run tools/house-report).
FarmLayout.roofs = {
	{
		id = "FarmhouseRoof",
		family = "Farmhouse",
		rooms = { "BedroomSouth", "BedroomNorth", "Landing", "Storeroom", "Stairs", "Scullery" },
		ridge = "X",
		shape = "Gable",
		pitch = 30,
		chimney = true,
	},
	{
		id = "BarnRoof",
		family = "Barn",
		rooms = { "Nave" },
		ridge = "Z",
		shape = "Gambrel",
		gambrel = { lowerRun = 7, lower = 56, upper = 22 },
		cupola = true,
	},
	{
		id = "BarnAisleRoof",
		family = "Barn",
		rooms = { "Mezzanine", "Tack", "BarnStairs" },
		ridge = "Z",
		shape = "Gable",
		pitch = 30,
	},
	{
		id = "StableRoof",
		family = "Stable",
		rooms = { "StableHall", "Loft", "StableStairs", "Dairy" },
		ridge = "Z",
		shape = "Gable",
		pitch = 38,
	},
	{
		id = "BunkhouseRoof",
		family = "Bunkhouse",
		rooms = { "BunkKitchen", "Bunkroom", "Washroom" },
		ridge = "X",
		shape = "Gable",
		pitch = 30,
		chimney = true,
	},
	{ id = "HangarRoof", family = "Hangar", rooms = { "Hangar" }, ridge = "Z", shape = "Gable", pitch = 11 },
	{
		id = "WorkshopRoof",
		family = "Workshop",
		rooms = { "Workshop", "ToolShed" },
		ridge = "X",
		shape = "Gable",
		pitch = 28,
	},
	{
		id = "CartShedRoof",
		family = "Shed",
		rooms = { "CartShed" },
		ridge = "X",
		shape = "LeanTo",
		pitch = 10,
		fall = "South",
	},
	{ id = "SheepfoldRoof", family = "Sheepfold", rooms = { "Sheepfold" }, ridge = "X", shape = "Gable", pitch = 32 },
	{ id = "GranaryRoof", family = "Granary", rooms = { "Granary" }, ridge = "X", shape = "Gable", pitch = 32 },
	{
		id = "PigstyRoof",
		family = "Pigsty",
		rooms = { "Pigsty" },
		ridge = "X",
		shape = "LeanTo",
		pitch = 12,
		fall = "South",
	},
	{
		id = "HenhouseRoof",
		family = "Henhouse",
		rooms = { "Henhouse" },
		ridge = "X",
		shape = "LeanTo",
		pitch = 15,
		fall = "South",
	},
	{
		id = "CabinRoof",
		family = "Cabin",
		rooms = { "Cabin" },
		ridge = "X",
		shape = "Gable",
		pitch = 35,
		chimney = true,
	},
}

---------------------------------------------------------------------------------------------------------------------
-- Dehors : régions nommées, découpées autour des bâtiments
---------------------------------------------------------------------------------------------------------------------

-- Régions extérieures (elles pavent le terrain avec les bâtiments). fence : côtés au bord du domaine ; ground : teinte
-- du sol ; wood : part boisée (0..1) pour le placement des arbres ; rock : part rocheuse.
local REGIONS = {
	{ id = "Yard", name = "Cour", x0 = 96, x1 = 264, z0 = 132, z1 = 236, ground = "Dirt", wood = 0, rock = 0 },
	{
		id = "SouthMeadow",
		name = "Pré du sud",
		x0 = 0,
		x1 = 112,
		z0 = 0,
		z1 = 64,
		fence = { "South", "West" },
		wood = 0.7,
		rock = 0.7,
	},
	{
		id = "Garden",
		name = "Potager",
		x0 = 112,
		x1 = 200,
		z0 = 0,
		z1 = 64,
		fence = { "South" },
		wood = 0.3,
		rock = 0.1,
	},
	{
		id = "Entrance",
		name = "Entrée du domaine",
		x0 = 200,
		x1 = 340,
		z0 = 0,
		z1 = 64,
		fence = { "South", "East" },
		ground = "Dirt",
		wood = 0.6,
		rock = 0.3,
	},
	{
		id = "Fold",
		name = "Abords de la bergerie",
		x0 = 0,
		x1 = 104,
		z0 = 64,
		z1 = 132,
		fence = { "West" },
		wood = 0.65,
		rock = 0.3,
	},
	{ id = "Approach", name = "Devant de la ferme", x0 = 104, x1 = 200, z0 = 64, z1 = 132, wood = 0.2, rock = 0 },
	{
		id = "Lane",
		name = "Chemin de la charretterie",
		x0 = 200,
		x1 = 340,
		z0 = 64,
		z1 = 132,
		fence = { "East" },
		ground = "Dirt",
		wood = 0.5,
		rock = 0.2,
	},
	{
		id = "CornField",
		name = "Champ de maïs",
		x0 = 0,
		x1 = 60,
		z0 = 132,
		z1 = 236,
		fence = { "West" },
		ground = "Field",
		wood = 0.45,
		rock = 0,
	},
	{
		id = "HangarSide",
		name = "Abords du hangar",
		x0 = 264,
		x1 = 340,
		z0 = 132,
		z1 = 236,
		fence = { "East" },
		wood = 0.8,
		rock = 0.3,
	},
	{
		id = "MillHill",
		name = "Butte du moulin",
		x0 = 0,
		x1 = 120,
		z0 = 236,
		z1 = 340,
		fence = { "North", "West" },
		wood = 0.75,
		rock = 0.5,
	},
	{
		id = "NorthWoods",
		name = "Lisière nord",
		x0 = 120,
		x1 = 256,
		z0 = 236,
		z1 = 340,
		fence = { "North" },
		wood = 0.9,
		rock = 0.3,
	},
	{
		id = "Pond",
		name = "Étang",
		x0 = 256,
		x1 = 340,
		z0 = 236,
		z1 = 340,
		fence = { "North", "East" },
		wood = 0.9,
		rock = 0.3,
	},
}

-- Cette méthode permet de découper une région extérieure en rectangles autour des bâtiments qu'elle contient lorsque
-- l'on pave le terrain : grille des bords des bâtiments, puis cases libres réunies en rectangles (d'abord en x, puis
-- en z). Renvoie les rectangles { x0, x1, z0, z1 } dans l'ordre (sud vers nord, ouest vers est).
local function outdoorPieces(region, holes)
	local xs, zs = { region.x0, region.x1 }, { region.z0, region.z1 }
	local inside = {}
	for _, h in holes do
		if h.x0 < region.x1 and h.x1 > region.x0 and h.z0 < region.z1 and h.z1 > region.z0 then
			table.insert(inside, h)
			for _, v in { h.x0, h.x1 } do
				if v > region.x0 and v < region.x1 and not table.find(xs, v) then
					table.insert(xs, v)
				end
			end
			for _, v in { h.z0, h.z1 } do
				if v > region.z0 and v < region.z1 and not table.find(zs, v) then
					table.insert(zs, v)
				end
			end
		end
	end
	table.sort(xs)
	table.sort(zs)
	local nx, nz = #xs - 1, #zs - 1
	-- Cette méthode permet de savoir si une case de la grille est dehors lorsque l'on réunit les cases libres.
	local function free(i: number, j: number): boolean
		local cx, cz = (xs[i] + xs[i + 1]) / 2, (zs[j] + zs[j + 1]) / 2
		for _, h in inside do
			if cx > h.x0 and cx < h.x1 and cz > h.z0 and cz < h.z1 then
				return false
			end
		end
		return true
	end
	local used = {}
	local rects = {}
	for j = 1, nz do
		for i = 1, nx do
			if used[j * 1000 + i] or not free(i, j) then
				continue
			end
			local i2 = i
			while i2 < nx and free(i2 + 1, j) and not used[j * 1000 + i2 + 1] do
				i2 += 1
			end
			local j2 = j
			while j2 < nz do
				local ok = true
				for k = i, i2 do
					if not free(k, j2 + 1) or used[(j2 + 1) * 1000 + k] then
						ok = false
						break
					end
				end
				if not ok then
					break
				end
				j2 += 1
			end
			for jj = j, j2 do
				for ii = i, i2 do
					used[jj * 1000 + ii] = true
				end
			end
			table.insert(rects, { x0 = xs[i], x1 = xs[i2 + 1], z0 = zs[j], z1 = zs[j2 + 1] })
		end
	end
	return rects
end

local footprints = {}
for _, room in INDOOR do
	if room.level == 0 then
		table.insert(footprints, room)
	end
end

local OUTDOOR = {}
local regionOf: { [string]: any } = {}
for _, region in REGIONS do
	for k, r in outdoorPieces(region, footprints) do
		local fence = {}
		for _, side in region.fence or {} do
			local onSide = (side == "South" and r.z0 == region.z0)
				or (side == "North" and r.z1 == region.z1)
				or (side == "West" and r.x0 == region.x0)
				or (side == "East" and r.x1 == region.x1)
			if onSide then
				table.insert(fence, side)
			end
		end
		local piece = {
			id = if k == 1 then region.id else region.id .. k,
			name = region.name,
			level = 0,
			x0 = r.x0,
			x1 = r.x1,
			z0 = r.z0,
			z1 = r.z1,
			wing = "Farm",
			lit = false,
			outdoor = true,
			fence = if #fence > 0 then fence else nil,
			ground = region.ground,
		}
		regionOf[piece.id] = region
		table.insert(OUTDOOR, piece)
	end
end

-- La première pièce sert de départ aux contrôles d'accessibilité (HouseGeometry.validate) : la cour.
FarmLayout.rooms = {}
for _, room in OUTDOOR do
	table.insert(FarmLayout.rooms, room)
end
for _, room in INDOOR do
	table.insert(FarmLayout.rooms, room)
end

-- Cette méthode permet de trouver la pièce (ou zone extérieure) qui contient un point au sol d'un niveau lorsque l'on
-- range une porte, une lampe ou un meuble ; à un niveau donné, la pièce qui couvre ce niveau.
local function roomAt(x: number, z: number, level: number?): any
	local lvl = level or 0
	for _, room in FarmLayout.rooms do
		if HouseGeometry.spansLevel(room, lvl) and x > room.x0 and x < room.x1 and z > room.z0 and z < room.z1 then
			return room
		end
	end
	-- Point sur le bord commun de deux zones extérieures : la première qui le touche
	for _, room in FarmLayout.rooms do
		if room.outdoor and lvl == 0 and x >= room.x0 and x <= room.x1 and z >= room.z0 and z <= room.z1 then
			return room
		end
	end
	return nil
end
FarmLayout.roomAt = roomAt

---------------------------------------------------------------------------------------------------------------------
-- Portes
---------------------------------------------------------------------------------------------------------------------

-- Portes sans battant (praticables). Entre deux pièces : rooms, along (« X » : mur à z constant, « Z » : mur à x
-- constant), x, z = centre de l'ouverture. La première pièce porte le point de bascule de la porte ; tipping = false :
-- ouverture sans battant (côté ouvert, mezzanine) ou porte d'escalier.
FarmLayout.doors = {
	-- Corps de ferme, rez-de-chaussée
	{ id = "CommonHall", rooms = { "Common", "Hall" }, level = 0, along = "Z", x = 152, z = 91 },
	{ id = "CommonParlour", rooms = { "Common", "Parlour" }, level = 0, along = "X", x = 136, z = 108 },
	{ id = "HallPantry", rooms = { "Hall", "Pantry" }, level = 0, along = "X", x = 159, z = 98 },
	{ id = "ParlourPantry", rooms = { "Parlour", "Pantry" }, level = 0, along = "Z", x = 152, z = 120 },
	{ id = "PantryScullery", rooms = { "Pantry", "Scullery" }, level = 0, along = "Z", x = 166, z = 125 },
	{ id = "StairsBottom", rooms = { "Hall", "Stairs" }, level = 0, along = "X", x = 170.5, z = 98, tipping = false },
	-- Corps de ferme, étage
	{ id = "StairsTop", rooms = { "Landing", "Stairs" }, level = 1, along = "X", x = 179.5, z = 98, tipping = false },
	{ id = "LandingBedroom", rooms = { "Landing", "BedroomSouth" }, level = 1, along = "Z", x = 152, z = 91 },
	{ id = "LandingStoreroom", rooms = { "Landing", "Storeroom" }, level = 1, along = "X", x = 159, z = 98 },
	{ id = "Bedrooms", rooms = { "BedroomSouth", "BedroomNorth" }, level = 1, along = "X", x = 136, z = 108 },
	{ id = "BedroomStoreroom", rooms = { "BedroomNorth", "Storeroom" }, level = 1, along = "Z", x = 152, z = 120 },
	-- Grange
	{ id = "BaysNave", rooms = { "Bays", "Nave" }, level = 0, along = "Z", x = 200, z = 254 },
	{ id = "TackNave", rooms = { "Tack", "Nave" }, level = 0, along = "Z", x = 200, z = 284 },
	{
		id = "BarnStairsBottom",
		rooms = { "Bays", "BarnStairs" },
		level = 0,
		along = "X",
		x = 224,
		z = 272,
		tipping = false,
	},
	{
		id = "BarnStairsTop",
		rooms = { "Mezzanine", "BarnStairs" },
		level = 1,
		along = "X",
		x = 232,
		z = 272,
		tipping = false,
	},
	-- Mezzanine ouverte sur la nef : on peut sauter dans la grange (12 studs plus bas)
	{
		id = "MezzanineSouth",
		rooms = { "Mezzanine", "Nave" },
		level = 1,
		along = "Z",
		x = 200,
		z = 244,
		width = 8,
		tipping = false,
	},
	{
		id = "MezzanineNorth",
		rooms = { "Mezzanine", "Nave" },
		level = 1,
		along = "Z",
		x = 200,
		z = 264,
		width = 8,
		tipping = false,
	},
	-- Étable : fenil ouvert sur la salle haute (on saute), escalier au nord-ouest
	{ id = "HallStalls", rooms = { "Stalls", "StableHall" }, level = 0, along = "X", x = 79, z = 172, width = 6 },
	{ id = "StallsDairy", rooms = { "Dairy", "Stalls" }, level = 0, along = "X", x = 88, z = 216 },
	{
		id = "StableStairsBottom",
		rooms = { "Stalls", "StableStairs" },
		level = 0,
		along = "X",
		x = 64,
		z = 216,
		tipping = false,
	},
	{
		id = "StableStairsTop",
		rooms = { "Loft", "StableStairs" },
		level = 1,
		along = "X",
		x = 72,
		z = 216,
		tipping = false,
	},
	{
		id = "LoftWest",
		rooms = { "Loft", "StableHall" },
		level = 1,
		along = "X",
		x = 70,
		z = 172,
		width = 8,
		tipping = false,
	},
	{
		id = "LoftEast",
		rooms = { "Loft", "StableHall" },
		level = 1,
		along = "X",
		x = 88,
		z = 172,
		width = 8,
		tipping = false,
	},
	-- Maison du commis
	{ id = "KitchenBunkroom", rooms = { "BunkKitchen", "Bunkroom" }, level = 0, along = "Z", x = 222, z = 153 },
	{ id = "KitchenWash", rooms = { "BunkKitchen", "Washroom" }, level = 0, along = "Z", x = 222, z = 169 },
	{ id = "BunkroomWash", rooms = { "Bunkroom", "Washroom" }, level = 0, along = "X", x = 233, z = 162 },
	-- Atelier
	{ id = "WorkshopShed", rooms = { "Workshop", "ToolShed" }, level = 0, along = "Z", x = 308, z = 94 },
}

-- Portes vers le dehors : pièce, côté du mur, position le long du mur (x pour un mur sud ou nord, z pour un mur
-- ouest ou est) ; la zone extérieure est trouvée juste derrière le mur.
local EXITS = {
	-- Corps de ferme : porche au sud, deux portes à l'ouest, à l'est, trois sur la cour
	{ id = "Porch", room = "Common", side = "South", at = 136 },
	{ id = "CommonWest", room = "Common", side = "West", at = 96 },
	{ id = "ParlourWest", room = "Parlour", side = "West", at = 120 },
	{ id = "ParlourYard", room = "Parlour", side = "North", at = 136 },
	{ id = "PantryYard", room = "Pantry", side = "North", at = 159 },
	{ id = "SculleryYard", room = "Scullery", side = "North", at = 175 },
	{ id = "HallEast", room = "Hall", side = "East", at = 91 },
	{ id = "SculleryEast", room = "Scullery", side = "East", at = 125 },
	-- Grange : deux grandes portes (cour, lisière), porte ouest, remise et sellerie
	{ id = "BarnSouthDoor", room = "Nave", side = "South", at = 168, width = 12, height = 10 },
	{ id = "BarnNorthDoor", room = "Nave", side = "North", at = 168, width = 12, height = 10 },
	{ id = "BarnWestDoor", room = "Nave", side = "West", at = 266, width = 6 },
	{ id = "BaysYard", room = "Bays", side = "South", at = 218 },
	{ id = "BaysEast", room = "Bays", side = "East", at = 254 },
	{ id = "TackNorth", room = "Tack", side = "North", at = 210 },
	-- Étable
	{ id = "StableSouth", room = "StableHall", side = "South", at = 78, width = 8 },
	{ id = "StableWest", room = "StableHall", side = "West", at = 140 },
	{ id = "StableYard", room = "StableHall", side = "East", at = 150 },
	{ id = "StallsYard", room = "Stalls", side = "East", at = 196 },
	{ id = "DairyNorth", room = "Dairy", side = "North", at = 86 },
	{ id = "DairyYard", room = "Dairy", side = "East", at = 226 },
	-- Maison du commis
	{ id = "BunkWest", room = "BunkKitchen", side = "West", at = 160 },
	{ id = "BunkSouth", room = "BunkKitchen", side = "South", at = 213 },
	{ id = "WashNorth", room = "Washroom", side = "North", at = 233 },
	-- Hangar : côté cour entièrement ouvert, portes au nord, au sud et à l'est
	{ id = "HangarOpen", room = "Hangar", side = "West", at = 174, width = 32, height = 10, tipping = false },
	{ id = "HangarNorth", room = "Hangar", side = "North", at = 300 },
	{ id = "HangarSouth", room = "Hangar", side = "South", at = 300 },
	{ id = "HangarEast", room = "Hangar", side = "East", at = 174 },
	-- Atelier
	{ id = "WorkshopWest", room = "Workshop", side = "West", at = 86 },
	{ id = "WorkshopNorth", room = "Workshop", side = "North", at = 292 },
	{ id = "WorkshopSouth", room = "Workshop", side = "South", at = 290 },
	{ id = "ShedEast", room = "ToolShed", side = "East", at = 94 },
	-- Charretterie : ouverte au sud, portes à l'ouest et au nord
	{ id = "CartShedOpen", room = "CartShed", side = "South", at = 232, width = 36, tipping = false },
	{ id = "CartShedWest", room = "CartShed", side = "West", at = 109 },
	{ id = "CartShedNorth", room = "CartShed", side = "North", at = 232 },
	-- Bergerie
	{ id = "FoldWest", room = "Sheepfold", side = "West", at = 94 },
	{ id = "FoldEast", room = "Sheepfold", side = "East", at = 94, width = 8 },
	{ id = "FoldSouth", room = "Sheepfold", side = "South", at = 42 },
	{ id = "FoldNorth", room = "Sheepfold", side = "North", at = 42 },
	-- Grenier, porcherie, poulailler, cabane
	{ id = "GranaryWest", room = "Granary", side = "West", at = 48 },
	{ id = "GranaryEast", room = "Granary", side = "East", at = 48 },
	{ id = "GranarySouth", room = "Granary", side = "South", at = 232 },
	{ id = "PigstyWest", room = "Pigsty", side = "West", at = 40 },
	{ id = "PigstyNorth", room = "Pigsty", side = "North", at = 309 },
	{ id = "PigstyEast", room = "Pigsty", side = "East", at = 32 },
	{ id = "HenhouseWest", room = "Henhouse", side = "West", at = 53 },
	{ id = "HenhouseEast", room = "Henhouse", side = "East", at = 53 },
	{ id = "CabinSouth", room = "Cabin", side = "South", at = 302 },
	{ id = "CabinWest", room = "Cabin", side = "West", at = 322 },
	{ id = "CabinEast", room = "Cabin", side = "East", at = 322 },
}

local roomsById = HouseGeometry.roomsById(FarmLayout)
for _, e in EXITS do
	local room = roomsById[e.room]
	local along = if e.side == "South" or e.side == "North" then "X" else "Z"
	local x = if along == "X" then e.at elseif e.side == "West" then room.x0 else room.x1
	local z = if along == "Z" then e.at elseif e.side == "South" then room.z0 else room.z1
	local out = if e.side == "South"
		then roomAt(x, z - 0.25)
		elseif e.side == "North" then roomAt(x, z + 0.25)
		elseif e.side == "West" then roomAt(x - 0.25, z)
		else roomAt(x + 0.25, z)
	assert(out, "porte " .. e.id .. " : rien derrière le mur")
	table.insert(FarmLayout.doors, {
		id = e.id,
		rooms = { room.id, out.id },
		level = 0,
		along = along,
		x = x,
		z = z,
		width = e.width,
		height = e.height,
		tipping = e.tipping,
	})
end

-- Portail du domaine, toujours fermé (limite de la carte) ; la sortie est devant
table.insert(
	FarmLayout.doors,
	{ id = "Gate", rooms = { roomAt(300, 0.25).id }, level = 0, along = "X", x = 300, z = 0, width = 8, leaf = "Gate" }
)

---------------------------------------------------------------------------------------------------------------------
-- Lumières : une par grande zone (règle 10), le reste dans le noir
---------------------------------------------------------------------------------------------------------------------

local LAMPS = {
	{ id = "CommonChandelier", room = "Common", x = 136, z = 96, kind = "Chandelier" },
	{ id = "PorchLamp", x = 136, z = 82.9, kind = "Wall" },
	{ id = "YardLamp", x = 150, z = 214, kind = "Post" },
	{ id = "BarnLamp", room = "Nave", x = 168, z = 266, kind = "Hanging" },
	{ id = "PondLantern", x = 278, z = 278, kind = "Post" },
	{ id = "LaneLamp", x = 252, z = 78, kind = "Post" },
	{ id = "MillLantern", x = 98, z = 252, kind = "Post" },
	{ id = "CrossLantern", x = 102, z = 56, kind = "Post" },
}
FarmLayout.lamps = {}
for _, lamp in LAMPS do
	local room = if lamp.room then roomsById[lamp.room] else roomAt(lamp.x, lamp.z)
	assert(room, "lampe " .. lamp.id .. " hors de la carte")
	if room.outdoor then
		room.lit = true
	end
	table.insert(FarmLayout.lamps, { id = lamp.id, room = room.id, x = lamp.x, z = lamp.z, kind = lamp.kind })
end

---------------------------------------------------------------------------------------------------------------------
-- Meubles, structures de poursuite, emplacements d'objectif
---------------------------------------------------------------------------------------------------------------------

-- Cette méthode permet de décrire un meuble en blocs gris lorsque l'on le pose : room (nil : la pièce du rez qui
-- contient le point), x, z = centre au sol, size = { x, hauteur, z } ; extra ajoute keySpot (emplacement d'une pièce
-- d'objectif), structure (« strong » ou « weak » : on en fait le tour en poursuite), trap, style, tag, tint, y.
local function prop(id: string, room: string?, x: number, z: number, size: { number }, extra: { [string]: any }?)
	local p: { [string]: any } = { id = id, x = x, z = z, size = size }
	local fields: { [string]: any } = extra or {}
	for key, value in fields do
		p[key] = value
	end
	local where = if room then roomsById[room] else roomAt(x, z, p.level)
	assert(where, "meuble " .. id .. " hors de la carte")
	p.room = where.id
	p.level = nil
	return p
end

local KEY = { keySpot = true }
local STONE = { tint = "Stone" }
local WOOD = { tint = "Wood" }
-- Cette méthode permet de composer les options d'un meuble lorsque l'on combine teinte, structure et emplacement.
local function opts(...: { [string]: any }): { [string]: any }
	local t = {}
	for _, o in { ... } do
		for key, value in o do
			t[key] = value
		end
	end
	return t
end
local STRONG = { structure = "strong" }
local WEAK = { structure = "weak" }

FarmLayout.props = {
	-- Corps de ferme : pièges v1 (lustre, deux étagères, deux carrelages mouillés), disjoncteur
	prop("CommonTable", "Common", 134, 98, { 8, 3, 4 }, { dress = "FarmTable" }),
	prop("CommonShelf", "Common", 146, 106.75, { 6, 7, 1.5 }, { trap = "Shelf", style = "Rack" }),
	prop("ParlourSideboard", "Parlour", 128, 130.5, { 6, 3, 2 }, { dress = "Sideboard" }),
	prop("PantryShelf", "Pantry", 153.25, 112, { 1.5, 7, 6 }, { trap = "Shelf", style = "Rack" }),
	prop("PantryCrate", "Pantry", 163, 106, { 3, 3, 3 }, { dress = "Crate" }),
	prop("Breaker", "Scullery", 181, 131, { 2, 3, 1 }, { y = 3.5, tag = "Breaker" }),
	prop("BedSouth", "BedroomSouth", 124, 98, { 5, 2, 8 }, { dress = "Bed" }),
	prop("BedNorth", "BedroomNorth", 124, 118, { 5, 2, 8 }, { dress = "Bed" }),
	prop("GrainSacks", "Storeroom", 159, 120, { 4, 3, 4 }, { dress = "Sacks" }),
	-- Grange
	prop("NaveHay", "Nave", 150, 250, { 8, 4, 8 }, { dress = "HayBales" }),
	prop("NaveHayNorth", "Nave", 186, 286, { 6, 4, 6 }, { dress = "HayBales" }),
	prop("NaveCart", "Nave", 182, 248, { 8, 3, 4 }, opts(WOOD, { dress = "Cart", facing = "North" })),
	prop("NaveThresher", "Nave", 150, 280, { 10, 5, 6 }, opts(WOOD, { dress = "Thresher", facing = "North" })),
	prop("MezzanineHay", "Mezzanine", 228, 256, { 6, 3, 6 }, { dress = "HayBales" }),
	prop("BaysCrate", "Bays", 232, 242, { 3, 3, 3 }, { dress = "Crate" }),
	prop("TackRack", "Tack", 217, 294.75, { 5, 5, 1.5 }, opts(WOOD, { dress = "WoodRack" })),
	-- Étable : cases le long du mur ouest, crèche
	prop("StableTrough", "StableHall", 62, 161, { 2, 2, 18 }, opts(WOOD, { dress = "WoodTrough" })),
	prop("DairyChurns", "Dairy", 92, 232, { 4, 3, 4 }, { dress = "Churns" }),
	prop("LoftHay", "Loft", 72, 194, { 6, 3, 8 }, { dress = "HayBales" }),
	-- Maison du commis
	prop("BunkTable", "BunkKitchen", 213, 166, { 6, 3, 4 }, { dress = "FarmTable" }),
	prop("Bunks", "Bunkroom", 231, 147, { 10, 4, 4 }, opts(WOOD, { dress = "Bunks", facing = "North" })),
	prop("WashTub", "Washroom", 238, 170, { 6, 3, 3 }, opts(STONE, { dress = "StoneTrough" })),
	-- Hangar
	prop("Tractor", "Hangar", 296, 186, { 6, 6, 10 }, { dress = "Tractor", facing = "North" }),
	prop("Seeder", "Hangar", 316, 160, { 10, 3, 6 }, opts(WOOD, { dress = "Implement", facing = "North" })),
	prop("HangarTrailer", "Hangar", 284, 162, { 8, 3, 5 }, opts(WOOD, { dress = "Cart", facing = "North" })),
	-- Atelier : établi, tour, voiture sur cales ; deux emplacements côté ouest (poche sud-est)
	prop("Workbench", "Workshop", 301, 110.25, { 10, 3, 2.5 }, { dress = "Workbench" }),
	prop("WorkshopCrate", "Workshop", 279, 78, { 3, 3, 3 }, opts(KEY, { dress = "Crate" })),
	prop("WorkshopDrums", "Workshop", 279, 106, { 3, 3, 3 }, opts(KEY, { dress = "Barrel" })),
	prop("WorkshopCar", "Workshop", 296, 92, { 6, 4, 12 }, { dress = "CarWreck", facing = "North" }),
	prop("ShedRack", "ToolShed", 322.75, 104, { 1.5, 5, 10 }, opts(WOOD, { dress = "WoodRack" })),
	-- Charretterie, grenier, porcherie, poulailler, bergerie, cabane
	prop("Wagon", "CartShed", 226, 112, { 12, 4, 6 }, opts(WOOD, { dress = "Cart", facing = "North" })),
	prop("Plough", "CartShed", 244, 108, { 6, 2, 4 }, opts(WOOD, { dress = "Implement", facing = "North" })),
	prop("GranarySacks", "Granary", 240, 56, { 6, 4, 6 }, { dress = "Sacks" }),
	prop("GranaryBin", "Granary", 222, 40, { 6, 5, 6 }, opts(WOOD, { dress = "GrainBin" })),
	prop("PigPenWall", "Pigsty", 309, 26, { 30, 3, 1 }, opts(STONE, { dress = "LowWall" })),
	prop("PigTrough", "Pigsty", 320, 40, { 8, 2, 2 }, opts(STONE, { dress = "StoneTrough" })),
	prop("Perches", "Henhouse", 167, 61, { 20, 3, 2 }, opts(WOOD, { dress = "Perches", facing = "North" })),
	prop("FoldPenWest", "Sheepfold", 30, 86, { 1, 4, 16 }, opts(WOOD, { dress = "StallBoards" })),
	prop("FoldPenEast", "Sheepfold", 54, 102, { 1, 4, 16 }, opts(WOOD, { dress = "StallBoards" })),
	prop("FoldRack", "Sheepfold", 60, 114.75, { 14, 4, 1.5 }, opts(WOOD, { dress = "HayRack", facing = "North" })),
	prop("FoldCrate", "Sheepfold", 66, 104, { 3, 3, 3 }, opts(KEY, { dress = "Crate" })),
	prop("FoldFeed", "Sheepfold", 66, 82, { 3, 3, 3 }, opts(KEY, { dress = "Sacks" })),
	prop("CabinTable", "Cabin", 306, 326, { 4, 3, 3 }, { dress = "FarmTable" }),
	prop("CabinStove", "Cabin", 313, 318, { 3, 4, 3 }, { dress = "Stove" }),

	-- Cour : structures de poursuite autour de la camionnette (fumier, meules, charrette, abreuvoir)
	prop("ManureHeap", nil, 128, 164, { 12, 6, 10 }, opts(WOOD, WEAK, { dress = "Manure" })),
	prop("YardStacks", nil, 134, 208, { 10, 8, 8 }, opts(WEAK, { dress = "HayStack" })),
	prop("YardCart", nil, 226, 196, { 8, 4, 5 }, opts(WOOD, WEAK, { dress = "Cart", facing = "North" })),
	prop("YardTrough", nil, 196, 216, { 8, 2, 2 }, opts(STONE, { dress = "StoneTrough" })),
	prop("WoodpileWest", nil, 120, 230, { 4, 9, 14 }, opts(WOOD, WEAK, { dress = "Woodpile" })),
	prop("WoodpileEast", nil, 248, 236, { 4, 9, 10 }, opts(WOOD, { dress = "Woodpile" })),

	-- Structures de poursuite dehors (une par cellule de 57 studs environ, jamais deux fortes collées) ; la lisière
	-- nord reste un bois sans structure (cellules faibles entre les fortes)
	prop("CombineWreck", nil, 172, 20, { 16, 8, 9 }, opts(WOOD, STRONG, { dress = "Combine", facing = "North" })),
	prop("MeadowStacks", nil, 89, 100, { 8, 8, 8 }, opts(WEAK, { dress = "HayStack" })),
	prop("FieldStacks", nil, 36, 185, { 10, 8, 8 }, opts(WEAK, { dress = "HayStack" })),
	prop("TractorWreck", nil, 296, 124, { 10, 4.4, 6 }, opts(WOOD, { dress = "Tractor", facing = "East" })),
	prop("HayWagon", nil, 214, 71, { 6, 8, 12 }, opts(WOOD, WEAK, { dress = "HayWagon", facing = "East" })),
	prop("PondShed", nil, 300, 222, { 10, 8, 8 }, opts(WOOD, WEAK, { dress = "Shed" })),
	prop("Calvary", nil, 102, 46, { 4, 3, 4 }, opts(STONE, { dress = "Plinth" })),
	prop("CalvaryCross", nil, 102, 46, { 1, 4, 1 }, { tint = "Stone", y = 3, dress = "Cross", facing = "North" }),
	prop("Scarecrow", nil, 30, 216, { 0.6, 8, 0.6 }, opts(WOOD, { dress = "Scarecrow", facing = "North" })),
	prop(
		"ScarecrowArms",
		nil,
		30,
		216.6,
		{ 5, 0.6, 0.6 },
		{ tint = "Wood", y = 6, dress = "ScarecrowArms", facing = "North" }
	),
	prop("Well", nil, 134, 44, { 4, 3, 4 }, opts(STONE, { dress = "Well" })),
	prop("GardenWall", nil, 140, 24, { 24, 2.5, 1 }, opts(STONE, { dress = "LowWall" })),
	prop("EntranceWall", nil, 262, 52, { 1, 2.5, 20 }, opts(STONE, { dress = "LowWall" })),

	-- Emplacements d'objectif : quatre poches à au moins 120 studs de la camionnette et 60 du bord (règles 7 et 8)
	-- Poche sud-ouest (bergerie, pré)
	prop("MeadowBale", nil, 96, 68, { 4, 3, 4 }, opts(KEY, { dress = "HayBale" })),
	prop("FoldWoodpile", nil, 66, 124, { 6, 3, 3 }, opts(WOOD, KEY, { dress = "Woodpile" })),
	-- Poche sud-est (atelier, chemin)
	prop("LaneCrate", nil, 272, 64, { 3, 3, 3 }, opts(KEY, { dress = "Crate" })),
	prop("LaneBarrels", nil, 272, 104, { 3, 3, 3 }, opts(KEY, { dress = "Barrel" })),
	-- Poche nord-est (silo, étang)
	prop("SiloSacks", nil, 266, 276, { 4, 3, 4 }, opts(KEY, { dress = "Sacks" })),
	prop("PondCrate", nil, 276, 262, { 3, 3, 3 }, opts(KEY, { dress = "Crate" })),
	prop("BarnEastCrate", nil, 256, 280, { 3, 3, 3 }, opts(KEY, { dress = "Crate" })),
	-- Poche nord-ouest (pied de la butte du moulin)
	prop("MillCrate", nil, 68, 252, { 3, 3, 3 }, opts(KEY, { dress = "Crate" })),
	prop("MillCart", nil, 82, 270, { 6, 3, 4 }, opts(WOOD, KEY, { dress = "Cart", facing = "North" })),
	prop("MillBale", nil, 64, 258, { 4, 3, 4 }, opts(KEY, { dress = "HayBale" })),
}

-- Cases de l'étable : cloisons de 5 studs le long du mur ouest, une case tous les 8 studs
for i, z in { 180, 188, 196, 204 } do
	table.insert(
		FarmLayout.props,
		prop("StableStall" .. i, "Stalls", 65.5, z, { 10, 5, 1 }, opts(WOOD, { dress = "StallBoards" }))
	)
end

---------------------------------------------------------------------------------------------------------------------
-- Terrain : maïs, eau, brume, repères, verger, puis éléments naturels (Shared.Scatter)
---------------------------------------------------------------------------------------------------------------------

-- Cette méthode permet de décrire un élément du terrain lorsque l'on pose le maïs, l'eau ou un repère : sa zone est
-- celle qui contient son centre.
local function feature(f: { [string]: any }): { [string]: any }
	local x = f.x or (f.x0 + f.x1) / 2
	local z = f.z or (f.z0 + f.z1) / 2
	local room = roomAt(x, z)
	assert(room, "élément " .. f.id .. " hors de la carte")
	f.room = room.id
	return f
end

FarmLayout.features = {
	-- Maïs : deux bandes (règle 14 : 6 à 8 studs de haut, 30 à 60 de large), un épouvantail entre elles
	feature({ id = "CornSouth", kind = "Corn", x0 = 6, x1 = 54, z0 = 138, z1 = 176 }),
	feature({ id = "CornNorth", kind = "Corn", x0 = 6, x1 = 54, z0 = 194, z1 = 230 }),
	-- Étang traversé par un ponton (x 302..308) : deux bassins ; mare du pré du sud
	feature({ id = "PondWest", kind = "Water", x0 = 280, x1 = 302, z0 = 250, z1 = 300 }),
	feature({ id = "PondEast", kind = "Water", x0 = 308, x1 = 330, z0 = 250, z1 = 300 }),
	feature({ id = "Mere", kind = "Water", x0 = 82, x1 = 104, z0 = 16, z1 = 36 }),
	-- Brume au sol (particules) sur l'étang, le champ, le pré et la butte du moulin
	feature({ id = "MistPond", kind = "Mist", x0 = 276, x1 = 334, z0 = 246, z1 = 304 }),
	feature({ id = "MistField", kind = "Mist", x0 = 4, x1 = 56, z0 = 136, z1 = 232 }),
	feature({ id = "MistMeadow", kind = "Mist", x0 = 78, x1 = 108, z0 = 4, z1 = 40 }),
	-- Repères hauts (règle 10) : silo à côté de la grange, moulin à vent au sommet de sa butte
	feature({ id = "Silo", kind = "Silo", x = 266, z = 250, radius = 7, height = 60, beacon = true }),
	feature({
		id = "Windmill",
		kind = "Windmill",
		x = 42,
		z = 296,
		y = HouseGeometry.groundHeight(FarmLayout, 42, 296) - 0.5,
		facing = "South",
	}),
	-- Repère local : arbre mort géant sur la butte du pré
	feature({
		id = "DeadOak",
		kind = "DeadTree",
		x = 46,
		z = 34,
		y = HouseGeometry.groundHeight(FarmLayout, 46, 34) - 0.3,
	}),
}

-- Verger : rangs plantés (voulu par l'humain), au nord-est de la butte du moulin
local ORCHARD = { x0 = 84, x1 = 116, z0 = 282, z1 = 332 }
for i, x in { 88, 100, 112 } do
	for j = 0, 3 do
		local z = 288 + j * 13 + (if i == 2 then 6 else 0)
		table.insert(
			FarmLayout.features,
			feature({ id = string.format("OrchardTree%d_%d", i, j + 1), kind = "Tree", x = x, z = z, scale = 0.75 })
		)
	end
end
-- Tilleul de la cour (repère local)
table.insert(FarmLayout.features, feature({ id = "LimeTree", kind = "Tree", x = 112, z = 196, scale = 1.5 }))

-- Décors au sol sans collision : allées de terre et planches du ponton (x, z = centre, size = { x, z })
local DECOR = {
	{ id = "PathGate", x = 300, z = 6, size = { 8, 12 }, tint = "Path" },
	{ id = "PathEntrance", x = 278, z = 8, size = { 36, 8 }, tint = "Path" },
	{ id = "PathLane", x = 264, z = 66, size = { 8, 116 }, tint = "Path" },
	{ id = "PathLaneYard", x = 240, z = 126, size = { 40, 8 }, tint = "Path" },
	{ id = "PathPorch", x = 136, z = 72, size = { 6, 24 }, tint = "Path" },
	{ id = "PathFront", x = 170, z = 71, size = { 74, 6 }, tint = "Path" },
	{ id = "PathBarn", x = 168, z = 218, size = { 10, 36 }, tint = "Path" },
	{ id = "PathNorth", x = 168, z = 314, size = { 8, 36 }, tint = "Path" },
	{ id = "Pontoon", x = 305, z = 275, size = { 6, 50 }, tint = "Planks" },
}
FarmLayout.decor = {}
for _, d in DECOR do
	d.room = roomAt(d.x, d.z).id
	table.insert(FarmLayout.decor, d)
end

---------------------------------------------------------------------------------------------------------------------
-- Ancrages : apparitions, carrelage mouillé, sortie, points de bascule
---------------------------------------------------------------------------------------------------------------------

local ANCHORS = {
	-- Les mortels apparaissent ensemble à la lisière nord, la Mort loin d'eux (bergerie, chemin, hangar)
	{ id = "MortalSpawn1", kind = "MortalSpawn", x = 150, z = 318 },
	{ id = "MortalSpawn2", kind = "MortalSpawn", x = 160, z = 322 },
	{ id = "MortalSpawn3", kind = "MortalSpawn", x = 178, z = 322 },
	{ id = "MortalSpawn4", kind = "MortalSpawn", x = 188, z = 318 },
	{ id = "MortalSpawn5", kind = "MortalSpawn", x = 198, z = 324 },
	{ id = "DeathSpawnFold", kind = "DeathSpawn", x = 30, z = 124 },
	{ id = "DeathSpawnLane", kind = "DeathSpawn", x = 232, z = 72 },
	{ id = "DeathSpawnHangar", kind = "DeathSpawn", x = 312, z = 186, room = "Hangar" },
	{ id = "WetFloorCommon", kind = "WetFloor", x = 126, z = 90, room = "Common" },
	{ id = "WetFloorScullery", kind = "WetFloor", x = 175, z = 122, room = "Scullery" },
	{ id = "Exit", kind = "Exit", x = 300, z = 6 },
	-- Points de bascule hors des portes : chute en travers d'un passage (Fall), outil qui fait tomber (Tool)
	{ id = "FallStable", kind = "TippingPoint", tipping = "Fall", x = 84, z = 194, room = "Stalls" },
	{ id = "FallNave", kind = "TippingPoint", tipping = "Fall", x = 168, z = 262, room = "Nave" },
	{ id = "FallOrchard", kind = "TippingPoint", tipping = "Fall", x = 100, z = 300 },
	{ id = "FallLane", kind = "TippingPoint", tipping = "Fall", x = 264, z = 96 },
	{ id = "FallBarnNorth", kind = "TippingPoint", tipping = "Fall", x = 168, z = 302 },
	{ id = "FallPontoonSouth", kind = "TippingPoint", tipping = "Fall", x = 305, z = 252 },
	{ id = "FallPontoonNorth", kind = "TippingPoint", tipping = "Fall", x = 305, z = 298 },
	{ id = "FallCorn", kind = "TippingPoint", tipping = "Fall", x = 16, z = 186 },
	{ id = "FallGarden", kind = "TippingPoint", tipping = "Fall", x = 196, z = 52 },
	{ id = "FallMeadow", kind = "TippingPoint", tipping = "Fall", x = 96, z = 88 },
	{ id = "ToolWorkbench", kind = "TippingPoint", tipping = "Tool", x = 292, z = 106, room = "Workshop" },
	{ id = "ToolHangar", kind = "TippingPoint", tipping = "Tool", x = 306, z = 170, room = "Hangar" },
	{ id = "ToolCartShed", kind = "TippingPoint", tipping = "Tool", x = 236, z = 104, room = "CartShed" },
	{ id = "ToolInShed", kind = "TippingPoint", tipping = "Tool", x = 316, z = 100, room = "ToolShed" },
}
FarmLayout.anchors = {}
for _, a in ANCHORS do
	local room = if a.room then roomsById[a.room] else roomAt(a.x, a.z)
	assert(room, "ancrage " .. a.id .. " hors de la carte")
	a.room = room.id
	table.insert(FarmLayout.anchors, a)
end

-- Portes sans point de bascule (ouvertures secondaires, grandes portes qui ne claquent pas) : une quarantaine de
-- points en tout, comme la ferme de #147 (docs/design.md « Points de bascule »)
local NO_TIPPING = {
	CommonWest = true,
	ParlourWest = true,
	PantryYard = true,
	SculleryEast = true,
	BarnSouthDoor = true,
	BarnNorthDoor = true,
	BaysYard = true,
	TackNave = true,
	HallStalls = true,
	StableSouth = true,
	StallsYard = true,
	DairyYard = true,
	KitchenWash = true,
	BunkroomWash = true,
	BunkSouth = true,
	HangarSouth = true,
	WorkshopWest = true,
	WorkshopSouth = true,
	ShedEast = true,
	CartShedWest = true,
	FoldWest = true,
	FoldEast = true,
	GranaryEast = true,
	GranarySouth = true,
	PigstyWest = true,
	PigstyEast = true,
	HenhouseEast = true,
	CabinWest = true,
	CabinEast = true,
}
for _, door in FarmLayout.doors do
	if NO_TIPPING[door.id] then
		door.tipping = false
	end
end

-- Point de bascule de chaque porte (porte qui claque) : au sol, 1,75 stud à l'intérieur de la première pièce de la
-- porte, au milieu de l'ouverture.
for _, door in FarmLayout.doors do
	if door.tipping == false or door.leaf then
		continue
	end
	local room = roomsById[door.rooms[1]]
	local x, z = door.x, door.z
	if door.along == "X" then
		z += if math.abs(room.z1 - door.z) < 1e-6 then -1.75 else 1.75
	else
		x += if math.abs(room.x1 - door.x) < 1e-6 then -1.75 else 1.75
	end
	table.insert(FarmLayout.anchors, {
		id = "Door" .. door.id,
		kind = "TippingPoint",
		tipping = "Door",
		door = door.id,
		room = room.id,
		x = x,
		z = z,
	})
end

-- Camionnette de fuite, au centre de la carte, capot vers l'est
FarmLayout.car = { id = "EscapeCar", room = roomAt(CAR.x, CAR.z).id, x = CAR.x, z = CAR.z, shape = "Van" }

---------------------------------------------------------------------------------------------------------------------
-- Éléments naturels : arbres, buissons, rochers, souches (règles 11 et 12)
---------------------------------------------------------------------------------------------------------------------

-- Graine du placement : changer la graine change toute la végétation (la carte reste la même à chaque construction)
FarmLayout.SEED = 159
-- Écart dégagé autour des structures de poursuite et devant les portes (règle 12)
FarmLayout.CLEARANCE = 15

local B = FarmLayout.bounds
-- Zones interdites : rectangles { x0, x1, z0, z1 } élargis d'une marge
local forbidden: { any } = {}
-- Cette méthode permet d'ajouter une zone interdite au placement naturel lorsque l'on dégage un bâtiment, une
-- porte, une allée ou une structure.
local function forbid(x0: number, x1: number, z0: number, z1: number, margin: number)
	table.insert(forbidden, { x0 - margin, x1 + margin, z0 - margin, z1 + margin })
end
for _, room in INDOOR do
	if room.level == 0 then
		forbid(room.x0, room.x1, room.z0, room.z1, 3)
	end
end
for _, door in FarmLayout.doors do
	if door.level ~= 0 then
		continue
	end
	local half = (door.width or FarmLayout.DOOR_WIDTH) / 2 + 2
	local c = FarmLayout.CLEARANCE
	if door.along == "X" then
		forbid(door.x - half, door.x + half, door.z - c, door.z + c, 0)
	else
		forbid(door.x - c, door.x + c, door.z - half, door.z + half, 0)
	end
end
for _, p in FarmLayout.props do
	if roomsById[p.room].outdoor then
		local margin = if p.structure then FarmLayout.CLEARANCE else 5
		forbid(p.x - p.size[1] / 2, p.x + p.size[1] / 2, p.z - p.size[3] / 2, p.z + p.size[3] / 2, margin)
	end
end
for _, d in FarmLayout.decor do
	forbid(d.x - d.size[1] / 2, d.x + d.size[1] / 2, d.z - d.size[2] / 2, d.z + d.size[2] / 2, 0.5)
end
for _, f in FarmLayout.features do
	if f.kind == "Mist" then
		continue
	elseif f.x0 then
		forbid(f.x0, f.x1, f.z0, f.z1, 3)
	elseif f.kind == "Silo" then
		forbid(f.x, f.x, f.z, f.z, f.radius + FarmLayout.CLEARANCE)
	elseif f.kind == "Windmill" then
		forbid(f.x, f.x, f.z, f.z, 9)
	elseif f.kind == "DeadTree" or f.kind == "Tree" then
		forbid(f.x, f.x, f.z, f.z, 6)
	end
end
forbid(ORCHARD.x0, ORCHARD.x1, ORCHARD.z0, ORCHARD.z1, 2)
for _, lamp in FarmLayout.lamps do
	forbid(lamp.x, lamp.x, lamp.z, lamp.z, 5)
end
for _, a in FarmLayout.anchors do
	local margin = if a.kind == "MortalSpawn" then 10 elseif a.kind == "Exit" then 10 else 3
	forbid(a.x, a.x, a.z, a.z, margin)
end
forbid(CAR.x - 7, CAR.x + 7, CAR.z - 3.5, CAR.z + 3.5, 10)
-- Passages étroits entre deux zones extérieures (bord commun court) : gardés libres des éléments solides (un buisson
-- se traverse, il peut y pousser)
for _, link in HouseGeometry.outdoorLinks(FarmLayout) do
	if link.length < 24 then
		if link.along == "X" then
			forbid(link.u0, link.u1, link.line, link.line, 4)
		else
			forbid(link.line, link.line, link.u0, link.u1, 4)
		end
		forbidden[#forbidden].solidOnly = true
	end
end
-- Clairière des apparitions et allée de la lisière vers la grange
forbid(146, 202, 310, 330, 0)

-- Cette méthode permet de savoir si un élément naturel d'emprise r tombe dans une zone interdite ou trop près de la
-- clôture lorsque Shared.Scatter essaie de le poser ; soft : élément traversable (buisson), permis dans les passages
-- étroits. Lue aussi par tools/house-report (pose des buissons qui cassent les vues longues).
function FarmLayout.naturalBlocked(x: number, z: number, r: number, soft: boolean?): boolean
	if x - r < B.x0 + 2 or x + r > B.x1 - 2 or z - r < B.z0 + 2 or z + r > B.z1 - 2 then
		return true
	end
	for _, f in forbidden do
		if soft and (f :: any).solidOnly then
			continue
		end
		if x + r > f[1] and x - r < f[2] and z + r > f[3] and z - r < f[4] then
			return true
		end
	end
	return false
end

-- Cette méthode permet de lisser une valeur entre deux seuils lorsque l'on passe d'un bosquet à une clairière.
local function smoothstep(a: number, b: number, v: number): number
	local t = math.clamp((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Cette méthode permet de donner l'intensité du couvert (0..1) sur les flancs des buttes lorsque l'on boise le relief :
-- sommet dégagé, flancs couverts (le feuillage cache qui s'y tient et la vue qu'on en a), pied clairsemé.
local function hillRing(x: number, z: number): number
	local value = 0
	for _, hill in FarmLayout.hills do
		local d = math.sqrt((x - hill.x) ^ 2 + (z - hill.z) ^ 2)
		if d < hill.radius then
			value = math.max(
				value,
				0.95
					* smoothstep(hill.radius * 0.2, hill.radius * 0.4, d)
					* (1 - smoothstep(hill.radius * 0.85, hill.radius * 1.05, d))
			)
		end
	end
	return value
end

-- Cette méthode permet de lire une propriété (wood, rock) de la région qui contient un point lorsque l'on module la
-- densité du placement ; près de la clôture, le bois s'épaissit vers la forêt du dehors (lisière clairsemée vers
-- l'intérieur).
local function regionValue(x: number, z: number, key: string): number
	local value = 0
	for _, region in REGIONS do
		if x >= region.x0 and x < region.x1 and z >= region.z0 and z < region.z1 then
			value = region[key] or 0
			break
		end
	end
	if key == "wood" then
		local edge = math.min(x - B.x0, B.x1 - x, z - B.z0, B.z1 - z)
		value = math.max(value, math.clamp(1 - edge / 30, 0, 1) * 0.9)
		value = math.max(value, hillRing(x, z))
	end
	return value
end

local woodNoise = Scatter.noise(FarmLayout.SEED, 70)
local bushNoise = Scatter.noise(FarmLayout.SEED + 7, 45)

-- Seuil du bruit sous lequel un bois s'ouvre en clairière (environ 27 % de sa surface, règle 11)
FarmLayout.CLEARING = 0.36

-- Cette méthode permet de donner la densité d'arbres (0..1) en un point lorsque l'on place les arbres : 0 dans une
-- clairière (bruit basse fréquence sous CLEARING) ou une région sans bois ; sinon part boisée de la région, renforcée
-- au cœur des bosquets et clairsemée à leur bord (lisière).
local function treeDensity(x: number, z: number): number
	local wood = regionValue(x, z, "wood")
	local n = woodNoise(x, z)
	if wood < 0.15 or n < FarmLayout.CLEARING then
		return 0
	end
	return math.clamp(wood * smoothstep(FarmLayout.CLEARING, FarmLayout.CLEARING + 0.22, n) * 1.4, 0, 1)
end
FarmLayout.treeDensity = treeDensity
-- Cette méthode permet de lire la part boisée (0..1) d'un point lorsque les tests et les outils de mesure en ont besoin.
function FarmLayout.woodAt(x: number, z: number): number
	return regionValue(x, z, "wood")
end

-- Réglages des classes (studs) : distance entre deux points en bosquet et en lisière, densité sous laquelle la classe
-- est absente (clairière)
FarmLayout.SCATTER = {
	tree = { dense = 12, sparse = 36, cutoff = 0.05 },
	bush = { dense = 8, sparse = 22, cutoff = 0.06 },
	rock = { dense = 22, sparse = 48, cutoff = 0.1 },
	stump = { dense = 32, sparse = 60, cutoff = 0.3 },
}
local S = FarmLayout.SCATTER

-- Cette méthode permet de passer d'une densité (0..1) à une distance entre points lorsque l'on règle une classe ;
-- nil sous le seuil (aucun point).
local function spacingFor(class, density: number): number?
	if density < class.cutoff then
		return nil
	end
	local t = (density - class.cutoff) / (1 - class.cutoff)
	return class.sparse + (class.dense - class.sparse) * t
end

local placed: { Scatter.Point } = {}
-- Troncs déjà posés (verger, tilleul) : les autres classes les évitent
for _, f in FarmLayout.features do
	if f.kind == "Tree" then
		table.insert(placed, { x = f.x, z = f.z, r = 1.5 })
	end
end

-- Cette méthode permet d'ajouter un élément naturel à la description lorsque Shared.Scatter l'a posé : base sur le
-- relief, zone de son centre.
local function addNatural(kind: string, index: number, x: number, z: number, extra: { [string]: any })
	local f: { [string]: any } = { id = kind .. index, kind = kind, x = x, z = z }
	for key, value in extra do
		f[key] = value
	end
	-- Sur une butte, la base suit le relief, un peu enfoncée (le Terrain lisse la cloche à 4 studs près)
	local ground = HouseGeometry.groundHeight(FarmLayout, x, z)
	if ground > 0.4 then
		f.y = math.floor((ground - 0.4) * 100 + 0.5) / 100
	end
	table.insert(FarmLayout.features, feature(f))
end

local rnd = Scatter.random(FarmLayout.SEED)

-- Haies bocagères (voulues par l'humain, donc alignées) : buissons serrés le long d'une ligne, avec des trouées pour
-- passer ; elles coupent les vues longues autour des buttes et du pré (règles 9 et 13). x0, z0 → x1, z1 ; gaps :
-- intervalles (distance depuis le départ) laissés libres.
FarmLayout.HEDGES = {
	{ id = "HedgeMeadow", x0 = 114, z0 = 4, x1 = 114, z1 = 68, gaps = { { 8, 16 } } },
	{ id = "HedgeField", x0 = 4, z0 = 242, x1 = 56, z1 = 242, gaps = { { 22, 30 } } },
	{ id = "HedgeMill", x0 = 106, z0 = 240, x1 = 106, z1 = 278, gaps = { { 30, 38 } } },
	{ id = "HedgeFold", x0 = 4, z0 = 124, x1 = 50, z1 = 124, gaps = { { 18, 26 } } },
}
-- Fourrés en couronne autour des sommets (rayon, trouée tournée vers la clôture : angle en degrés, 0 = est)
FarmLayout.SUMMIT_RINGS = {
	{ hill = "MillHill", radius = 13, gap = 135 },
	{ hill = "MeadowHill", radius = 9, gap = 225 },
}
local hedgeCount = 0
for _, ring in FarmLayout.SUMMIT_RINGS do
	local hill
	for _, h in FarmLayout.hills do
		if h.id == ring.hill then
			hill = h
		end
	end
	local count = math.floor(2 * math.pi * ring.radius / 8.5)
	for k = 0, count - 1 do
		local angle = k / count * 360
		local away = math.abs((angle - ring.gap + 180) % 360 - 180)
		if away > 25 then
			local a = math.rad(angle)
			local x, z = hill.x + math.cos(a) * ring.radius, hill.z + math.sin(a) * ring.radius
			local size = math.floor((10.5 + rnd() * 1.5) * 10 + 0.5) / 10
			hedgeCount += 1
			addNatural("Bush", hedgeCount, x, z, { size = size })
			FarmLayout.features[#FarmLayout.features].id = "Thicket" .. hill.id .. hedgeCount
			table.insert(placed, { x = x, z = z, r = size / 2 - 1 })
		end
	end
end
for _, hedge in FarmLayout.HEDGES do
	local length = math.sqrt((hedge.x1 - hedge.x0) ^ 2 + (hedge.z1 - hedge.z0) ^ 2)
	local t = 0
	while t <= length do
		local open = false
		for _, gap in hedge.gaps do
			open = open or (t >= gap[1] and t <= gap[2])
		end
		-- Légers écarts au tracé : une haie n'est jamais tirée au cordeau
		local x = hedge.x0 + (hedge.x1 - hedge.x0) * t / length + (rnd() - 0.5) * 2
		local z = hedge.z0 + (hedge.z1 - hedge.z0) * t / length + (rnd() - 0.5) * 2
		local size = math.floor((9.5 + rnd() * 2) * 10 + 0.5) / 10
		if not open and not FarmLayout.naturalBlocked(x, z, size / 2 - 1, true) then
			hedgeCount += 1
			addNatural("Bush", hedgeCount, x, z, { size = size })
			FarmLayout.features[#FarmLayout.features].id = hedge.id .. hedgeCount
			table.insert(placed, { x = x, z = z, r = size / 2 - 1 })
		end
		t += 5.5
	end
end

-- Arbres
local trees = Scatter.poisson({
	x0 = B.x0,
	x1 = B.x1,
	z0 = B.z0,
	z1 = B.z1,
	seed = FarmLayout.SEED,
	rMin = S.tree.dense,
	rMax = S.tree.sparse,
	spacing = function(x, z)
		return spacingFor(S.tree, treeDensity(x, z))
	end,
	radius = function()
		return 2
	end,
	blocked = FarmLayout.naturalBlocked,
	others = placed,
	gap = 1,
})
for i, t in trees do
	local scale = 0.85 + rnd() * 0.5
	addNatural("Tree", i, t.x, t.z, { scale = math.floor(scale * 100 + 0.5) / 100 })
	table.insert(placed, { x = t.x, z = t.z, r = 1.5 * math.sqrt(scale) })
end

-- Rochers : bas (moins de 4,5 studs : on ne s'en sert pas pour sauter la clôture), tournés au hasard
local rocks = Scatter.poisson({
	x0 = B.x0,
	x1 = B.x1,
	z0 = B.z0,
	z1 = B.z1,
	seed = FarmLayout.SEED + 2,
	rMin = S.rock.dense,
	rMax = S.rock.sparse,
	spacing = function(x, z)
		return spacingFor(S.rock, regionValue(x, z, "rock") * (0.4 + 0.6 * woodNoise(z, x)))
	end,
	radius = function()
		return 3
	end,
	blocked = FarmLayout.naturalBlocked,
	others = placed,
	gap = 1.5,
})
for i, r in rocks do
	local w = 2.5 + rnd() * 4
	local d = 2 + rnd() * 3
	local h = 1.5 + rnd() * 2.5
	addNatural("Rock", i, r.x, r.z, {
		size = { math.floor(w * 10) / 10, math.floor(h * 10) / 10, math.floor(d * 10) / 10 },
		yaw = math.floor(rnd() * 180),
	})
	table.insert(placed, { x = r.x, z = r.z, r = math.sqrt(w * w + d * d) / 2 })
end

-- Buissons : sous-bois et lisières, plus quelques touffes dans les prés (ils coupent la vue à hauteur des yeux)
local bushes = Scatter.poisson({
	x0 = B.x0,
	x1 = B.x1,
	z0 = B.z0,
	z1 = B.z1,
	seed = FarmLayout.SEED + 1,
	rMin = S.bush.dense,
	rMax = S.bush.sparse,
	spacing = function(x, z)
		-- Sous-bois serré là où il y a des arbres, touffes éparses dans les prés (jamais dans la cour)
		local wood = regionValue(x, z, "wood")
		if wood <= 0 then
			return nil
		end
		local density = math.clamp(treeDensity(x, z) * 1.2 + 0.3 * wood, 0, 1) * smoothstep(0.2, 0.5, bushNoise(x, z))
		density = math.max(density, hillRing(x, z))
		return spacingFor(S.bush, density)
	end,
	radius = function()
		return 4
	end,
	blocked = function(x, z, r)
		return FarmLayout.naturalBlocked(x, z, r, true)
	end,
	others = placed,
	gap = 0.5,
})
for i, b in bushes do
	-- Fourrés des buttes plus hauts que les buissons des bois (ils cachent qui se tient sur le flanc)
	local size = math.floor((7.5 + rnd() * 2.5 + 3 * hillRing(b.x, b.z)) * 10 + 0.5) / 10
	addNatural("Bush", i, b.x, b.z, { size = size })
	table.insert(placed, { x = b.x, z = b.z, r = size / 2 })
end

-- Souches : dans les bois
local stumps = Scatter.poisson({
	x0 = B.x0,
	x1 = B.x1,
	z0 = B.z0,
	z1 = B.z1,
	seed = FarmLayout.SEED + 3,
	rMin = S.stump.dense,
	rMax = S.stump.sparse,
	spacing = function(x, z)
		return spacingFor(S.stump, regionValue(x, z, "wood"))
	end,
	radius = function()
		return 1.6
	end,
	blocked = FarmLayout.naturalBlocked,
	others = placed,
	gap = 1,
})
for i, s in stumps do
	addNatural(
		"Stump",
		i,
		s.x,
		s.z,
		{ size = { math.floor((2 + rnd()) * 10) / 10, math.floor((0.8 + rnd()) * 10) / 10 } }
	)
end

-- Buissons qui cassent les lignes de vue de plus de 115 studs (règle 9), posés là où la vue portait trop loin :
-- positions trouvées par tools/house-report (-- haies), une fois la végétation tirée
FarmLayout.BREAKERS = {
	{ 254, 222 },
	{ 202, 196 },
	{ 202, 206 },
	{ 198, 184 },
	{ 194, 138 },
	{ 250, 210 },
	{ 232, 224 },
	{ 256, 204 },
	{ 112, 140 },
	{ 196, 144 },
	{ 178, 208 },
	{ 154, 172 },
	{ 242, 218 },
	{ 154, 184 },
	{ 212, 24 },
	{ 256, 134 },
	{ 176, 164 },
	{ 182, 218 },
	{ 180, 224 },
	{ 182, 172 },
	{ 108, 72 },
	{ 154, 164 },
	{ 326, 314 },
	{ 200, 190 },
	{ 192, 168 },
	{ 242, 12 },
	{ 120, 256 },
	{ 268, 220 },
	{ 204, 130 },
	{ 192, 82 },
	{ 118, 140 },
	{ 136, 328 },
	{ 96, 124 },
	{ 236, 220 },
	{ 226, 228 },
	{ 122, 76 },
	{ 138, 14 },
	{ 154, 156 },
	{ 332, 56 },
	{ 228, 332 },
	{ 166, 166 },
	{ 242, 76 },
	{ 272, 16 },
	{ 132, 308 },
	{ 332, 130 },
	{ 198, 200 },
	{ 324, 212 },
	{ 118, 276 },
	{ 256, 88 },
	{ 112, 112 },
	{ 202, 32 },
	{ 264, 224 },
	{ 272, 54 },
	{ 134, 314 },
	{ 276, 214 },
	{ 274, 308 },
	{ 128, 256 },
	{ 62, 282 },
	{ 178, 212 },
	{ 248, 312 },
	{ 112, 84 },
	{ 282, 120 },
	{ 138, 332 },
	{ 200, 100 },
	{ 182, 228 },
	{ 52, 238 },
	{ 268, 304 },
	{ 106, 140 },
	{ 194, 100 },
	{ 326, 308 },
	{ 174, 170 },
	{ 96, 276 },
	{ 130, 324 },
	{ 78, 248 },
	{ 246, 278 },
	{ 90, 48 },
	{ 246, 222 },
	{ 114, 48 },
	{ 218, 16 },
	{ 128, 300 },
	{ 114, 256 },
	{ 330, 238 },
	{ 298, 56 },
	{ 258, 138 },
	{ 192, 44 },
	{ 122, 140 },
}
for i, b in FarmLayout.BREAKERS do
	if not FarmLayout.naturalBlocked(b[1], b[2], 3.5, true) then
		addNatural("Bush", i, b[1], b[2], { size = 9 })
		FarmLayout.features[#FarmLayout.features].id = "Breaker" .. i
	end
end
-- Un rocher ou une souche noyé dans un buisson serait un obstacle invisible : retiré
do
	local kept = {}
	for _, f in FarmLayout.features do
		local hidden = false
		if f.kind == "Rock" or f.kind == "Stump" then
			for _, b in FarmLayout.features do
				if b.kind == "Bush" and (f.x - b.x) ^ 2 + (f.z - b.z) ^ 2 < (b.size / 2) ^ 2 then
					hidden = true
					break
				end
			end
		end
		if not hidden then
			table.insert(kept, f)
		end
	end
	FarmLayout.features = kept
end

-- Cette méthode permet de résumer les éléments du terrain en une empreinte (nombre et somme des positions arrondies au
-- centième) lorsque l'on vérifie que Roblox tire la même végétation que Lune (Server.HouseBuilder la compare à
-- FEATURES_FINGERPRINT au démarrage).
function FarmLayout.fingerprint(layout): string
	local sum = 0
	for i, f in layout.features do
		local x = f.x or f.x0
		local z = f.z or f.z0
		sum = (sum + i * (math.floor(x * 100 + 0.5) * 7 + math.floor(z * 100 + 0.5) * 13)) % 1000000007
	end
	return string.format("%d:%d", #layout.features, sum)
end

-- Empreinte attendue (calculée sous Lune, vérifiée par tests/specs/FarmLayout.spec.luau)
FarmLayout.FEATURES_FINGERPRINT = "332:250522246"

-- Forêt dense au-delà de la clôture (décor non praticable)
FarmLayout.scenery = {
	{ id = "ForestSouth", kind = "Forest", x0 = -40, x1 = 380, z0 = -40, z1 = 0 },
	{ id = "ForestNorth", kind = "Forest", x0 = -40, x1 = 380, z0 = 340, z1 = 380 },
	{ id = "ForestWest", kind = "Forest", x0 = -40, x1 = 0, z0 = 0, z1 = 340 },
	{ id = "ForestEast", kind = "Forest", x0 = 340, x1 = 380, z0 = 0, z1 = 340 },
}

FarmLayout.clutter = {}

return FarmLayout
