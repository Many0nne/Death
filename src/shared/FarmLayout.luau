-- Description pure de la carte v2 : une ferme isolée, la nuit, en blocs gris (docs/design.md « Première carte v2 »).
-- Même schéma que la maison v1 (tests/fixtures/HouseLayout.luau) : pièces et zones extérieures, portes, lampes,
-- meubles, ancrages, plus les éléments du terrain (arbres, maïs, eau, brume). Shared.HouseGeometry en tire des blocs,
-- Server.HouseBuilder les construit ; rien n'est gardé dans Studio.
-- Repère, en studs : x vers l'est, z vers le nord, y vers le haut ; un niveau fait 12 studs, dalle comprise.
--
-- Plan (z vers le haut du schéma ; le portail est au sud-est, la lisière au nord) :
--   z 300..340 : [Lisière nord 0..290                                ][Cabane 290..310, z 300..318][Bois NE 310..340]
--   z 200..300 : [Champ de maïs 0..160][Chemin 160..200][Étang 200..300 (ponton)][Bois de l'est 300..340]
--   z 150..200 : [Chemin ouest 0..30][Étable 30..120, z 150..176 / arrière z 176..200][Meules 120..180]
--                [Grange 180..250][Enclos 250..340]
--   z 100..150 : [Potager 0..166]                     [Cour 166..262, z 56..150]  [Bûcher 262..340]
--   z  56..100 : [Verger 0..110][Corps de ferme 110..166]                         [Hangar 262..310][Côté est]
--   z   0.. 56 : [Pré du sud 0..110][Devant de la ferme 110..230][Entrée du domaine 230..340, portail au sud]
-- Clôture haute tout autour, forêt dense au-delà (décor). Les mortels apparaissent à la lisière nord, la sortie est au
-- portail : la traversée passe par la ferme.
local FarmLayout = {}

-- Prototype en blocs gris : aucun habillage (HouseStyle), aucune fenêtre factice
FarmLayout.plain = true

FarmLayout.LEVEL_HEIGHT = 12 -- d'un sol au suivant, dalle comprise
FarmLayout.SLAB = 1 -- épaisseur des dalles (sol, plafond)
FarmLayout.WALL = 0.5 -- épaisseur de mur posée par chaque pièce
FarmLayout.DOOR_WIDTH = 5
FarmLayout.DOOR_HEIGHT = 8
-- Clôture du domaine : plus haute qu'un saut depuis un meuble extérieur (meules, caisses : 4 studs au plus)
FarmLayout.FENCE_HEIGHT = 12
-- Limite du terrain : un mur invisible de cette hauteur l'entoure
FarmLayout.bounds = { x0 = 0, x1 = 340, z0 = 0, z1 = 340, height = 60 }
-- Escaliers tournants (corps de ferme, grange) : mêmes réglages que la maison v1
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

-- Cette méthode permet de décrire une zone extérieure lorsque l'on pose le terrain : pas de murs ni de plafond,
-- clôture sur les côtés listés (bord du domaine), sol teinté (ground : Dirt, Field ; sinon herbe rase).
local function outdoor(
	id: string,
	name: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	extra: { [string]: any }?
)
	local room = {
		id = id,
		name = name,
		level = 0,
		x0 = x0,
		x1 = x1,
		z0 = z0,
		z1 = z1,
		wing = "Farm",
		lit = false,
		outdoor = true,
	}
	local fields: { [string]: any } = extra or {}
	for key, value in fields do
		room[key] = value
	end
	return room
end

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
	local room = {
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

-- La première pièce sert de départ aux contrôles d'accessibilité (HouseGeometry.validate) : la cour, au centre.
FarmLayout.rooms = {
	-- Dehors : 19 zones qui pavent le domaine ; deux zones voisines communiquent par leur bord commun
	outdoor("Yard", "Cour", 166, 262, 56, 150, { lit = true, ground = "Dirt" }),
	outdoor("SouthMeadow", "Pré du sud", 0, 110, 0, 56, { fence = { "South", "West" } }),
	outdoor("Approach", "Devant de la ferme", 110, 230, 0, 56, { lit = true, fence = { "South" } }),
	outdoor("Entrance", "Entrée du domaine", 230, 340, 0, 56, { fence = { "South", "East" }, ground = "Dirt" }),
	outdoor("Orchard", "Verger", 0, 110, 56, 100, { fence = { "West" } }),
	outdoor("EastSide", "Côté est", 310, 340, 56, 100, { fence = { "East" } }),
	outdoor("Garden", "Potager", 0, 166, 100, 150, { fence = { "West" } }),
	outdoor("Woodyard", "Bûcher", 262, 340, 100, 150, { fence = { "East" } }),
	outdoor("WestLane", "Chemin ouest", 0, 30, 150, 200, { fence = { "West" }, ground = "Dirt" }),
	outdoor("StableBack", "Arrière de l'étable", 30, 120, 176, 200),
	outdoor("Haystacks", "Meules", 120, 180, 150, 200),
	outdoor("Paddock", "Enclos", 250, 340, 150, 200, { fence = { "East" } }),
	outdoor("CornField", "Champ de maïs", 0, 160, 200, 300, { fence = { "West" }, ground = "Field" }),
	outdoor("Track", "Chemin du champ", 160, 200, 200, 300, { ground = "Dirt" }),
	outdoor("Pond", "Étang", 200, 300, 200, 300, { lit = true }),
	outdoor("EastWoods", "Bois de l'est", 300, 340, 200, 300, { fence = { "East" } }),
	outdoor("NorthWoods", "Lisière nord", 0, 290, 300, 340, { fence = { "North", "West" } }),
	outdoor("CabinNorth", "Derrière la cabane", 290, 310, 318, 340, { fence = { "North" } }),
	outdoor("CabinEast", "Bois du nord-est", 310, 340, 300, 340, { fence = { "North", "East" } }),

	-- Corps de ferme (x 110..166, z 56..100), rez-de-chaussée
	indoor("Common", "Salle commune", 110, 140, 56, 80, { wing = "House", lit = true }),
	indoor("Hall", "Couloir", 140, 166, 56, 72, { wing = "House" }),
	indoor("Pantry", "Cellier", 140, 152, 72, 100, { wing = "House" }),
	indoor("Parlour", "Séjour", 110, 140, 80, 100, { wing = "House" }),
	indoor("Scullery", "Arrière-cuisine", 152, 166, 92, 100, { wing = "House" }),
	indoor("Stairs", "Escalier", 152, 166, 72, 92, { wing = "House", levels = 2, roof = true, stairs = "South" }),
	-- Corps de ferme, étage
	indoor("Landing", "Palier", 140, 166, 56, 72, { wing = "House", level = 1, roof = true }),
	indoor("BedroomSouth", "Chambre sud", 110, 140, 56, 80, { wing = "House", level = 1, roof = true }),
	indoor("BedroomNorth", "Chambre nord", 110, 140, 80, 100, { wing = "House", level = 1, roof = true }),
	indoor("Storeroom", "Réserve à grain", 140, 152, 72, 100, { wing = "House", level = 1, roof = true }),
	indoor("Junk", "Débarras", 152, 166, 92, 100, { wing = "House", level = 1, roof = true }),

	-- Grange (x 180..250, z 150..200) : nef sur deux niveaux, remise sous la mezzanine, escalier dans l'angle
	indoor("Nave", "Grange", 180, 236, 150, 200, { lit = true, levels = 2, roof = true }),
	indoor("Bays", "Remise à foin", 236, 250, 150, 180),
	indoor("Mezzanine", "Mezzanine", 236, 250, 150, 180, { level = 1, roof = true }),
	indoor("BarnStairs", "Escalier de la grange", 236, 250, 180, 200, { levels = 2, roof = true, stairs = "South" }),

	-- Hangar à machines, ouvert côté cour
	indoor("Hangar", "Hangar", 262, 310, 56, 100, { roof = true }),
	-- Étable : un long couloir, des cases le long du mur nord
	indoor("Stable", "Étable", 30, 120, 150, 176, { roof = true }),
	-- Cabane de lisière
	indoor("Cabin", "Cabane", 290, 310, 300, 318, { roof = true }),
}

-- Portes sans battant (praticables). along = direction du mur percé ("X" : mur à z constant, "Z" : mur à x constant) ;
-- x, z = centre de l'ouverture. La première pièce porte le point de bascule de la porte (voir plus bas) ;
-- tipping = false : ouverture sans battant (côté ouvert du hangar, mezzanine) ou porte d'escalier.
FarmLayout.doors = {
	-- Corps de ferme, rez-de-chaussée
	{ id = "CommonHall", rooms = { "Common", "Hall" }, level = 0, along = "Z", x = 140, z = 64 },
	{ id = "CommonParlour", rooms = { "Common", "Parlour" }, level = 0, along = "X", x = 125, z = 80 },
	{ id = "HallPantry", rooms = { "Hall", "Pantry" }, level = 0, along = "X", x = 146, z = 72 },
	{ id = "ParlourPantry", rooms = { "Parlour", "Pantry" }, level = 0, along = "Z", x = 140, z = 90 },
	{ id = "PantryScullery", rooms = { "Pantry", "Scullery" }, level = 0, along = "Z", x = 152, z = 96 },
	{ id = "StairsBottom", rooms = { "Hall", "Stairs" }, level = 0, along = "X", x = 155.5, z = 72, tipping = false },
	-- Corps de ferme, vers le dehors (porche au sud, cour à l'est, potager au nord, verger à l'ouest)
	{ id = "Porch", rooms = { "Common", "Approach" }, level = 0, along = "X", x = 125, z = 56 },
	{ id = "CommonOrchard", rooms = { "Common", "Orchard" }, level = 0, along = "Z", x = 110, z = 66 },
	{ id = "HallYard", rooms = { "Hall", "Yard" }, level = 0, along = "Z", x = 166, z = 64 },
	{ id = "ParlourGarden", rooms = { "Parlour", "Garden" }, level = 0, along = "X", x = 122, z = 100 },
	{ id = "PantryGarden", rooms = { "Pantry", "Garden" }, level = 0, along = "X", x = 146, z = 100 },
	{ id = "SculleryYard", rooms = { "Scullery", "Yard" }, level = 0, along = "Z", x = 166, z = 96 },
	-- Corps de ferme, étage
	{ id = "StairsTop", rooms = { "Landing", "Stairs" }, level = 1, along = "X", x = 162.5, z = 72, tipping = false },
	{ id = "LandingBedroom", rooms = { "Landing", "BedroomSouth" }, level = 1, along = "Z", x = 140, z = 64 },
	{ id = "LandingStoreroom", rooms = { "Landing", "Storeroom" }, level = 1, along = "X", x = 146, z = 72 },
	{ id = "Bedrooms", rooms = { "BedroomSouth", "BedroomNorth" }, level = 1, along = "X", x = 125, z = 80 },
	{ id = "BedroomStoreroom", rooms = { "BedroomNorth", "Storeroom" }, level = 1, along = "Z", x = 140, z = 90 },
	{ id = "StoreroomJunk", rooms = { "Storeroom", "Junk" }, level = 1, along = "Z", x = 152, z = 96 },
	-- Grange : deux grandes portes (cour, meules), porte arrière (enclos), porte nord (chemin du champ)
	{
		id = "BarnSouthDoor",
		rooms = { "Nave", "Yard" },
		level = 0,
		along = "X",
		x = 208,
		z = 150,
		width = 12,
		height = 10,
	},
	{
		id = "BarnWestDoor",
		rooms = { "Nave", "Haystacks" },
		level = 0,
		along = "Z",
		x = 180,
		z = 175,
		width = 12,
		height = 10,
	},
	{ id = "BarnNorthDoor", rooms = { "Nave", "Track" }, level = 0, along = "X", x = 190, z = 200 },
	{ id = "BaysPaddock", rooms = { "Bays", "Paddock" }, level = 0, along = "Z", x = 250, z = 165 },
	{ id = "BaysNave", rooms = { "Bays", "Nave" }, level = 0, along = "Z", x = 236, z = 165 },
	{
		id = "BarnStairsBottom",
		rooms = { "Bays", "BarnStairs" },
		level = 0,
		along = "X",
		x = 239.5,
		z = 180,
		tipping = false,
	},
	{
		id = "BarnStairsTop",
		rooms = { "Mezzanine", "BarnStairs" },
		level = 1,
		along = "X",
		x = 246.5,
		z = 180,
		tipping = false,
	},
	-- Mezzanine ouverte sur la nef : on peut sauter dans la grange (12 studs plus bas)
	{
		id = "MezzanineSouth",
		rooms = { "Mezzanine", "Nave" },
		level = 1,
		along = "Z",
		x = 236,
		z = 158,
		width = 8,
		tipping = false,
	},
	{
		id = "MezzanineNorth",
		rooms = { "Mezzanine", "Nave" },
		level = 1,
		along = "Z",
		x = 236,
		z = 172,
		width = 8,
		tipping = false,
	},
	-- Hangar : côté cour entièrement ouvert, portes au sud, à l'est et au nord
	{
		id = "HangarOpen",
		rooms = { "Hangar", "Yard" },
		level = 0,
		along = "Z",
		x = 262,
		z = 78,
		width = 40,
		height = 10,
		tipping = false,
	},
	{ id = "HangarBack", rooms = { "Hangar", "EastSide" }, level = 0, along = "Z", x = 310, z = 78 },
	{ id = "HangarSouth", rooms = { "Hangar", "Entrance" }, level = 0, along = "X", x = 290, z = 56 },
	{ id = "HangarNorth", rooms = { "Hangar", "Woodyard" }, level = 0, along = "X", x = 290, z = 100 },
	-- Étable : une porte à chaque bout du couloir, une au sud, une au fond de la première case
	{ id = "StableWest", rooms = { "Stable", "WestLane" }, level = 0, along = "Z", x = 30, z = 158 },
	{ id = "StableEast", rooms = { "Stable", "Haystacks" }, level = 0, along = "Z", x = 120, z = 158 },
	{ id = "StableSouth", rooms = { "Stable", "Garden" }, level = 0, along = "X", x = 75, z = 150 },
	{ id = "StableNorth", rooms = { "Stable", "StableBack" }, level = 0, along = "X", x = 36, z = 176 },
	-- Cabane
	{ id = "CabinSouth", rooms = { "Cabin", "Pond" }, level = 0, along = "X", x = 295, z = 300 },
	{ id = "CabinWest", rooms = { "Cabin", "NorthWoods" }, level = 0, along = "Z", x = 290, z = 309 },
	{ id = "CabinNorthDoor", rooms = { "Cabin", "CabinNorth" }, level = 0, along = "X", x = 300, z = 318 },
	-- Portail du domaine, toujours fermé (limite de la carte) ; la sortie est devant
	{ id = "Gate", rooms = { "Entrance" }, level = 0, along = "X", x = 285, z = 0, width = 8, leaf = "Gate" },
}

-- Les seules lumières : lustre de la salle commune (aussi un piège), applique du porche, lampadaire de la cour, lampe
-- de la grange, lanterne du ponton. Tout le reste est dans le noir.
FarmLayout.lamps = {
	{ id = "CommonChandelier", room = "Common", x = 125, z = 68, kind = "Chandelier" },
	{ id = "PorchLamp", room = "Approach", x = 125, z = 54.9, kind = "Wall" },
	{ id = "YardLamp", room = "Yard", x = 200, z = 90, kind = "Post" },
	{ id = "BarnLamp", room = "Nave", x = 208, z = 175, kind = "Hanging" },
	{ id = "PondLantern", room = "Pond", x = 253, z = 250, kind = "Post" },
}

-- Cette méthode permet de décrire un meuble en blocs gris lorsque l'on le pose : x, z = centre au sol, size = { x,
-- hauteur, z } ; extra ajoute keySpot (emplacement d'une pièce d'objectif), trap, style, tag, tint, y.
local function prop(id: string, room: string, x: number, z: number, size: { number }, extra: { [string]: any }?)
	local p = { id = id, room = room, x = x, z = z, size = size }
	local fields: { [string]: any } = extra or {}
	for key, value in fields do
		p[key] = value
	end
	return p
end

local KEY = { keySpot = true }
local STONE = { tint = "Stone" }
local WOOD = { tint = "Wood" }

-- Meubles et obstacles. Dehors, rien ne dépasse 4 studs (pas de marchepied par-dessus la clôture). Une vingtaine
-- d'emplacements d'objectif (keySpot), répartis entre bâtiments et dehors ; aucun dans la cour (camionnette) ni à
-- l'entrée (sortie). Pièges v1 gardés au corps de ferme seulement : lustre, deux étagères, deux carrelages mouillés.
FarmLayout.props = {
	-- Corps de ferme
	prop("CommonTable", "Common", 124, 66, { 8, 3, 4 }, KEY),
	prop("CommonShelf", "Common", 134, 78.75, { 6, 7, 1.5 }, { trap = "Shelf", style = "Rack" }),
	prop("ParlourSideboard", "Parlour", 133, 98.5, { 6, 3, 2 }, KEY),
	prop("PantryCrate", "Pantry", 149.5, 78, { 3, 3, 3 }, KEY),
	prop("PantryShelf", "Pantry", 141.25, 82, { 1.5, 7, 6 }, { trap = "Shelf", style = "Rack" }),
	prop("Breaker", "Scullery", 158, 99, { 2, 3, 1 }, { y = 3.5, tag = "Breaker" }),
	prop("BedSouth", "BedroomSouth", 114, 70, { 5, 2, 8 }),
	prop("ChestSouth", "BedroomSouth", 116, 58.5, { 4, 3, 2.5 }, KEY),
	prop("BedNorth", "BedroomNorth", 114, 90, { 5, 2, 8 }),
	prop("GrainSacks", "Storeroom", 146, 86, { 4, 3, 4 }, KEY),
	-- Grange
	prop("NaveHay", "Nave", 195, 165, { 6, 4, 6 }, KEY),
	prop("NaveHayNorth", "Nave", 225, 190, { 6, 4, 6 }),
	prop("NaveCart", "Nave", 222, 158, { 8, 3, 4 }, WOOD),
	prop("MezzanineHay", "Mezzanine", 243, 165, { 4, 3, 6 }, KEY),
	prop("BaysCrate", "Bays", 247, 154, { 3, 3, 3 }, KEY),
	-- Hangar
	prop("Tractor", "Hangar", 290, 80, { 6, 6, 10 }),
	prop("Workbench", "Hangar", 300, 57.75, { 8, 3, 2.5 }, KEY),
	prop("Trailer", "Hangar", 275, 66, { 8, 3, 5 }, WOOD),
	prop("ToolRack", "Hangar", 270, 98.75, { 6, 5, 1.5 }, WOOD),
	-- Étable : la caisse est dans une case
	prop("StableCrate", "Stable", 96, 173.5, { 3, 3, 3 }, KEY),
	-- Cabane
	prop("CabinTable", "Cabin", 304, 312, { 4, 3, 3 }, KEY),
	prop("CabinStove", "Cabin", 307, 302, { 3, 4, 3 }),
	-- Dehors : murets (pierre, 2,5 studs, on les saute), meules, tas de bois, puits, abreuvoir, caisses
	prop("GardenWallWest", "Garden", 40, 125, { 40, 2.5, 1 }, STONE),
	prop("GardenWallEast", "Garden", 112, 125, { 56, 2.5, 1 }, STONE),
	prop("ApproachWall", "Approach", 170, 30, { 60, 2.5, 1 }, STONE),
	prop("MeadowWall", "SouthMeadow", 50, 40, { 60, 2.5, 1 }, STONE),
	prop("WoodyardWall", "Woodyard", 302.5, 112, { 55, 2.5, 1 }, STONE),
	prop("Well", "Garden", 150, 112, { 4, 3, 4 }, { keySpot = true, tint = "Stone" }),
	prop("MeadowBale", "SouthMeadow", 70, 15, { 5, 4, 5 }, KEY),
	prop("OrchardCrate", "Orchard", 30, 84, { 3, 3, 3 }, KEY),
	prop("HaystackSouthWest", "Haystacks", 135, 160, { 6, 4, 6 }, KEY),
	prop("HaystackSouthEast", "Haystacks", 165, 160, { 6, 4, 6 }),
	prop("HaystackNorthWest", "Haystacks", 135, 190, { 6, 4, 6 }),
	prop("HaystackNorthEast", "Haystacks", 160, 190, { 6, 4, 6 }),
	prop("Woodpile", "Woodyard", 300, 140, { 10, 3, 3 }, { keySpot = true, tint = "Wood" }),
	prop("ChoppingBlock", "Woodyard", 285, 135, { 2, 2, 2 }, WOOD),
	prop("EastSideCrate", "EastSide", 325, 80, { 3, 3, 3 }, KEY),
	prop("FieldCrate", "CornField", 80, 250, { 3, 3, 3 }, KEY),
	prop("TrackCart", "Track", 172, 250, { 6, 3, 4 }, { keySpot = true, tint = "Wood" }),
	prop("PontoonCrate", "Pond", 250, 292, { 2, 2, 2 }, KEY),
	prop("Trough", "Paddock", 300, 176, { 6, 2, 2 }, KEY),
	-- Enclos : clôture de bois (4 studs) avec deux passages, au nord et au sud
	prop("PaddockFenceNorthWest", "Paddock", 283, 190, { 34, 4, 0.6 }, WOOD),
	prop("PaddockFenceNorthEast", "Paddock", 320, 190, { 20, 4, 0.6 }, WOOD),
	prop("PaddockFenceSouthWest", "Paddock", 275.5, 162, { 19, 4, 0.6 }, WOOD),
	prop("PaddockFenceSouthEast", "Paddock", 312.5, 162, { 35, 4, 0.6 }, WOOD),
	prop("PaddockFenceWest", "Paddock", 266, 176, { 0.6, 4, 26 }, WOOD),
	prop("PaddockFenceEast", "Paddock", 330, 176, { 0.6, 4, 26 }, WOOD),
}

-- Cases de l'étable : cloisons de 5 studs le long du mur nord, une case tous les 12 studs
for i = 1, 6 do
	table.insert(FarmLayout.props, prop("StableStall" .. i, "Stable", 30 + 12 * i, 170.5, { 1, 5, 10 }, WOOD))
end

-- Éléments du terrain : arbres (tronc plein), maïs (rangs hauts qu'on traverse), eau (barrière invisible), brume au sol
FarmLayout.features = {
	-- Champ de maïs en quatre carrés séparés par deux allées en croix et bordés d'un chemin
	{ id = "CornSouthWest", kind = "Corn", room = "CornField", x0 = 10, x1 = 76, z0 = 210, z1 = 246 },
	{ id = "CornSouthEast", kind = "Corn", room = "CornField", x0 = 84, x1 = 150, z0 = 210, z1 = 246 },
	{ id = "CornNorthWest", kind = "Corn", room = "CornField", x0 = 10, x1 = 76, z0 = 254, z1 = 290 },
	{ id = "CornNorthEast", kind = "Corn", room = "CornField", x0 = 84, x1 = 150, z0 = 254, z1 = 290 },
	-- Étang traversé par le ponton (x 246..254) : deux bassins
	{ id = "PondWest", kind = "Water", room = "Pond", x0 = 215, x1 = 246, z0 = 215, z1 = 285 },
	{ id = "PondEast", kind = "Water", room = "Pond", x0 = 254, x1 = 285, z0 = 215, z1 = 285 },
	-- Brume au sol (particules) sur l'étang, le champ et le pré
	{ id = "MistPond", kind = "Mist", room = "Pond", x0 = 205, x1 = 295, z0 = 205, z1 = 295 },
	{ id = "MistField", kind = "Mist", room = "CornField", x0 = 5, x1 = 155, z0 = 205, z1 = 295 },
	{ id = "MistMeadow", kind = "Mist", room = "SouthMeadow", x0 = 5, x1 = 105, z0 = 5, z1 = 50 },
	{ id = "MistOrchard", kind = "Mist", room = "Orchard", x0 = 5, x1 = 105, z0 = 60, z1 = 96 },
	-- Bois de l'est, bois du nord-est, derrière la cabane
	{ id = "EastTree1", kind = "Tree", room = "EastWoods", x = 315, z = 215 },
	{ id = "EastTree2", kind = "Tree", room = "EastWoods", x = 332, z = 232 },
	{ id = "EastTree3", kind = "Tree", room = "EastWoods", x = 316, z = 252 },
	{ id = "EastTree4", kind = "Tree", room = "EastWoods", x = 333, z = 270 },
	{ id = "EastTree5", kind = "Tree", room = "EastWoods", x = 318, z = 288 },
	{ id = "NorthEastTree1", kind = "Tree", room = "CabinEast", x = 325, z = 322 },
	{ id = "NorthEastTree2", kind = "Tree", room = "CabinEast", x = 334, z = 334 },
	{ id = "CabinTree", kind = "Tree", room = "CabinNorth", x = 300, z = 332 },
}

-- Verger : 4 rangs de 3 arbres
for i, x in { 20, 40, 60, 80 } do
	for j, z in { 66, 78, 90 } do
		table.insert(
			FarmLayout.features,
			{ id = string.format("OrchardTree%d_%d", i, j), kind = "Tree", room = "Orchard", x = x, z = z }
		)
	end
end
-- Lisière nord : deux rangs d'arbres serrés le long de la clôture
for k = 0, 13 do
	table.insert(
		FarmLayout.features,
		{ id = "EdgeTreeSouth" .. (k + 1), kind = "Tree", room = "NorthWoods", x = 10 + 20 * k, z = 326 }
	)
	table.insert(
		FarmLayout.features,
		{ id = "EdgeTreeNorth" .. (k + 1), kind = "Tree", room = "NorthWoods", x = 20 + 20 * k, z = 335 }
	)
end

-- Décors au sol sans collision : allées de terre et planches du ponton (x, z = centre, size = { x, z })
FarmLayout.decor = {
	{ id = "PathGate", room = "Entrance", x = 285, z = 15, size = { 8, 28 }, tint = "Path" },
	{ id = "PathEntrance", room = "Entrance", x = 262, z = 33, size = { 54, 8 }, tint = "Path" },
	{ id = "PathPorch", room = "Approach", x = 125, z = 40, size = { 6, 30 }, tint = "Path" },
	{ id = "PathToBarn", room = "Yard", x = 208, z = 120, size = { 10, 58 }, tint = "Path" },
	{ id = "Pontoon", room = "Pond", x = 250, z = 250, size = { 8, 76 }, tint = "Planks" },
}

-- Ancrages posés au sol : apparitions, carrelage mouillé, sortie, points de bascule
FarmLayout.anchors = {
	-- Les mortels apparaissent ensemble à la lisière nord, la Mort loin d'eux (hangar, enclos, pré du sud)
	{ id = "MortalSpawn1", kind = "MortalSpawn", room = "NorthWoods", x = 130, z = 316 },
	{ id = "MortalSpawn2", kind = "MortalSpawn", room = "NorthWoods", x = 145, z = 318 },
	{ id = "MortalSpawn3", kind = "MortalSpawn", room = "NorthWoods", x = 160, z = 316 },
	{ id = "MortalSpawn4", kind = "MortalSpawn", room = "NorthWoods", x = 175, z = 318 },
	{ id = "MortalSpawn5", kind = "MortalSpawn", room = "NorthWoods", x = 190, z = 316 },
	{ id = "DeathSpawnHangar", kind = "DeathSpawn", room = "Hangar", x = 284, z = 66 },
	{ id = "DeathSpawnPaddock", kind = "DeathSpawn", room = "Paddock", x = 320, z = 175 },
	{ id = "DeathSpawnMeadow", kind = "DeathSpawn", room = "SouthMeadow", x = 40, z = 25 },
	{ id = "WetFloorCommon", kind = "WetFloor", room = "Common", x = 116, z = 74 },
	{ id = "WetFloorScullery", kind = "WetFloor", room = "Scullery", x = 158, z = 96 },
	{ id = "Exit", kind = "Exit", room = "Entrance", x = 285, z = 6 },
	-- Points de bascule hors des portes : chute en travers d'un passage (Fall), outil qui fait tomber (Tool)
	{ id = "FallStable", kind = "TippingPoint", tipping = "Fall", room = "Stable", x = 75, z = 158 },
	{ id = "FallNave", kind = "TippingPoint", tipping = "Fall", room = "Nave", x = 208, z = 170 },
	{ id = "FallOrchard", kind = "TippingPoint", tipping = "Fall", room = "Orchard", x = 50, z = 72 },
	{ id = "FallGardenGap", kind = "TippingPoint", tipping = "Fall", room = "Garden", x = 70, z = 125 },
	{ id = "FallTrack", kind = "TippingPoint", tipping = "Fall", room = "Track", x = 180, z = 230 },
	{ id = "FallPontoonSouth", kind = "TippingPoint", tipping = "Fall", room = "Pond", x = 250, z = 218 },
	{ id = "FallPontoonNorth", kind = "TippingPoint", tipping = "Fall", room = "Pond", x = 250, z = 282 },
	{ id = "FallCornCross", kind = "TippingPoint", tipping = "Fall", room = "CornField", x = 80, z = 240 },
	{ id = "FallWestLane", kind = "TippingPoint", tipping = "Fall", room = "WestLane", x = 15, z = 175 },
	{ id = "FallHaystacks", kind = "TippingPoint", tipping = "Fall", room = "Haystacks", x = 150, z = 175 },
	{ id = "ToolWorkbench", kind = "TippingPoint", tipping = "Tool", room = "Hangar", x = 300, z = 62 },
	{ id = "ToolRackFront", kind = "TippingPoint", tipping = "Tool", room = "Hangar", x = 270, z = 92 },
	{ id = "ToolWoodyard", kind = "TippingPoint", tipping = "Tool", room = "Woodyard", x = 300, z = 125 },
	{ id = "ToolStable", kind = "TippingPoint", tipping = "Tool", room = "Stable", x = 110, z = 160 },
}

-- Point de bascule de chaque porte (porte qui claque) : au sol, 1,75 stud à l'intérieur de la première pièce
-- de la porte, au milieu de l'ouverture.
do
	local byId = {}
	for _, room in FarmLayout.rooms do
		byId[room.id] = room
	end
	for _, door in FarmLayout.doors do
		if door.tipping == false or door.leaf then
			continue
		end
		local room = byId[door.rooms[1]]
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
end

-- Camionnette de fuite, au milieu de la cour, capot vers l'est
FarmLayout.car = { id = "EscapeCar", room = "Yard", x = 214, z = 110, shape = "Van" }

-- Forêt dense au-delà de la clôture (décor non praticable)
FarmLayout.scenery = {
	{ id = "ForestSouth", kind = "Forest", x0 = -40, x1 = 380, z0 = -40, z1 = 0 },
	{ id = "ForestNorth", kind = "Forest", x0 = -40, x1 = 380, z0 = 340, z1 = 380 },
	{ id = "ForestWest", kind = "Forest", x0 = -40, x1 = 0, z0 = 0, z1 = 340 },
	{ id = "ForestEast", kind = "Forest", x0 = 340, x1 = 380, z0 = 0, z1 = 340 },
}

FarmLayout.clutter = {}

return FarmLayout
