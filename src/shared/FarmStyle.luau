-- Habillage de la ferme (#165, docs/design.md « Réalisme sobre ») : ferme isolée, ancienne et mal entretenue. Palette
-- de matières vieillies (bois gris argenté, rouge de grange délavé, chaux sale, pierre, tôle rouillée), familles de
-- bâtiments (façade, soubassement, toit, menuiseries) et habillage des meubles de la ferme. Pur (aucune instance) :
-- Shared.HouseGeometry place les blocs, Server.HouseBuilder les instancie. Références : docs/captures/v165/references.
-- Teintes passées et désaturées, jamais de blanc pur : la correction de nuit (NightLighting) retire encore 45 %.
-- Passées veut dire claires : façades, sols et intérieurs gardent une valeur proche des blocs gris de #159 (un mur
-- éclairé par une lampe doit se lire de nuit) ; seuls toits, feuillage et bois goudronné restent sombres.
local FarmStyle = {}

-- Bloc d'un habillage dans le repère du meuble (même schéma que HouseStyle.Part) : x latéral, y vers le haut depuis le
-- sol, z de l'arrière vers l'avant ; shape « Ball », ou cylindre d'axe « X », « Y », « Z » ; rot en degrés.
export type Part = {
	name: string,
	surface: string,
	min: { number },
	max: { number },
	small: boolean?,
	shape: string?,
	rot: { number }?,
}

-- Cette méthode permet de décrire une surface (matériau Roblox, couleur, transparence, reflet) lorsque l'on remplit la
-- palette.
local function s(material: string, r: number, g: number, b: number, transparency: number?, reflectance: number?)
	return { material = material, color = { r, g, b }, transparency = transparency, reflectance = reflectance }
end

