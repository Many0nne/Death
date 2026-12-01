-- Rapport de la carte (lune run tools/house-report) : erreurs de la description, surfaces (dedans, dehors, part
-- dehors), distances des apparitions à la sortie, emplacements tagués, passages et boucles par niveau, couverture
-- d'éclairage, budget de Parts. Sert aux mesures des comptes rendus (docs/design.md « Première carte v2 ») ; ne
-- remplace pas la vérification en jeu (traversées, PathfindingService).
local roblox = require("@lune/roblox")
local Loader = require("../tests/lib/Loader")

local Vector3 = roblox.Vector3
local Instance = roblox.Instance

local loader = Loader.new()
local layout = loader:require("src/shared/FarmLayout")
local HouseGeometry = loader:require("src/shared/HouseGeometry")
local HouseBuilder = loader:require("src/server/HouseBuilder")
local Illumination = loader:require("src/shared/Illumination")

local errors = HouseGeometry.validate(layout)
if #errors > 0 then
	print("ERREURS (" .. #errors .. ")")
	for _, e in errors do
		print("  " .. e)
	end
	return
end
print("Description valide")

-- Surfaces (bords extérieurs des pièces ; une cage d'escalier compte à chaque niveau qu'elle traverse)
local byLevel, outdoor, indoorCount, outdoorCount = {}, 0, 0, 0
for _, room in layout.rooms do
	local area = (room.x1 - room.x0) * (room.z1 - room.z0)
	if room.outdoor then
		outdoor += area
		outdoorCount += 1
	else
		indoorCount += 1
		for level = room.level, room.level + (room.levels or 1) - 1 do
			byLevel[level] = (byLevel[level] or 0) + area
		end
	end
end
-- Niveaux de la description, du plus bas au plus haut
local LEVELS = {}
for level in layout.levels do
	table.insert(LEVELS, level)
end
table.sort(LEVELS)
local indoor = 0
for _, level in LEVELS do
	indoor += byLevel[level] or 0
	print(string.format("Niveau %d : %d studs²", level, byLevel[level] or 0))
end
print(string.format("Intérieur : %d studs² (%d pièces)", indoor, indoorCount))
print(string.format("Extérieur : %d studs² (%d zones)", outdoor, outdoorCount))
print(string.format("Total jouable : %d studs²", indoor + outdoor))
local B = layout.bounds
print(string.format("Terrain (dans la clôture) : %d × %d studs", B.x1 - B.x0, B.z1 - B.z0))
-- Dehors : l'eau ne se parcourt pas ; le maïs se traverse (compté dehors)
local water, corn = 0, 0
for _, f in layout.features or {} do
	if f.kind == "Water" then
		water += (f.x1 - f.x0) * (f.z1 - f.z0)
	elseif f.kind == "Corn" then
		corn += (f.x1 - f.x0) * (f.z1 - f.z0)
	end
end
print(string.format("Dehors : eau %d studs², maïs %d studs²", water, corn))
print(
	string.format(
		"Part dehors : %.0f %% de la surface praticable (eau retirée), %.0f %% sans compter le maïs",
		100 * (outdoor - water) / (indoor + outdoor - water),
		100 * (outdoor - water - corn) / (indoor + outdoor - water - corn)
	)
)

-- Apparitions et sortie (distances au sol), emplacements tagués
local exit, mortals, deaths, keys, tipping = nil, {}, {}, 0, {}
for _, a in layout.anchors do
	if a.kind == "Exit" then
		exit = a
	elseif a.kind == "MortalSpawn" then
		table.insert(mortals, a)
	elseif a.kind == "DeathSpawn" then
		table.insert(deaths, a)
	elseif a.kind == "TippingPoint" then
		tipping[a.tipping] = (tipping[a.tipping] or 0) + 1
	end
end
for _, prop in layout.props do
	keys += if prop.keySpot then 1 else 0
end
-- Cette méthode permet de mesurer la distance au sol entre deux ancrages lorsque l'on rapporte les apparitions.
local function distance(a, b): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end
if exit then
	local near, far = math.huge, 0
	for _, m in mortals do
		near, far = math.min(near, distance(m, exit)), math.max(far, distance(m, exit))
	end
	print(string.format("Apparitions des mortels → sortie : %.0f à %.0f studs (%d points)", near, far, #mortals))
end
local nearDeath = math.huge
for _, d in deaths do
	for _, m in mortals do
		nearDeath = math.min(nearDeath, distance(d, m))
	end
end
print(string.format("Apparition de la Mort la plus proche d'un mortel : %.0f studs (%d points)", nearDeath, #deaths))
local tipList = {}
local tipTotal = 0
for kind, n in tipping do
	table.insert(tipList, string.format("%s %d", kind, n))
	tipTotal += n
end
table.sort(tipList)
print(string.format("Emplacements d'objectif : %d ; points de bascule : %d (%s)", keys, tipTotal, table.concat(tipList, ", ")))

-- Graphe par niveau : nombre de cycles indépendants (passages - pièces + composantes) et culs-de-sac
local graph = HouseGeometry.neighbors(layout)
local byId = HouseGeometry.roomsById(layout)
for _, level in LEVELS do
	local rooms, edges = {}, 0
	for _, room in layout.rooms do
		if HouseGeometry.spansLevel(room, level) then
			rooms[room.id] = true
		end
	end
	local count, deadEnds = 0, {}
	for id in rooms do
		count += 1
		local degree = 0
		for _, other in graph[id] do
			if rooms[other] then
				edges += 1
			end
		end
		-- Cul-de-sac : une seule voisine sur toute la carte (une cage d'escalier mène à l'autre niveau)
		local distinct = {}
		for _, other in graph[id] do
			if not distinct[other] then
				distinct[other] = true
				degree += 1
			end
		end
		if degree <= 1 then
			table.insert(deadEnds, id)
		end
	end
	edges //= 2
	-- Composantes connexes du niveau
	local seen, components = {}, 0
	for id in rooms do
		if not seen[id] then
			components += 1
			local stack = { id }
			seen[id] = true
			while #stack > 0 do
				local current = table.remove(stack)
				for _, other in graph[current] do
					if rooms[other] and not seen[other] then
						seen[other] = true
						table.insert(stack, other)
					end
				end
			end
		end
	end
	table.sort(deadEnds)
	print(
		string.format(
			"Niveau %d : %d pièces, %d passages, %d boucles indépendantes, culs-de-sac : %s",
			level,
			count,
			edges,
			edges - count + components,
			if #deadEnds > 0 then table.concat(deadEnds, ", ") else "aucun"
		)
	)
end
local stairs = {}
for _, room in layout.rooms do
	if room.stairs then
		table.insert(stairs, string.format("%s (%d↔%d)", room.id, room.level, room.level + 1))
	end
end
print("Accès entre niveaux : " .. table.concat(stairs, ", "))

-- Couverture d'éclairage à hauteur de personnage (grille de 1 stud, règle Shared.Illumination)
local house = HouseBuilder.build(Instance.new("Folder"), layout)
local model = Illumination.fromHouse(house)
local report = {}
for _, room in layout.rooms do
	if not room.lit then
		continue
	end
	local inner = HouseGeometry.interior(layout, room)
	local lit, total = 0, 0
	local y = HouseGeometry.floorY(layout, room.level) + 3
	for x = inner.x0 + 0.5, inner.x1 - 0.5 do
		for z = inner.z0 + 0.5, inner.z1 - 0.5 do
			total += 1
			if model:isLit(Vector3.new(x, y, z)) then
				lit += 1
			end
		end
	end
	table.insert(report, string.format("%s %d%%", byId[room.id].id, math.floor(lit / total * 100 + 0.5)))
end
print("Couverture des pièces éclairées : " .. table.concat(report, ", "))

-- Budget de la maison construite (#38) : Parts, dont celles qui arrêtent le joueur et celles qui portent une ombre
local parts, solid, shadows, scenery = 0, 0, 0, 0
for _, d in house:GetDescendants() do
	if d:IsA("BasePart") then
		parts += 1
		solid += if d.CanCollide then 1 else 0
		shadows += if d.CastShadow and d.Transparency < 1 then 1 else 0
		scenery += if d.Parent and d.Parent.Name == HouseBuilder.SCENERY_FOLDER then 1 else 0
	end
end
local kinds = {}
for _, p in HouseGeometry.build(layout).pieces do
	kinds[p.kind] = (kinds[p.kind] or 0) + 1
end
local byKind = {}
for kind, n in kinds do
	table.insert(byKind, string.format("%s %d", kind, n))
end
table.sort(byKind)
print(
	string.format(
		"Parts : %d (collision : %d, ombre : %d ; dont forêt hors carte : %d)",
		parts,
		solid,
		shadows,
		scenery
	)
)
print("Blocs par type : " .. table.concat(byKind, ", "))
