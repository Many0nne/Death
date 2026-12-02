-- Construit la carte en blocs à partir de la description partagée (Shared.FarmLayout → Shared.HouseGeometry ; un bloc
-- sans surface Shared.HouseStyle garde le gris du prototype, teinté selon son type). La ferme v2 est habillée par
-- Shared.FarmStyle (#165) ; la maison v1 habillée reste constructible (tests/fixtures/HouseLayout.luau).
-- Tout est généré au démarrage : rien de la carte n'est gardé dans Studio. Tags et attributs : Shared.MapTags.
-- Le modèle garde le nom « House » (lu par les services et les outils).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local FarmLayout = require(ReplicatedStorage.Shared.FarmLayout)
local HouseGeometry = require(ReplicatedStorage.Shared.HouseGeometry)
local HouseStyle = require(ReplicatedStorage.Shared.HouseStyle)
local NightLighting = require(ReplicatedStorage.Shared.NightLighting)

local HouseBuilder = {}

HouseBuilder.MODEL_NAME = "House"

-- Gris du prototype par type de bloc : sols plus sombres que les murs, marches claires pour lire l'escalier dans
-- la pénombre.
local COLORS = {
	Floor = Color3.fromRGB(92, 92, 96),
	Ceiling = Color3.fromRGB(96, 96, 100),
	Wall = Color3.fromRGB(150, 150, 154),
	Step = Color3.fromRGB(140, 140, 144),
	Landing = Color3.fromRGB(140, 140, 144),
	Partition = Color3.fromRGB(135, 135, 139),
	Prop = Color3.fromRGB(104, 104, 108),
	DoorLeaf = Color3.fromRGB(62, 62, 66),
	Car = Color3.fromRGB(88, 88, 94),
	-- Dehors : terrain et haie à peine verdis, rue plus sombre que tout le reste
	Ground = Color3.fromRGB(78, 84, 76),
	Fence = Color3.fromRGB(70, 80, 70),
	Lawn = Color3.fromRGB(72, 78, 70),
	Street = Color3.fromRGB(52, 52, 56),
	-- Ferme (teintes à peine marquées, pour lire le terrain dans le gris) : terre battue, champ, allées, planches
	Dirt = Color3.fromRGB(88, 82, 74),
	Field = Color3.fromRGB(80, 76, 66),
	Path = Color3.fromRGB(96, 90, 80),
	Planks = Color3.fromRGB(84, 78, 70),
	Stone = Color3.fromRGB(118, 118, 120),
	Wood = Color3.fromRGB(86, 80, 74),
	Forest = Color3.fromRGB(58, 64, 58),
	Trunk = Color3.fromRGB(70, 66, 62),
	Canopy = Color3.fromRGB(56, 66, 58),
	Corn = Color3.fromRGB(104, 104, 86),
	Water = Color3.fromRGB(46, 54, 66),
	-- Éléments naturels et repères (#159) : rochers clairs, buissons plus sombres que les houppiers, silo et moulin
	-- très clairs (lisibles de loin dans la nuit)
	Rock = Color3.fromRGB(112, 112, 116),
	Bush = Color3.fromRGB(50, 62, 52),
	Stump = Color3.fromRGB(70, 66, 62),
	Branch = Color3.fromRGB(70, 66, 62),
	Landmark = Color3.fromRGB(138, 136, 130),
	Hill = Color3.fromRGB(74, 82, 72),
}

-- Teintes lues par les tests (chaque teinte de HouseGeometry.TINTS en a une)
HouseBuilder.COLORS = COLORS

-- Dossiers des blocs sans pièce : décor hors de la carte (rue, terrains voisins) et limite invisible du terrain
HouseBuilder.SCENERY_FOLDER = "Scenery"
HouseBuilder.BOUNDS_FOLDER = "Bounds"

-- Blocs invisibles, avec leurs collisions : un volume de pièce ne gêne ni le joueur, ni le contact, ni les rayons
-- (faisceau de lampe torche) ; un ancrage reste détectable (Touched, GetPartsInPart) sans bloquer le passage.
-- Aucun SpawnLocation dans la maison : les joueurs apparaissent dans la zone d'attente (Server.WaitingZone) et
-- Server.MatchSpawner les place sur les ancrages d'apparition au début de la manche.
local INVISIBLE = {
	Zone = { CanCollide = false, CanTouch = false, CanQuery = false },
	Anchor = { CanCollide = false, CanTouch = true, CanQuery = true },
	-- Limite du terrain : arrête les joueurs, jamais un rayon (vue, lampe torche)
	Boundary = { CanCollide = true, CanTouch = false, CanQuery = false },
	-- Barrière posée sur l'eau : comme la limite du terrain
	Barrier = { CanCollide = true, CanTouch = false, CanQuery = false },
	-- Volume d'émission de la brume au sol
	Mist = { CanCollide = false, CanTouch = false, CanQuery = false },
	-- Volume d'un meuble habillé : porte ses tags (pièges, disjoncteur) et sert de zone de contact ; ses blocs visibles
	-- (frères dans le modèle du meuble) arrêtent joueurs et rayons
	Hitbox = { CanCollide = false, CanTouch = true, CanQuery = false },
}

-- Blocs d'habillage visibles qui ne gênent rien : ni le joueur, ni un rayon, ni la lumière (abat-jour autour d'une
-- ampoule, fenêtre factice dans un mur, tapis, petits objets des garnitures #38). Les petits objets d'un meuble (livres,
-- bouteilles) sont traités de même.
local DECORATIVE = { Fixture = true, Window = true, Decor = true, Clutter = true, Clump = true }
-- Habillage de la ferme (#165) qui ne gêne pas le joueur mais porte une ombre : encadrements, planches d'angle, portes
-- de grange, barrière, cerclages, ailes du moulin (Trim) ne gênent pas non plus les rayons ; les blocs visibles d'un
-- meuble habillé (Dressing) arrêtent les rayons (lampe torche, vue) comme le meuble gris : les rayons du jeu sautent
-- son volume plein, invisible (LineOfSight, DeathSight ignorent un bloc transparent)
local TRIM = { Trim = true, Dressing = true }
-- Toits, pignons, rehausses, souches : arrêtent les rayons (lampe torche, vue) et la lumière, jamais le joueur (aucun
-- toit ne sert de marchepied)
local ROOF = { Roof = true }
-- Blocs visibles qu'on traverse : maïs, buissons, houppier et branches des arbres, surface de l'eau (la barrière
-- invisible arrête le joueur). Le maïs et les buissons cachent la vue aussi pour le jeu : ils arrêtent les rayons de
-- vue (lampe torche, vue des bots, invites) ; les autres les laissent passer
local VEIL = { Corn = true, Canopy = true, Water = true, Bush = true, Branch = true }
local BLOCKS_SIGHT = { Corn = true, Bush = true }

-- Brume au sol : particules de fumée lentes, larges et très transparentes, au ras du sol
local MIST = {
	texture = "rbxasset://textures/particles/smoke_main.dds",
	rate = 3,
	lifetime = { 14, 20 },
	speed = { 0.2, 0.6 },
	size = 26,
	transparency = 0.9,
	color = Color3.fromRGB(150, 156, 168),
}

-- Cette méthode permet d'ajouter l'émetteur de brume au sol à son volume lorsque la carte est construite.
local function addMist(part: BasePart)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Mist"
	emitter.Texture = MIST.texture
	emitter.Rate = MIST.rate
	emitter.Lifetime = NumberRange.new(MIST.lifetime[1], MIST.lifetime[2])
	emitter.Speed = NumberRange.new(MIST.speed[1], MIST.speed[2])
	emitter.Size = NumberSequence.new(MIST.size)
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, MIST.transparency),
		NumberSequenceKeypoint.new(0.7, MIST.transparency),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Color = ColorSequence.new(MIST.color)
	emitter.LightInfluence = 1
	emitter.Parent = part
end

-- Cette méthode permet d'appliquer une surface de HouseStyle (matériau, couleur, transparence) lorsqu'un bloc est habillé.
local function applySurface(part: BasePart, name: string)
	local surface = HouseStyle.surfaces[name]
	part.Material = (Enum.Material :: any)[surface.material]
	local c = surface.color
	part.Color = Color3.fromRGB(c[1], c[2], c[3])
	part.Transparency = surface.transparency or 0
	part.Reflectance = surface.reflectance or 0
end

-- Cette méthode permet de poser tags et attributs d'un bloc calculé sur son instance lorsque la suite du jeu doit le
-- retrouver par CollectionService.
local function mark(instance: Instance, tags: { string }, attributes: { [string]: any })
	for _, tag in tags do
		instance:AddTag(tag)
	end
	for name, value in attributes do
		instance:SetAttribute(name, value)
	end
end

-- Cette méthode permet d'instancier un bloc calculé (Part, lampe ou ancrage) lorsque la maison est construite.
local function makePart(p): BasePart
	local part: BasePart
	if p.shape == "Wedge" then
		part = Instance.new("WedgePart")
	else
		local block = Instance.new("Part")
		if p.shape then
			-- Avant la taille : une boule garde ainsi la taille demandée
			block.Shape = (Enum.PartType :: any)[p.shape]
		end
		part = block
	end
	part.Name = p.name
	part.Anchored = true
	part.Size = p.size
	part.CFrame = if p.basis
		then CFrame.fromMatrix(p.center, p.basis[1], p.basis[2], p.basis[3])
		else CFrame.new(p.center)
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Color = COLORS[p.tint] or COLORS[p.kind] or COLORS.Prop
	if p.surface then
		applySurface(part, p.surface)
	end
	if p.shade then
		local c = part.Color
		part.Color = Color3.new(math.min(c.R * p.shade, 1), math.min(c.G * p.shade, 1), math.min(c.B * p.shade, 1))
	end
	if TRIM[p.kind] then
		part.CanCollide = false
		part.CanQuery = p.kind == "Dressing"
		part.CanTouch = false
	end
	if ROOF[p.kind] then
		part.CanCollide = false
		part.CanTouch = false
	end
	if p.collider then
		-- Volume plein d'un meuble habillé : collisions et rayons comme en blocs gris, invisible
		part.Transparency = 1
		part.CastShadow = false
	end
	if VEIL[p.kind] then
		part.CanCollide = false
		part.CanQuery = BLOCKS_SIGHT[p.kind] == true
		part.CanTouch = false
		part.CastShadow = false
	end
	if DECORATIVE[p.kind] or p.small then
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
	end
	local invisible = INVISIBLE[if p.hitbox then "Hitbox" else p.kind]
	if invisible then
		part.Transparency = 1
		part.CastShadow = false
		part.CanCollide = invisible.CanCollide
		part.CanTouch = invisible.CanTouch
		part.CanQuery = invisible.CanQuery
	end
	if p.kind == "Mist" then
		addMist(part)
	end
	if p.kind == "Lamp" or p.kind == "Beacon" then
		part.Material = Enum.Material.Neon
		part.Color = NightLighting.lampColor
		-- Une lampe n'arrête ni le joueur ni un rayon (lampe torche, vue) ; #5 retrouve le lustre par son tag
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		local light = Instance.new("PointLight")
		light.Name = "Light"
		light.Range = p.light.range
		light.Brightness = p.light.brightness
		light.Color = NightLighting.lampColor
		light.Shadows = true
		light.Parent = part
	end
	mark(part, p.tags, p.attributes)
	return part
end

-- Pièces du modèle de place Studio qui gênent la maison : le Baseplate remplirait la cave (sol à y = 0, 16 studs
-- d'épaisseur) et le SpawnLocation d'origine ferait apparaître dans le mur de la cuisine.
local TEMPLATE_PARTS = { Baseplate = "BasePart", SpawnLocation = "SpawnLocation" }

-- Cette méthode permet de retirer les pièces du modèle de place lorsque la maison est construite à leur place.
local function removeTemplateParts(parent: Instance)
	for name, className in TEMPLATE_PARTS do
		local part = parent:FindFirstChild(name)
		if part and part:IsA(className) then
			part:Destroy()
		end
	end
end

-- Couche de Terrain enfouie sous le sol (y -4..0) : sans elle, la surface fait une marche au pied d'une butte (le
-- pathfinding refuse d'y monter) ; son occupation la garde sous le dessus du sol en blocs (pas de scintillement)
local BURIED_OCCUPANCY = 0.85

-- Cette méthode permet de construire le relief (buttes de la description) en Terrain lorsque la carte est construite
-- dans le Workspace : voxels de 4 studs dont l'occupation suit HouseGeometry.groundHeight (pentes douces), sur une
-- couche enfouie sous le sol ; chaque région de butte est réécrite entièrement (HouseBuilder.build efface d'abord le
-- Terrain).
function HouseBuilder.buildTerrain(terrain: Terrain, layout: any)
	local res = 4
	-- Sol nu (Ground) en blocs gris ; carte habillée (layout.style) : la même herbe que la prairie en blocs
	local material, color = Enum.Material.Ground, COLORS.Hill
	if layout.style then
		local meadow = HouseStyle.surfaces[layout.style.grounds.Meadow]
		material = (Enum.Material :: any)[meadow.material]
		color = Color3.fromRGB(meadow.color[1], meadow.color[2], meadow.color[3])
	end
	-- Couche enfouie toujours en sol nu, de la teinte de la prairie (elle affleure au pied des buttes) : l'herbe du
	-- Terrain y pousserait des touffes à travers le sol en blocs
	terrain:SetMaterialColor(material, color)
	terrain:SetMaterialColor(Enum.Material.Ground, color)
	for _, hill in layout.hills or {} do
		local top = math.ceil((hill.height + res) / res) * res
		local x0 = math.floor((hill.x - hill.radius) / res) * res
		local z0 = math.floor((hill.z - hill.radius) / res) * res
		local x1 = math.ceil((hill.x + hill.radius) / res) * res
		local z1 = math.ceil((hill.z + hill.radius) / res) * res
		local region = Region3.new(Vector3.new(x0, -res, z0), Vector3.new(x1, top, z1))
		local nx, ny, nz = (x1 - x0) / res, top / res + 1, (z1 - z0) / res
		local materials, occupancies = {}, {}
		for i = 1, nx do
			materials[i], occupancies[i] = {}, {}
			for j = 1, ny do
				materials[i][j], occupancies[i][j] = {}, {}
				for k = 1, nz do
					local occupancy = BURIED_OCCUPANCY
					if j > 1 then
						local h = HouseGeometry.groundHeight(layout, x0 + (i - 0.5) * res, z0 + (k - 0.5) * res)
						occupancy = math.clamp((h - (j - 2) * res) / res, 0, 1)
					end
					local filled = if j == 1 then Enum.Material.Ground else material
					materials[i][j][k] = if occupancy > 0 then filled else Enum.Material.Air
					occupancies[i][j][k] = occupancy
				end
			end
		end
		terrain:WriteVoxels(region, res, materials, occupancies)
	end
end

-- Cette méthode permet de construire la carte sous parent (Workspace en jeu) lorsque le serveur démarre ; une carte
-- déjà présente est remplacée. Renvoie le modèle « House » : un dossier par pièce, le véhicule en Model. Sans layout :
-- la ferme (Shared.FarmLayout).
function HouseBuilder.build(parent: Instance, layout: any?): Model
	local description = layout or FarmLayout
	-- La végétation est tirée à chaque démarrage (Shared.Scatter) : même tirage attendu que sous Lune, où les tests,
	-- les mesures et les captures ont été faits
	if description.fingerprint and description.FEATURES_FINGERPRINT then
		local actual = description.fingerprint(description)
		if actual ~= description.FEATURES_FINGERPRINT then
			warn(
				string.format(
					"[Carte] végétation différente de celle mesurée sous Lune : %s au lieu de %s",
					actual,
					description.FEATURES_FINGERPRINT
				)
			)
		end
	end
	local errors, plan = HouseGeometry.validate(description)
	if #errors > 0 then
		error("Description de la carte invalide :\n" .. table.concat(errors, "\n"))
	end
	local old = parent:FindFirstChild(HouseBuilder.MODEL_NAME)
	if old then
		old:Destroy()
	end
	removeTemplateParts(parent)

	local house = Instance.new("Model")
	house.Name = HouseBuilder.MODEL_NAME
	local folders = {}
	for _, room in description.rooms do
		local folder = Instance.new("Folder")
		folder.Name = room.id
		folder.Parent = house
		folders[room.id] = folder
	end
	local scenery = Instance.new("Folder")
	scenery.Name = HouseBuilder.SCENERY_FOLDER
	scenery.Parent = house
	local bounds = Instance.new("Folder")
	bounds.Name = HouseBuilder.BOUNDS_FOLDER
	bounds.Parent = house
	local models = {}
	for id, group in plan.groups do
		local model = Instance.new("Model")
		model.Name = id
		mark(model, group.tags, group.attributes)
		model.Parent = folders[group.room]
		models[id] = model
	end
	for _, p in plan.pieces do
		local part = makePart(p)
		if p.group then
			part.Parent = models[p.group]
			if p.name == plan.groups[p.group].primary then
				models[p.group].PrimaryPart = part
			end
		else
			part.Parent = if p.room then folders[p.room] elseif p.kind == "Boundary" then bounds else scenery
		end
	end
	house.Parent = parent
	if parent:IsA("Workspace") then
		-- Le Terrain ne sert qu'au relief de la carte : une construction précédente (autre description) est effacée
		local terrain = (parent :: Workspace).Terrain
		terrain:Clear()
		HouseBuilder.buildTerrain(terrain, description)
	end
	return house
end

return HouseBuilder