-- Palette de la ferme, fondue dans HouseStyle.surfaces (noms distincts de ceux de la maison v1, vérifié par les tests)
-- Tôle et fer rouillés en Metal : CorrodedMetal ressort rose saumon dans Studio quelle que soit la teinte (mesuré #165).
-- Eau en plastique sombre réfléchissant : le verre renvoyait le bleu du ciel.
FarmStyle.surfaces = {
	-- Façades
	Limewash = s("Plaster", 160, 154, 134),
	FieldStone = s("Cobblestone", 128, 122, 112),
	StoneWall = s("Cobblestone", 140, 134, 120),
	BarnRed = s("WoodPlanks", 146, 78, 64),
	BarnRedFaded = s("WoodPlanks", 150, 100, 82),
	SilverWood = s("WoodPlanks", 150, 146, 136),
	PaleBoards = s("WoodPlanks", 166, 158, 140),
	TarredWood = s("WoodPlanks", 56, 52, 48),
	OldBrick = s("Brick", 140, 100, 84),
	CorrugatedGrey = s("Metal", 114, 112, 104),
	-- Toits
	RoofSlate = s("Slate", 64, 66, 70),
	Shingles = s("Slate", 78, 70, 62),
	RustTin = s("Metal", 76, 48, 36),
	RustTinDark = s("Metal", 58, 42, 34),
	-- Menuiseries, encadrements, souches
	TrimWhite = s("WoodPlanks", 176, 168, 152),
	TrimDark = s("Wood", 62, 54, 46),
	ShutterGreen = s("WoodPlanks", 70, 82, 68),
	GrimyGlass = s("Glass", 38, 44, 46, 0.15, 0.15),
	Boards = s("WoodPlanks", 116, 98, 76),
	Chimney = s("Brick", 92, 68, 58),
	IronDark = s("Metal", 52, 48, 46),
	-- Intérieurs
	LimewashInside = s("Plaster", 158, 148, 128),
	RawPlanks = s("WoodPlanks", 130, 110, 86),
	FloorBoards = s("WoodPlanks", 112, 90, 70),
	DirtFloor = s("Ground", 108, 96, 78),
	ConcreteFloor = s("Concrete", 124, 122, 114),
	StainedConcrete = s("Concrete", 140, 138, 126),
	-- Sol et nature
	Meadow = s("Grass", 104, 108, 74),
	YardDirt = s("Ground", 114, 100, 80),
	FieldSoil = s("Ground", 94, 80, 62),
	PathMud = s("Mud", 98, 86, 68),
	ForestFloor = s("Ground", 50, 48, 40),
	Hedgerow = s("LeafyGrass", 44, 54, 38),
	PondWater = s("SmoothPlastic", 22, 28, 26, 0, 0.05),
	Bark = s("Wood", 62, 54, 46),
	Foliage1 = s("LeafyGrass", 50, 62, 40),
	Foliage2 = s("LeafyGrass", 60, 68, 42),
	Foliage3 = s("LeafyGrass", 44, 56, 38),
	BushLeaves = s("LeafyGrass", 46, 56, 38),
	BushLeavesDry = s("LeafyGrass", 66, 64, 42),
	RockGrey = s("Rock", 102, 100, 96),
	StumpWood = s("Wood", 80, 66, 52),
	CornDry = s("Grass", 128, 116, 76),
	-- Clôture, repères
	FencePost = s("Wood", 76, 64, 52),
	SiloConcrete = s("Concrete", 156, 154, 140),
	SiloDome = s("Metal", 74, 52, 40),
	MillWood = s("WoodPlanks", 132, 126, 114),
	MillSail = s("Wood", 118, 110, 96),
	-- Meubles de ferme
	Hay = s("Grass", 146, 128, 80),
	HayDark = s("Grass", 116, 100, 64),
	Manure = s("Mud", 60, 48, 36),
	Log = s("Wood", 96, 74, 54),
	LogEnd = s("Wood", 128, 102, 72),
	Rust = s("Metal", 76, 48, 36),
	FadedRed = s("Metal", 88, 44, 36),
	Tyre = s("Rubber", 36, 34, 32),
	Tarp = s("Fabric", 44, 48, 44),
	Sack = s("Fabric", 132, 118, 90),
	MilkCan = s("Metal", 98, 96, 90),
	DarkWater = s("Glass", 18, 22, 22, 0, 0.3),
	Straw = s("Fabric", 156, 136, 88),
	Cloth = s("Fabric", 82, 72, 62),
	VanPaint = s("Metal", 84, 94, 90),
}

-- Camionnette de fuite : vieille fourgonnette vert-de-gris passé (les autres blocs gardent HouseStyle.car)
FarmStyle.car = { Body = "VanPaint", Cargo = "VanPaint", Cabin = "GrimyGlass", Bumper = "IronDark" }

-- Familles de bâtiments : finitions (façade, revêtement intérieur, sol, plafond, marches), soubassement (surface et
-- hauteur, posé dans l'épaisseur de la façade), angles et encadrements de portes, toit (surface, faîtage), fenêtres
-- factices (largeur, hauteur, allège, écart, cadre, vitre, volets, part de fenêtres condamnées), portes de grange
-- coulissantes devant les grandes ouvertures.
FarmStyle.families = {
	-- Corps de ferme : chaux sale sur soubassement de pierre, ardoise, volets verts passés, encadrements de pierre
	Farmhouse = {
		facade = "Limewash",
		wall = "LimewashInside",
		floor = "FloorBoards",
		ceiling = "RawPlanks",
		step = "FloorBoards",
		plinth = { surface = "FieldStone", height = 3 },
		corner = "FieldStone",
		doorFrame = "FieldStone",
		roof = "RoofSlate",
		ridge = "TrimDark",
		windows = {
			width = 3,
			height = 4.5,
			sill = 3.2,
			spacing = 11,
			doorMargin = 1.5,
			frame = 0.35,
			frameSurface = "TrimWhite",
			glass = "GrimyGlass",
			shutters = "ShutterGreen",
			boarded = 0.3,
		},
	},
	-- Grange : rouge délavé, toit brisé en tôle rouillée, encadrements blanc sale, portes coulissantes
	Barn = {
		facade = "BarnRed",
		wall = "RawPlanks",
		floor = "DirtFloor",
		ceiling = "RawPlanks",
		step = "RawPlanks",
		plinth = { surface = "StainedConcrete", height = 1.5 },
		corner = "TrimWhite",
		doorFrame = "TrimWhite",
		roof = "RustTin",
		ridge = "RustTinDark",
		barnDoors = "BarnRed",
		windows = {
			width = 2.5,
			height = 2.5,
			sill = 5,
			spacing = 16,
			doorMargin = 2,
			frame = 0.3,
			frameSurface = "TrimWhite",
			glass = "GrimyGlass",
			boarded = 0.5,
		},
	},
	-- Étable : bois gris argenté jamais peint, haut soubassement de pierre, bardeaux sombres
	Stable = {
		facade = "SilverWood",
		wall = "RawPlanks",
		floor = "DirtFloor",
		ceiling = "RawPlanks",
		step = "RawPlanks",
		plinth = { surface = "FieldStone", height = 2.5 },
		corner = "TrimDark",
		doorFrame = "TrimDark",
		roof = "Shingles",
		ridge = "TrimDark",
		barnDoors = "SilverWood",
		windows = {
			width = 2.5,
			height = 2,
			sill = 5.5,
			spacing = 12,
			doorMargin = 2,
			frame = 0.3,
			frameSurface = "TrimDark",
			glass = "GrimyGlass",
			boarded = 0.6,
		},
	},
	-- Maison du commis : planches claires écaillées, tôle rouillée
	Bunkhouse = {
		facade = "PaleBoards",
		wall = "LimewashInside",
		floor = "FloorBoards",
		ceiling = "RawPlanks",
		plinth = { surface = "FieldStone", height = 1.5 },
		corner = "TrimDark",
		doorFrame = "TrimDark",
		roof = "RustTin",
		ridge = "RustTinDark",
		windows = {
			width = 3,
			height = 4,
			sill = 3.2,
			spacing = 9,
			doorMargin = 1.5,
			frame = 0.3,
			frameSurface = "TrimDark",
			glass = "GrimyGlass",
			boarded = 0.4,
		},
	},
	-- Hangar : tôle ondulée grise, toit de tôle à faible pente
	Hangar = {
		facade = "CorrugatedGrey",
		wall = "CorrugatedGrey",
		floor = "ConcreteFloor",
		ceiling = "RustTinDark",
		plinth = { surface = "StainedConcrete", height = 1 },
		corner = "RustTinDark",
		doorFrame = "RustTinDark",
		roof = "RustTin",
		ridge = "RustTinDark",
	},
	-- Atelier : brique passée ; sa remise à outils en bois goudronné sous le même toit
	Workshop = {
		facade = "OldBrick",
		wall = "OldBrick",
		floor = "ConcreteFloor",
		ceiling = "RawPlanks",
		corner = "OldBrick",
		doorFrame = "TrimDark",
		roof = "RustTin",
		ridge = "RustTinDark",
		windows = {
			width = 3,
			height = 3,
			sill = 4,
			spacing = 10,
			doorMargin = 1.5,
			frame = 0.3,
			frameSurface = "TrimDark",
			glass = "GrimyGlass",
			boarded = 0.3,
		},
	},
	ToolShed = {
		facade = "TarredWood",
		wall = "RawPlanks",
		floor = "DirtFloor",
		ceiling = "RawPlanks",
		corner = "TrimDark",
		doorFrame = "TrimDark",
		roof = "RustTin",
		ridge = "RustTinDark",
	},
	-- Appentis ouverts et petits abris (charretterie, poulailler, cabane) : bois gris ou goudronné, tôle ou bardeaux
	Shed = {
		facade = "SilverWood",
		wall = "RawPlanks",
		floor = "DirtFloor",
		ceiling = "RawPlanks",
		corner = "TrimDark",
		doorFrame = "TrimDark",
		roof = "RustTin",
		ridge = "RustTinDark",
	},
	Henhouse = {
		facade = "SilverWood",
		wall = "RawPlanks",
		floor = "DirtFloor",
		ceiling = "RawPlanks",
		plinth = { surface = "FieldStone", height = 1 },
		corner = "TrimDark",
		doorFrame = "TrimDark",
		roof = "RustTinDark",
		ridge = "RustTinDark",
	},
	Cabin = {
		facade = "TarredWood",
		wall = "RawPlanks",
		floor = "FloorBoards",
		ceiling = "RawPlanks",
		plinth = { surface = "FieldStone", height = 1 },
		corner = "TrimDark",
		doorFrame = "TrimDark",
		roof = "Shingles",
		ridge = "TrimDark",
		windows = {
			width = 2.5,
			height = 2.5,
			sill = 4,
			spacing = 10,
			doorMargin = 1.5,
			frame = 0.3,
			frameSurface = "TrimDark",
			glass = "GrimyGlass",
			boarded = 0.5,
		},
	},
	-- Bergerie et porcherie : murs de pierre sèche
	Sheepfold = {
		facade = "StoneWall",
		wall = "StoneWall",
		floor = "DirtFloor",
		ceiling = "RawPlanks",
		corner = "FieldStone",
		doorFrame = "TrimDark",
		roof = "RoofSlate",
		ridge = "TrimDark",
		barnDoors = "SilverWood",
		windows = {
			width = 2,
			height = 2,
			sill = 5,
			spacing = 14,
			doorMargin = 2,
			frame = 0.3,
			frameSurface = "TrimDark",
			glass = "Boards",
			boarded = 0,
		},
	},
	Pigsty = {
		facade = "StoneWall",
		wall = "StoneWall",
		floor = "DirtFloor",
		ceiling = "RawPlanks",
		corner = "FieldStone",
		doorFrame = "TrimDark",
		roof = "RustTin",
		ridge = "RustTinDark",
	},
	-- Grenier : bois goudronné sur haut soubassement de pierre (grain à l'abri de l'humidité)
	Granary = {
		facade = "BarnRedFaded",
		wall = "RawPlanks",
		floor = "FloorBoards",
		ceiling = "RawPlanks",
		plinth = { surface = "FieldStone", height = 2 },
		corner = "TrimWhite",
		doorFrame = "TrimWhite",
		roof = "RustTin",
		ridge = "RustTinDark",
	},
}

-- Sol des zones extérieures selon leur teinte (FarmLayout : ground de la région ; sans teinte, la prairie)
FarmStyle.grounds = { Meadow = "Meadow", Dirt = "YardDirt", Field = "FieldSoil" }

-- Surface des blocs sans habillage propre, par type de bloc (HouseGeometry) puis par teinte (tint d'un meuble ou
-- d'un décor)
FarmStyle.kinds = {
	Trunk = "Bark",
	Branch = "Bark",
	Canopy = "Foliage1",
	Bush = "BushLeaves",
	Clump = "BushLeavesDry",
	Rock = "RockGrey",
	Stump = "StumpWood",
	Corn = "CornDry",
	Water = "PondWater",
	Forest = "ForestFloor",
	Fence = "Hedgerow",
}
FarmStyle.tints = {
	Dirt = "YardDirt",
	Field = "FieldSoil",
	Path = "PathMud",
	Planks = "Boards",
	Stone = "FieldStone",
	Wood = "Log",
}
-- Houppiers et buissons : teintes tirées dans ces listes (bosquets moins uniformes)
FarmStyle.foliage = { "Foliage1", "Foliage2", "Foliage3" }
FarmStyle.bushes = { "BushLeaves", "BushLeaves", "BushLeavesDry" }

-- Clôture du domaine : haie haute (le mur de clôture) doublée côté intérieur d'une barrière en bois à poteaux
-- (habillage sans collision) : écart entre poteaux, recul depuis la haie, hauteur des deux lisses
FarmStyle.fence = { surface = "FencePost", spacing = 12, inset = 0.7, rails = { 1.4, 2.8 }, height = 3.4 }

-- Repères hauts : silo (béton taché, cerclages, dôme rouillé, échelle) et moulin (tour en bois, chapeau en bardeaux,
-- ailes en lattes)
FarmStyle.landmarks = {
	silo = { body = "SiloConcrete", dome = "SiloDome", hoops = "IronDark", hoopStep = 6, ladder = "IronDark" },
	mill = { tower = "MillWood", cap = "Shingles", sail = "MillSail", stock = "TrimDark", slats = 6 },
}

----------------------------------------------------------------------------------------------------------------------
-- Habillage des meubles (FarmLayout : dress = « ... ») : blocs visibles sans collision posés dans le volume du meuble,
-- qui garde sa collision (bloc plein invisible) : la carte se joue exactement comme en blocs gris.
----------------------------------------------------------------------------------------------------------------------

-- Cette méthode permet d'ajouter un bloc d'habillage décrit par ses coins locaux lorsque l'on compose un meuble ;
-- shape et rot sont facultatifs.
local function add(
	parts: { Part },
	name: string,
	surface: string,
	x0: number,
	y0: number,
	z0: number,
	x1: number,
	y1: number,
	z1: number,
	shape: string?,
	rot: { number }?
)
	table.insert(
		parts,
		{ name = name, surface = surface, min = { x0, y0, z0 }, max = { x1, y1, z1 }, shape = shape, rot = rot }
	)
end

-- Cette méthode permet de poser une roue (cylindre d'axe z) centrée en (x, z), de diamètre dia et d'épaisseur t,
-- lorsque l'on habille une charrette ou une machine.
local function wheel(parts: { Part }, name: string, surface: string, x: number, z: number, dia: number, t: number)
	add(parts, name, surface, x - dia / 2, 0, z - t / 2, x + dia / 2, dia, z + t / 2, "Z")
end

-- Cette méthode permet de construire une meule de foin (grosses bottes empilées, la dernière rangée en retrait, une
-- bâche sombre à moitié glissée) lorsque le meuble est une meule de la cour ou des prés.
local function hayStack(w: number, h: number, d: number, rnd: () -> number): { Part }
	local parts = {}
	local layers = 3
	local lh = h / layers
	for i = 1, layers do
		local y0, y1 = (i - 1) * lh, i * lh
		local inset = (i - 1) * 0.35
		local split = -w / 2 + w * (0.4 + rnd() * 0.2)
		local surface = if i % 2 == 0 then "HayDark" else "Hay"
		add(parts, "Bale" .. i .. "A", surface, -w / 2 + inset, y0, -d / 2 + inset, split - 0.05, y1, d / 2 - inset)
		add(parts, "Bale" .. i .. "B", "Hay", split + 0.05, y0, -d / 2 + inset, w / 2 - inset, y1, d / 2 - inset)
	end
	add(parts, "Tarp", "Tarp", -w / 2 + 0.6, h - 0.15, -d / 2 + 0.5, w * 0.15, h, d / 2 - 0.5, nil, { 0, 0, -4 })
	return parts
end

-- Cette méthode permet de construire une botte ronde couchée (cylindre d'axe x) lorsque le meuble est une botte isolée
-- qui porte un emplacement d'objectif (sommet à la hauteur du meuble).
local function hayBale(w: number, h: number, d: number): { Part }
	local parts = {}
	local dia = math.min(h, d)
	add(parts, "Bale", "Hay", -w / 2 + 0.2, 0, -dia / 2, w / 2 - 0.2, dia, dia / 2, "X")
	add(parts, "Wrap", "HayDark", -w / 4, 0, -dia / 2 - 0.02, w / 4, dia, dia / 2 + 0.02, "X")
	return parts
end

-- Cette méthode permet de construire des bottes de paille rectangulaires (deux rangs, le second en retrait) lorsque le
-- meuble est du foin rangé dans une grange ou un fenil.
local function hayBales(w: number, h: number, d: number, rnd: () -> number): { Part }
	local parts = {}
	local mid = h * 0.5
	add(parts, "Low", "Hay", -w / 2, 0, -d / 2, w / 2, mid, d / 2)
	local shift = (rnd() - 0.5) * w * 0.2
	add(parts, "High", "HayDark", -w / 2 + 0.4 + shift, mid, -d / 2 + 0.3, w / 2 - 0.4 + shift, h, d / 2 - 0.3)
	return parts
end

-- Cette méthode permet de construire un tas de fumier (masse brune en gradins arrondis, paille sur le dessus) lorsque
-- le meuble est le fumier de la cour.
local function manure(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Base", "Manure", -w / 2, 0, -d / 2, w / 2, h * 0.45, d / 2)
	add(parts, "Mound", "Manure", -w / 2 + 0.8, h * 0.45, -d / 2 + 0.7, w / 2 - 0.8, h * 0.8, d / 2 - 0.7)
	add(parts, "Top", "HayDark", -w / 2 + 2, h * 0.8, -d / 2 + 1.8, w / 2 - 2.2, h, d / 2 - 1.6)
	add(parts, "Fork", "TrimDark", w / 2 - 2, h * 0.4, -0.1, w / 2 - 1.8, h, 0.1, nil, { 0, 0, -18 })
	return parts
end

-- Cette méthode permet de construire un tas de bois sous son auvent de tôle (bûches en rangs décalés, poteaux, toit en
-- pente) lorsque le meuble est une réserve de bois.
local function woodpile(w: number, h: number, d: number): { Part }
	local parts = {}
	local rows = math.max(2, math.floor(h / 2.2))
	local stack = if h > 4 then h - 1.6 else h
	for i = 1, rows do
		local y0, y1 = (i - 1) * stack / rows, i * stack / rows
		local inset = if i % 2 == 0 then 0.15 else 0
		add(
			parts,
			"Logs" .. i,
			if i % 2 == 0 then "LogEnd" else "Log",
			-w / 2 + inset,
			y0,
			-d / 2,
			w / 2 - inset,
			y1,
			d / 2
		)
	end
	if h > 4 then
		-- Auvent : deux poteaux à l'avant, tôle inclinée vers l'avant
		for i, z in { -d / 2 + 0.2, d / 2 - 0.4 } do
			add(parts, "Post" .. i, "TrimDark", w / 2 - 0.4, 0, z, w / 2, h - 0.6, z + 0.2)
		end
		add(parts, "Cover", "RustTinDark", -w / 2, h - 0.45, -d / 2, w / 2, h - 0.3, d / 2, nil, { 0, 0, -9 })
	end
	return parts
end

-- Cette méthode permet de construire une charrette (plateau, ridelles, deux roues, brancards au sol) lorsque le meuble
-- est une charrette ou une remorque.
local function cart(w: number, h: number, d: number): { Part }
	local parts = {}
	local dia = math.min(h * 0.8, d * 0.7)
	local bed = dia * 0.55
	add(parts, "Bed", "Boards", -w / 2 + 0.6, bed, -d / 2 + 0.6, w / 2 - 1.4, bed + 0.4, d / 2 - 0.6)
	add(parts, "SideA", "Boards", -w / 2 + 0.6, bed + 0.4, -d / 2 + 0.6, w / 2 - 1.4, h, -d / 2 + 0.9)
	add(parts, "SideB", "Boards", -w / 2 + 0.6, bed + 0.4, d / 2 - 0.9, w / 2 - 1.4, h, d / 2 - 0.6)
	add(parts, "Back", "Boards", -w / 2 + 0.6, bed + 0.4, -d / 2 + 0.9, -w / 2 + 0.9, h * 0.85, d / 2 - 0.9)
	wheel(parts, "WheelA", "TrimDark", -w * 0.1, -d / 2 + 0.3, dia, 0.5)
	wheel(parts, "WheelB", "TrimDark", -w * 0.1, d / 2 - 0.3, dia, 0.5)
	add(parts, "ShaftA", "TrimDark", w / 2 - 1.4, 0, -d / 2 + 1, w / 2, 0.3, -d / 2 + 1.3, nil, { 0, 0, 6 })
	add(parts, "ShaftB", "TrimDark", w / 2 - 1.4, 0, d / 2 - 1.3, w / 2, 0.3, d / 2 - 1, nil, { 0, 0, 6 })
	return parts
end

-- Cette méthode permet de construire un chariot à foin (grand plateau sur quatre roues, chargement de foin) lorsque le
-- meuble est la charrette de foin du chemin.
local function hayWagon(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Bed", "Boards", -w / 2, 2, -d / 2, w / 2, 2.4, d / 2)
	for i, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		wheel(parts, "Wheel" .. i, "TrimDark", c[1] * (w / 2 - 1.6), c[2] * (d / 2 - 0.3), 2.6, 0.4)
	end
	add(parts, "Load", "Hay", -w / 2 + 0.3, 2.4, -d / 2 + 0.3, w / 2 - 0.3, h - 1.2, d / 2 - 0.3)
	add(parts, "LoadTop", "HayDark", -w / 2 + 0.9, h - 1.2, -d / 2 + 0.8, w / 2 - 0.9, h, d / 2 - 0.8)
	return parts
end

-- Cette méthode permet de construire la carcasse d'une moissonneuse (caisse rouillée sur ses roues, cabine, coupe
-- basse à l'avant, trémie, goulotte de vidange) lorsque le meuble est l'épave du potager.
local function combine(w: number, h: number, d: number): { Part }
	local parts = {}
	-- x : longueur de la machine (coupe à l'avant, +x)
	add(parts, "Body", "FadedRed", -w / 2 + 1, 1.8, -d / 2 + 1.4, w / 2 - 4, h * 0.62, d / 2 - 1.4)
	-- Trémie jusqu'en haut du volume : on ne tient jamais en l'air au-dessus de la machine
	add(parts, "Tank", "Rust", -w / 2 + 1.2, h * 0.62, -d / 2 + 1.5, w / 2 - 6.5, h, d / 2 - 1.5)
	add(parts, "Cab", "GrimyGlass", w / 2 - 7, h * 0.62, -1.4, w / 2 - 4.4, h, 1.4)
	add(parts, "CabRoof", "FadedRed", w / 2 - 7.2, h - 0.3, -1.6, w / 2 - 4.2, h, 1.6)
	add(parts, "Header", "Rust", w / 2 - 3.2, 0.3, -d / 2, w / 2, 2.2, d / 2)
	add(parts, "Reel", "IronDark", w / 2 - 2.6, 2.2, -d / 2 + 0.3, w / 2 - 0.6, 3.4, d / 2 - 0.3, "Z")
	wheel(parts, "FrontA", "Tyre", w / 2 - 6, -d / 2 + 0.8, 3.6, 1.2)
	wheel(parts, "FrontB", "Tyre", w / 2 - 6, d / 2 - 0.8, 3.6, 1.2)
	wheel(parts, "RearA", "Tyre", -w / 2 + 2.6, -d / 2 + 1.1, 2.4, 0.9)
	wheel(parts, "RearB", "Tyre", -w / 2 + 2.6, d / 2 - 1.1, 2.4, 0.9)
	add(
		parts,
		"Auger",
		"Rust",
		-w / 2 + 2,
		h * 0.7,
		-d / 2 + 0.2,
		-w / 2 + 2.6,
		h * 0.76,
		d / 2 - 0.6,
		nil,
		{ 0, 30, 0 }
	)
	return parts
end

-- Cette méthode permet de construire un tracteur (capot, grandes roues arrière, petites roues avant, siège, pot
-- d'échappement) lorsque le meuble est le tracteur du hangar ou son épave.
local function tractor(w: number, h: number, d: number): { Part }
	local parts = {}
	-- z : longueur du tracteur (capot vers l'avant, +z)
	local rear = math.min(h * 0.75, d * 0.42)
	add(parts, "Hood", "FadedRed", -w / 2 + 1.4, 1.4, -d / 2 + rear * 0.5, w / 2 - 1.4, h * 0.55, d / 2 - 0.4)
	add(parts, "Seat", "IronDark", -0.6, h * 0.5, -d / 2 + 0.4, 0.6, h * 0.62, -d / 2 + 1.4)
	add(parts, "Fender", "Rust", -w / 2 + 0.2, rear, -d / 2 + 0.2, w / 2 - 0.2, rear + 0.2, -d / 2 + rear)
	-- Roues sur un essieu en x (cylindres d'axe x) : grandes à l'arrière, petites à l'avant
	local front = rear * 0.5
	for _, wh in
		{
			{ "RearA", -w / 2 + 0.6, -d / 2 + rear / 2 + 0.2, rear, 1.1 },
			{ "RearB", w / 2 - 0.6, -d / 2 + rear / 2 + 0.2, rear, 1.1 },
			{ "FrontA", -w / 2 + 1.1, d / 2 - front / 2 - 0.4, front, 0.8 },
			{ "FrontB", w / 2 - 1.1, d / 2 - front / 2 - 0.4, front, 0.8 },
		}
	do
		local x, z, dia, t = wh[2], wh[3], wh[4], wh[5]
		x = math.clamp(x, -w / 2 + t / 2, w / 2 - t / 2)
		add(parts, wh[1], "Tyre", x - t / 2, 0, z - dia / 2, x + t / 2, dia, z + dia / 2, "X")
	end
	add(parts, "Exhaust", "IronDark", 0.6, h * 0.55, d / 2 - 2, 0.9, h, d / 2 - 1.7)
	-- Cabine à arceaux sur l'arrière, toit en haut du volume : on ne tient jamais en l'air au-dessus du tracteur
	for i, x in { -w / 2 + 0.6, w / 2 - 0.85 } do
		add(parts, "Post" .. i, "IronDark", x, rear, -d / 2 + 0.4, x + 0.25, h - 0.2, -d / 2 + 0.65)
	end
	add(parts, "CabRoof", "FadedRed", -w / 2 + 0.4, h - 0.25, -d / 2 + 0.2, w / 2 - 0.4, h, -d / 2 + rear + 0.6)
	return parts
end

-- Cette méthode permet de construire une machine agricole basse (bâti, dents, deux roues) lorsque le meuble est un
-- semoir, une charrue ou une batteuse.
local function implement(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Frame", "Rust", -w / 2 + 0.4, h * 0.45, -d / 2 + 0.6, w / 2 - 0.4, h * 0.65, d / 2 - 0.6)
	add(parts, "Hopper", "FadedRed", -w / 2 + 1, h * 0.65, -d / 4, w / 2 - 1, h, d / 4)
	local dia = math.min(h * 0.9, 3)
	wheel(parts, "WheelA", "IronDark", 0, -d / 2 + 0.3, dia, 0.4)
	wheel(parts, "WheelB", "IronDark", 0, d / 2 - 0.3, dia, 0.4)
	for i = 1, 4 do
		local x = -w / 2 + w * i / 5
		add(parts, "Tine" .. i, "IronDark", x - 0.1, 0, -0.1, x + 0.1, h * 0.45, 0.1)
	end
	return parts
end

-- Cette méthode permet de construire une batteuse (caisse en bois rouge passé, toit arrondi, goulotte, roues) lorsque
-- le meuble est la batteuse de la grange.
local function thresher(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Body", "BarnRedFaded", -w / 2 + 0.6, 1, -d / 2 + 0.6, w / 2 - 0.6, h * 0.8, d / 2 - 0.6)
	add(parts, "Top", "Rust", -w / 2 + 0.8, h * 0.8, -d / 2 + 1, w / 2 - 0.8, h, d / 2 - 1, "X")
	add(parts, "Chute", "Rust", w / 2 - 1.4, h * 0.5, -0.6, w / 2, h * 0.75, 0.6)
	for i, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		wheel(parts, "Wheel" .. i, "IronDark", c[1] * (w / 2 - 1.6), c[2] * (d / 2 - 0.3), 2, 0.4)
	end
	return parts
end

-- Cette méthode permet de construire une épave de voiture sur cales (caisse rouillée, vitres sales, cales de bois)
-- lorsque le meuble est la voiture de l'atelier.
local function carWreck(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Body", "Rust", -w / 2 + 0.2, 1, -d / 2 + 0.2, w / 2 - 0.2, h * 0.6, d / 2 - 0.2)
	add(parts, "Cabin", "GrimyGlass", -w / 2 + 0.6, h * 0.6, -d / 4, w / 2 - 0.6, h, d / 6)
	for i, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		local x, z = c[1] * (w / 2 - 1), c[2] * (d / 2 - 2)
		add(parts, "Block" .. i, "Boards", x - 0.6, 0, z - 0.6, x + 0.6, 1, z + 0.6)
	end
	return parts
end

-- Cette méthode permet de construire un abri de planches (cabanon, toit en pente de tôle) lorsque le meuble est l'abri
-- de l'étang.
local function shed(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Walls", "SilverWood", -w / 2 + 0.3, 0, -d / 2 + 0.3, w / 2 - 0.3, h - 0.9, d / 2 - 0.3)
	add(parts, "Door", "TarredWood", -1.2, 0, d / 2 - 0.3, 1.2, h - 2.6, d / 2 - 0.1)
	add(parts, "Roof", "RustTinDark", -w / 2, h - 0.9, -d / 2, w / 2, h - 0.6, d / 2, nil, { -9, 0, 0 })
	add(parts, "Ridge", "SilverWood", -w / 2 + 0.3, h - 0.9, -d / 2 + 0.3, w / 2 - 0.3, h - 0.3, -d / 2 + 1)
	return parts
end

-- Cette méthode permet de construire une auge (bac épais, creux sombre) en pierre ou en bois lorsque le meuble est un
-- abreuvoir, une auge ou un lavoir.
local function trough(surface: string)
	return function(w: number, h: number, d: number): { Part }
		local parts = {}
		add(parts, "Body", surface, -w / 2, 0, -d / 2, w / 2, h, d / 2)
		local m = math.min(0.35, w / 6, d / 6)
		add(parts, "Water", "DarkWater", -w / 2 + m, h - 0.3, -d / 2 + m, w / 2 - m, h + 0.02, d / 2 - m)
		return parts
	end
end

-- Cette méthode permet de construire un muret de pierres sèches (assises irrégulières, couronnement, brèche) lorsque le
-- meuble est un mur bas du potager, de l'entrée ou de la porcherie.
local function lowWall(w: number, h: number, d: number, rnd: () -> number): { Part }
	local parts = {}
	local courses = 2
	for i = 1, courses do
		local y0, y1 = (i - 1) * h * 0.4, i * h * 0.4
		local inset = (rnd() - 0.5) * 0.1
		add(
			parts,
			"Course" .. i,
			if i == 1 then "FieldStone" else "StoneWall",
			-w / 2,
			y0,
			-d / 2 + inset,
			w / 2,
			y1,
			d / 2 + inset
		)
	end
	-- Couronnement par tronçons le long du mur, l'un manquant (mur abîmé)
	local long = math.max(w, d)
	local pieces = math.max(2, math.floor(long / 4))
	local gap = math.floor(rnd() * pieces) + 1
	for k = 1, pieces do
		if k ~= gap or pieces < 3 then
			local a, b = -long / 2 + (k - 1) * long / pieces + 0.05, -long / 2 + k * long / pieces - 0.05
			if w >= d then
				add(parts, "Cap" .. k, "FieldStone", a, h * 0.8, -d / 2 + 0.05, b, h, d / 2 - 0.05)
			else
				add(parts, "Cap" .. k, "FieldStone", -w / 2 + 0.05, h * 0.8, a, w / 2 - 0.05, h, b)
			end
		end
	end
	return parts
end

-- Cette méthode permet de construire un puits (margelle de pierre, eau noire, deux montants et leur toit) lorsque le
-- meuble est le puits du potager ; montants et toit dépassent le volume (habillage sans collision).
local function well(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Rim", "FieldStone", -w / 2, 0, -d / 2, w / 2, h, d / 2, "Y")
	add(parts, "Water", "DarkWater", -w / 2 + 0.5, h - 0.4, -d / 2 + 0.5, w / 2 - 0.5, h - 0.3, d / 2 - 0.5, "Y")
	add(parts, "PostA", "TrimDark", -w / 2 + 0.1, h, -0.15, -w / 2 + 0.4, h + 3, 0.15)
	add(parts, "PostB", "TrimDark", w / 2 - 0.4, h, -0.15, w / 2 - 0.1, h + 3, 0.15)
	add(parts, "Beam", "TrimDark", -w / 2 + 0.1, h + 2.2, -0.12, w / 2 - 0.1, h + 2.45, 0.12, "X")
	add(parts, "RoofA", "Shingles", -w / 2 - 0.3, h + 3, -1.4, w / 2 + 0.3, h + 3.15, 0.1, nil, { 30, 0, 0 })
	add(parts, "RoofB", "Shingles", -w / 2 - 0.3, h + 3, -0.1, w / 2 + 0.3, h + 3.15, 1.4, nil, { -30, 0, 0 })
	return parts
end

-- Cette méthode permet de construire le socle de pierre du calvaire (deux degrés) lorsque le meuble est le calvaire du
-- carrefour.
local function plinth(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Step", "FieldStone", -w / 2, 0, -d / 2, w / 2, h * 0.45, d / 2)
	add(parts, "Block", "StoneWall", -w / 2 + 0.5, h * 0.45, -d / 2 + 0.5, w / 2 - 0.5, h, d / 2 - 0.5)
	return parts
end

-- Cette méthode permet de construire une croix de pierre (fût, traverse qui déborde du volume) lorsque le meuble est la
-- croix du calvaire.
local function cross(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Shaft", "StoneWall", -w / 2 + 0.15, 0, -d / 2 + 0.15, w / 2 - 0.15, h, d / 2 - 0.15)
	add(parts, "Arm", "StoneWall", -1.2, h * 0.65, -d / 2 + 0.15, 1.2, h * 0.65 + 0.6, d / 2 - 0.15)
	return parts
end

-- Cette méthode permet de construire le mât d'un épouvantail (piquet, chemise en loques, tête de toile, chapeau)
-- lorsque le meuble est l'épouvantail du champ ; tête et chemise débordent du piquet.
local function scarecrow(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Pole", "TrimDark", -w / 2 + 0.1, 0, -d / 2 + 0.1, w / 2 - 0.1, h - 0.6, d / 2 - 0.1)
	add(parts, "Shirt", "Cloth", -0.9, h * 0.45, -0.45, 0.9, h * 0.78, 0.45)
	add(parts, "Head", "Sack", -0.75, h - 1.6, -0.75, 0.75, h - 0.1, 0.75, "Ball")
	add(parts, "Hat", "TrimDark", -1.1, h - 0.45, -1.1, 1.1, h - 0.3, 1.1, "Y")
	add(parts, "Crown", "TrimDark", -0.55, h - 0.3, -0.55, 0.55, h + 0.3, 0.55, "Y")
	return parts
end

-- Cette méthode permet de construire les bras d'un épouvantail (traverse, manches en loques, mains de paille) lorsque
-- le meuble est la traverse de l'épouvantail.
local function scarecrowArms(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Bar", "TrimDark", -w / 2, 0.1, -d / 2 + 0.1, w / 2, h - 0.1, d / 2 - 0.1)
	add(parts, "Sleeves", "Cloth", -w / 2 + 0.5, -0.1, -d / 2, w / 2 - 0.5, h + 0.1, d / 2)
	add(parts, "StrawA", "Straw", -w / 2, -0.4, -0.2, -w / 2 + 0.5, h * 0.5, 0.2)
	add(parts, "StrawB", "Straw", w / 2 - 0.5, -0.4, -0.2, w / 2, h * 0.5, 0.2)
	return parts
end

-- Cette méthode permet de construire des sacs (trois sacs de toile tassés) lorsque le meuble est un tas de sacs de
-- grain.
local function sacks(w: number, h: number, d: number, rnd: () -> number): { Part }
	local parts = {}
	add(parts, "SackA", "Sack", -w / 2, 0, -d / 2, 0, h * 0.55, d / 2)
	add(parts, "SackB", "Sack", 0.05, 0, -d / 2 + 0.2, w / 2, h * 0.5, d / 2 - 0.1)
	local shift = (rnd() - 0.5) * w * 0.3
	add(parts, "SackC", "Hay", -w / 4 + shift, h * 0.5, -d / 2 + 0.3, w / 4 + shift, h, d / 2 - 0.3)
	return parts
end

-- Cette méthode permet de construire des bidons de lait (cylindres debout) lorsque le meuble est la laiterie.
local function churns(w: number, h: number, d: number): { Part }
	local parts = {}
	for i, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		local x, z, r = c[1] * w / 4, c[2] * d / 4, math.min(w, d) / 4 - 0.1
		add(parts, "Can" .. i, "MilkCan", x - r, 0, z - r, x + r, h * (0.8 + 0.05 * (i % 3)), z + r, "Y")
	end
	return parts
end

-- Cette méthode permet de construire une table de ferme (plateau épais, quatre pieds) lorsque le meuble est une table.
local function farmTable(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Top", "Boards", -w / 2, h - 0.35, -d / 2, w / 2, h, d / 2)
	for i, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		local x, z = c[1] * (w / 2 - 0.4), c[2] * (d / 2 - 0.4)
		add(parts, "Leg" .. i, "TrimDark", x - 0.2, 0, z - 0.2, x + 0.2, h - 0.35, z + 0.2)
	end
	return parts
end

-- Cette méthode permet de construire des lits superposés (montants, deux couchettes et leurs matelas) lorsque le meuble
-- est le dortoir du commis.
local function bunks(w: number, h: number, d: number): { Part }
	local parts = {}
	for i, x in { -w / 2, w / 2 - 0.3 } do
		add(parts, "PostA" .. i, "TrimDark", x, 0, -d / 2, x + 0.3, h, -d / 2 + 0.3)
		add(parts, "PostB" .. i, "TrimDark", x, 0, d / 2 - 0.3, x + 0.3, h, d / 2)
	end
	for i, y in { 0.8, h * 0.62 } do
		add(parts, "Frame" .. i, "Boards", -w / 2 + 0.3, y, -d / 2, w / 2 - 0.3, y + 0.3, d / 2)
		add(parts, "Mattress" .. i, "Sack", -w / 2 + 0.4, y + 0.3, -d / 2 + 0.2, w / 2 - 0.4, y + 0.7, d / 2 - 0.2)
	end
	return parts
end

-- Cette méthode permet de construire une barrière d'enclos en planches (poteaux et trois lisses) lorsque le meuble est
-- une cloison de case ou d'enclos ; la cloison suit la plus grande dimension du meuble.
local function hurdle(solid: boolean)
	return function(w: number, h: number, d: number): { Part }
		local parts = {}
		local long = math.max(w, d)
		local alongX = w >= d
		-- Cette méthode permet d'ajouter un bloc décrit le long de la cloison (a, b) lorsque la cloison court en x ou en z.
		local function strip(name: string, surface: string, a: number, b: number, y0: number, y1: number, inset: number)
			if alongX then
				add(parts, name, surface, a, y0, -d / 2 + inset, b, y1, d / 2 - inset)
			else
				add(parts, name, surface, -w / 2 + inset, y0, a, w / 2 - inset, y1, b)
			end
		end
		local posts = math.max(2, math.floor(long / 5) + 1)
		for k = 1, posts do
			local u = -long / 2 + (long - 0.4) * (k - 1) / (posts - 1)
			strip("Post" .. k, "TrimDark", u, u + 0.4, 0, h, 0)
		end
		if solid then
			strip("Boards", "SilverWood", -long / 2, long / 2, 0.3, h - 0.3, 0.1)
		else
			for i, y in { 0.2, 0.5, 0.8 } do
				strip("Rail" .. i, "SilverWood", -long / 2, long / 2, h * y - 0.2, h * y + 0.2, 0.1)
			end
		end
		return parts
	end
end

-- Cette méthode permet de construire un râtelier à foin (bac à barreaux, foin dedans) lorsque le meuble est le
-- râtelier de la bergerie.
local function hayRack(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Hay", "HayDark", -w / 2 + 0.2, h * 0.4, -d / 2 + 0.1, w / 2 - 0.2, h * 0.85, d / 2 - 0.1)
	add(parts, "RailLow", "TrimDark", -w / 2, h * 0.35, -d / 2, w / 2, h * 0.45, d / 2)
	add(parts, "RailHigh", "TrimDark", -w / 2, h - 0.2, -d / 2, w / 2, h, d / 2)
	for i, x in { -w / 2, w / 2 - 0.3 } do
		add(parts, "Leg" .. i, "TrimDark", x, 0, -d / 2, x + 0.3, h, d / 2)
	end
	return parts
end

-- Cette méthode permet de construire des perchoirs (deux tréteaux et trois barres en gradins) lorsque le meuble est le
-- poulailler.
local function perches(w: number, h: number, d: number): { Part }
	local parts = {}
	for i, x in { -w / 2, w / 2 - 0.3 } do
		add(parts, "Trestle" .. i, "TrimDark", x, 0, -d / 2, x + 0.3, h, d / 2)
	end
	for i = 1, 3 do
		local y, z = h * i / 3 - 0.15, -d / 2 + (d - 0.3) * (3 - i) / 2
		add(parts, "Bar" .. i, "SilverWood", -w / 2, y - 0.15, z, w / 2, y + 0.15, z + 0.3)
	end
	return parts
end

-- Cette méthode permet de construire un poêle en fonte (corps, pieds, tuyau) lorsque le meuble est le poêle de la
-- cabane.
local function stove(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Body", "IronDark", -w / 2 + 0.2, 0.5, -d / 2 + 0.2, w / 2 - 0.2, h * 0.6, d / 2 - 0.2)
	add(parts, "Feet", "IronDark", -w / 2 + 0.4, 0, -d / 2 + 0.4, w / 2 - 0.4, 0.5, d / 2 - 0.4)
	add(parts, "Pipe", "IronDark", -0.3, h * 0.6, -d / 2 + 0.3, 0.3, h, -d / 2 + 0.9, "Y")
	return parts
end

-- Cette méthode permet de construire un coffre à grain (caisse de planches, couvercle) lorsque le meuble est le coffre
-- du grenier.
local function grainBin(w: number, h: number, d: number): { Part }
	local parts = {}
	add(parts, "Body", "Boards", -w / 2 + 0.1, 0, -d / 2 + 0.1, w / 2 - 0.1, h - 0.3, d / 2 - 0.1)
	add(parts, "Lid", "TrimDark", -w / 2, h - 0.3, -d / 2, w / 2, h, d / 2)
	return parts
end

-- Habillages de la ferme par nom (FarmLayout : dress) ; un nom absent est cherché dans HouseStyle.furniture
FarmStyle.dressings = {
	HayStack = hayStack,
	HayBale = hayBale,
	HayBales = hayBales,
	Manure = manure,
	Woodpile = woodpile,
	Cart = cart,
	HayWagon = hayWagon,
	Combine = combine,
	Tractor = tractor,
	Implement = implement,
	Thresher = thresher,
	CarWreck = carWreck,
	Shed = shed,
	StoneTrough = trough("FieldStone"),
	WoodTrough = trough("Boards"),
	LowWall = lowWall,
	Well = well,
	Plinth = plinth,
	Cross = cross,
	Scarecrow = scarecrow,
	ScarecrowArms = scarecrowArms,
	Sacks = sacks,
	Churns = churns,
	FarmTable = farmTable,
	Bunks = bunks,
	Hurdle = hurdle(false),
	StallBoards = hurdle(true),
	HayRack = hayRack,
	Perches = perches,
	Stove = stove,
	GrainBin = grainBin,
}

return FarmStyle
