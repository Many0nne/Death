-- Ferme de la v2 (#147, disposition refaite en #159 selon docs/carte-regles.md) : description valide, bâtiments à
-- plusieurs issues, boucles dehors sans cul-de-sac, part dehors, placement naturel (Shared.Scatter), structures de
-- poursuite, zones mortes et lignes de vue (Shared.MapMetrics), repères, relief, maïs, objectifs, emplacements tagués,
-- budget de blocs, et construction par Server.HouseBuilder (maïs et buissons traversables, eau barrée, habillage #165
-- qui ne gêne rien : toits, encadrements et meubles habillés). Enveloppe et palette : tests/specs/FarmStyle.spec.luau.
return function(T, Loader)
	local loader = Loader.new()
	local FarmLayout = loader:require("src/shared/FarmLayout")
	local HouseGeometry = loader:require("src/shared/HouseGeometry")
	local HouseBuilder = loader:require("src/server/HouseBuilder")
	local MapTags = loader:require("src/shared/MapTags")
	local MapMetrics = loader:require("src/shared/MapMetrics")
	local Escape = loader:require("src/shared/Escape")
	local GameConfig = loader:require("src/shared/GameConfig")

	local errors, plan = HouseGeometry.validate(FarmLayout)
	local byId = HouseGeometry.roomsById(FarmLayout)
	local raster = MapMetrics.raster(FarmLayout, plan or HouseGeometry.build(FarmLayout))
	local structures = MapMetrics.structures(FarmLayout)

	-- Bâtiments : pièces intérieures du rez qui se touchent (MapMetrics.structures), avec leurs étages
	local buildingOf = {}
	for _, room in FarmLayout.rooms do
		if not room.outdoor then
			for _, s in structures do
				if s.strong and room.x0 >= s.x0 and room.x1 <= s.x1 and room.z0 >= s.z0 and room.z1 <= s.z1 then
					buildingOf[room.id] = s.id
				end
			end
		end
	end

	-- Cette méthode permet de lister les blocs du plan portant un tag lorsque l'on vérifie les emplacements.
	local function tagged(tag)
		local found = {}
		for _, p in plan.pieces do
			if table.find(p.tags, tag) then
				table.insert(found, p)
			end
		end
		return found
	end

	-- Cette méthode permet de trouver la zone extérieure qui contient un point du sol lorsque l'on vérifie le tour
	-- d'un bâtiment.
	local function outdoorAt(x: number, z: number)
		for _, room in FarmLayout.rooms do
			if room.outdoor and x > room.x0 and x < room.x1 and z > room.z0 and z < room.z1 then
				return room
			end
		end
		return nil
	end

	-- Cette méthode permet de lister les éléments du terrain d'un type lorsque l'on vérifie le placement naturel.
	local function featuresOf(kind: string, prefix: string?)
		local list = {}
		for _, f in FarmLayout.features do
			if f.kind == kind and (not prefix or string.sub(f.id, 1, #prefix) == prefix) then
				table.insert(list, f)
			end
		end
		return list
	end

	T.describe("FarmLayout : description", function()
		T.it("est valide (aucune incohérence relevée)", function()
			T.expect(#errors == 0, table.concat(errors, "\n"))
		end)

		T.it("garde environ 340 × 340 studs, tout le domaine pavé de pièces et de zones", function()
			local b = FarmLayout.bounds
			local w, d = b.x1 - b.x0, b.z1 - b.z0
			T.expect(w >= 320 and w <= 360 and d >= 320 and d <= 360, string.format("%d × %d", w, d))
			local area = 0
			for _, room in FarmLayout.rooms do
				if room.level == 0 then
					area += (room.x1 - room.x0) * (room.z1 - room.z0)
				end
			end
			T.expectEqual(area, w * d, "rez-de-chaussée et dehors pavent le terrain sans trou")
		end)

		T.it("met environ 70 % de la surface praticable dehors (chaque sol compté une fois)", function()
			local share = MapMetrics.outdoorShare(FarmLayout)
			T.expect(share.share >= 0.66 and share.share <= 0.74, string.format("dehors %.1f %%", 100 * share.share))
		end)

		T.it("garde l'empreinte de végétation attendue (Server.HouseBuilder la vérifie au démarrage)", function()
			T.expectEqual(FarmLayout.fingerprint(FarmLayout), FarmLayout.FEATURES_FINGERPRINT)
		end)

		T.it("donne la même carte à chaque construction (graine fixe)", function()
			local again = Loader.new():require("src/shared/FarmLayout")
			T.expectEqual(#again.features, #FarmLayout.features)
			for i, f in FarmLayout.features do
				local g = again.features[i]
				T.expect(g.id == f.id and g.x == f.x and g.z == f.z, f.id)
			end
		end)
	end)

	T.describe("FarmLayout : bâtiments", function()
		T.it("a au moins trois bâtiments à l'intérieur sérieux (trois pièces ou plus)", function()
			local rooms = {}
			for id, building in buildingOf do
				rooms[building] = (rooms[building] or 0) + (if byId[id].stairs then 0 else 1)
			end
			local serious = 0
			for _, n in rooms do
				serious += if n >= 3 then 1 else 0
			end
			T.expect(serious >= 3, serious .. " bâtiments à trois pièces ou plus")
		end)

		T.it("donne au moins deux issues vers le dehors à chaque bâtiment", function()
			local exits = {}
			for _, door in FarmLayout.doors do
				if #door.rooms == 2 then
					local a, b = door.rooms[1], door.rooms[2]
					if buildingOf[a] and byId[b].outdoor then
						exits[buildingOf[a]] = (exits[buildingOf[a]] or 0) + 1
					elseif buildingOf[b] and byId[a].outdoor then
						exits[buildingOf[b]] = (exits[buildingOf[b]] or 0) + 1
					end
				end
			end
			for _, s in structures do
				if byId[s.id] then
					T.expect((exits[s.id] or 0) >= 2, s.id .. " : " .. tostring(exits[s.id]) .. " issue(s)")
				end
			end
		end)

		T.it("donne à la grange une mezzanine et deux grandes portes, au hangar un côté ouvert", function()
			T.expectEqual(byId.Mezzanine.level, 1)
			local big = 0
			for _, door in FarmLayout.doors do
				if table.find(door.rooms, "Nave") and (door.width or 0) >= 10 and door.level == 0 then
					big += 1
				end
				if door.id == "HangarOpen" then
					local depth = byId.Hangar.z1 - byId.Hangar.z0
					T.expect(door.width >= depth * 0.5, "côté du hangar largement ouvert")
				end
			end
			T.expect(big >= 2, "grandes portes de la grange")
		end)

		T.it("entoure chaque bâtiment de zones extérieures (on en fait le tour dehors)", function()
			for _, s in structures do
				if not byId[s.id] then
					continue
				end
				for x = s.x0 + 0.5, s.x1 - 0.5, 1 do
					T.expect(outdoorAt(x, s.z0 - 0.25) and outdoorAt(x, s.z1 + 0.25), s.id .. " : bord nord ou sud")
				end
				for z = s.z0 + 0.5, s.z1 - 0.5, 1 do
					T.expect(outdoorAt(s.x0 - 0.25, z) and outdoorAt(s.x1 + 0.25, z), s.id .. " : bord est ou ouest")
				end
			end
		end)
	end)

	T.describe("FarmLayout : dehors sans cul-de-sac", function()
		-- Graphe des zones extérieures : un passage par bord libre partagé
		local links = HouseGeometry.outdoorLinks(FarmLayout)

		-- Cette méthode permet de savoir si deux zones restent reliées sans un passage donné lorsque l'on cherche un
		-- passage obligé (pont du graphe).
		local function connectedWithout(skip: number, from: string, to: string): boolean
			local seen, queue = { [from] = true }, { from }
			while #queue > 0 do
				local current = table.remove(queue, 1)
				if current == to then
					return true
				end
				for i, l in links do
					if i ~= skip then
						local other = if l.a == current then l.b elseif l.b == current then l.a else nil
						if other and not seen[other] then
							seen[other] = true
							table.insert(queue, other)
						end
					end
				end
			end
			return false
		end

		T.it("ne laisse aucune pièce ni zone en cul-de-sac (deux voisines au moins)", function()
			local graph = HouseGeometry.neighbors(FarmLayout)
			for _, room in FarmLayout.rooms do
				local distinct, count = {}, 0
				for _, other in graph[room.id] do
					if not distinct[other] then
						distinct[other] = true
						count += 1
					end
				end
				T.expect(count >= 2, room.id .. " : cul-de-sac")
			end
		end)

		T.it("n'a aucun passage obligé : chaque passage dehors est sur une boucle", function()
			for i, l in links do
				T.expect(connectedWithout(i, l.a, l.b), string.format("passage obligé %s ↔ %s", l.a, l.b))
			end
		end)
	end)

	T.describe("FarmLayout : placement naturel (règles 11 et 12)", function()
		T.it("pose des arbres, buissons, rochers et souches, sans grille ni alignement", function()
			local trees = featuresOf("Tree", "Tree")
			T.expect(#trees >= 50, #trees .. " arbres")
			T.expect(#featuresOf("Bush") >= 100, "buissons")
			T.expect(#featuresOf("Rock") >= 10, "rochers")
			T.expect(#featuresOf("Stump") >= 8, "souches")
			-- Hors verger (planté en rangs), jamais quatre arbres sur une même ligne nord-sud ou est-ouest
			local columns, rows = {}, {}
			for _, t in trees do
				local cx, cz = math.floor(t.x + 0.5), math.floor(t.z + 0.5)
				columns[cx] = (columns[cx] or 0) + 1
				rows[cz] = (rows[cz] or 0) + 1
			end
			for v, n in columns do
				T.expect(n < 4, string.format("%d arbres alignés en x = %d", n, v))
			end
			for v, n in rows do
				T.expect(n < 4, string.format("%d arbres alignés en z = %d", n, v))
			end
		end)

		T.it("serre les arbres en bosquets et ouvre des clairières (environ un quart des bois)", function()
			local wooded, clear = 0, 0
			for x = 2, 338, 4 do
				for z = 2, 338, 4 do
					if FarmLayout.woodAt(x, z) >= 0.5 then
						wooded += 1
						clear += if FarmLayout.treeDensity(x, z) == 0 then 1 else 0
					end
				end
			end
			local share = clear / wooded
			T.expect(share >= 0.2 and share <= 0.4, string.format("clairières : %.0f %% des bois", 100 * share))
			-- Bosquet : des arbres à moins de 16 studs l'un de l'autre ; lisière : jusqu'à plus de 30
			local nearest = {}
			local trees = featuresOf("Tree", "Tree")
			for i, a in trees do
				local best = math.huge
				for j, b in trees do
					if i ~= j then
						best = math.min(best, math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2))
					end
				end
				table.insert(nearest, best)
			end
			table.sort(nearest)
			T.expect(nearest[1] < 16, string.format("arbres les plus serrés à %.0f studs", nearest[1]))
			T.expect(nearest[#nearest] > 30, string.format("arbre le plus isolé à %.0f studs", nearest[#nearest]))
		end)

		T.it("garde les éléments naturels hors des bâtiments, devant les portes et autour des structures", function()
			for _, f in FarmLayout.features do
				local natural = f.kind == "Tree" or f.kind == "Rock" or f.kind == "Stump" or f.kind == "Bush"
				local planted = string.sub(f.id, 1, 7) == "Orchard" or f.id == "LimeTree"
				if natural and not planted then
					T.expect(
						not FarmLayout.naturalBlocked(f.x, f.z, 0.5, f.kind == "Bush"),
						f.id .. " en zone interdite"
					)
				end
			end
		end)
	end)

	T.describe("FarmLayout : structures, vues, repères (règles 3 à 5, 9, 10, 13, 14)", function()
		T.it("met une structure de poursuite dans environ 60 % des cellules de 57 studs", function()
			local cells = MapMetrics.cells(FarmLayout, raster, structures)
			T.expect(
				cells.share >= 0.5 and cells.share <= 0.75,
				string.format("%d / %d cellules (%.0f %%)", cells.withStructure, cells.playable, 100 * cells.share)
			)
		end)

		T.it("ne colle jamais deux structures fortes (un espace faible entre elles)", function()
			local gap, a, b = MapMetrics.strongGap(structures)
			T.expect(
				gap >= FarmLayout.CLEARANCE,
				string.format("%s et %s à %.1f studs", tostring(a), tostring(b), gap)
			)
		end)

		T.it("ne laisse aucun point dehors à plus de 115 studs d'un obstacle qui coupe la vue", function()
			local dead, at = MapMetrics.deadZone(raster)
			T.expect(dead <= 115, string.format("%.0f studs en (%.0f, %.0f)", dead, at[1], at[2]))
		end)

		T.it("coupe presque toutes les lignes de vue au-delà de 115 studs", function()
			local sight = MapMetrics.sightLines(raster, 12, 24, 115)
			T.expect(sight.over <= 0.01, string.format("%.2f %% des rayons au-delà de 115 studs", 100 * sight.over))
		end)

		T.it("dresse un ou deux repères d'au moins 40 studs, visibles de loin", function()
			local tops = MapMetrics.landmarkTops(FarmLayout)
			T.expect(#tops >= 1 and #tops <= 2, #tops .. " repères hauts")
			for _, f in FarmLayout.features do
				if f.kind == "Silo" then
					T.expect(f.height >= 40, "silo")
				end
			end
			T.expect(MapMetrics.landmarkShare(raster, tops, 16) >= 0.35, "repère caché de presque toute la carte")
		end)

		T.it("a des repères locaux distincts et une lumière par grande zone", function()
			local locals = { DeadOak = false, LimeTree = false, Scarecrow = false, Calvary = false, Pontoon = false }
			for _, list in { FarmLayout.features, FarmLayout.props, FarmLayout.decor } do
				for _, item in list do
					if locals[item.id] ~= nil then
						locals[item.id] = true
					end
				end
			end
			for id, found in locals do
				T.expect(found, "repère local " .. id)
			end
			-- Une lampe dehors dans chaque quart de la carte
			local quarters = {}
			for _, lamp in FarmLayout.lamps do
				if byId[lamp.room].outdoor then
					quarters[(if lamp.x < 170 then 0 else 1) + (if lamp.z < 170 then 0 else 2)] = true
				end
			end
			for q = 0, 3 do
				T.expect(quarters[q], "quart sans lumière " .. q)
			end
		end)

		T.it(
			"a deux ou trois buttes de 8 à 12 studs sur 60 à 100 de large, franchissables, sans bâtiment",
			function()
				T.expect(#FarmLayout.hills >= 2 and #FarmLayout.hills <= 3, #FarmLayout.hills .. " buttes")
				for _, h in FarmLayout.hills do
					T.expect(h.height >= 8 and h.height <= 12, h.id .. " : hauteur")
					T.expect(2 * h.radius >= 60 and 2 * h.radius <= 100, h.id .. " : largeur")
					T.expect(HouseGeometry.hillSlope(h) <= HouseGeometry.MAX_HILL_SLOPE, h.id .. " : pente")
				end
			end
		)

		T.it("plante le maïs en bandes de 6 à 8 studs de haut, 30 à 60 de large, minoritaires", function()
			local corn = 0
			for _, f in featuresOf("Corn") do
				local width = math.min(f.x1 - f.x0, f.z1 - f.z0)
				T.expect(width >= 30 and width <= 60, f.id .. " : largeur " .. width)
				corn += (f.x1 - f.x0) * (f.z1 - f.z0)
			end
			T.expect(HouseGeometry.CORN.height >= 6 and HouseGeometry.CORN.height <= 8, "hauteur du maïs")
			T.expect(corn < MapMetrics.outdoorShare(FarmLayout).outdoor / 4, "le maïs ne fait pas la carte")
		end)
	end)

	T.describe("FarmLayout : emplacements tagués et objectifs (règles 7 et 8)", function()
		local exit = tagged(MapTags.Exit)[1]

		T.it("fait apparaître les mortels à plus de 150 studs de la sortie, la Mort loin d'eux", function()
			local mortals, deaths = tagged(MapTags.MortalSpawn), tagged(MapTags.DeathSpawn)
			T.expect(#mortals >= GameConfig.MORTALS_PER_MATCH, "un point par mortel")
			T.expect(#deaths >= 2, "plusieurs points pour la Mort")
			for _, m in mortals do
				local d = Vector3.new(m.center.X - exit.center.X, 0, m.center.Z - exit.center.Z).Magnitude
				T.expect(d > 150, string.format("%s à %.0f studs de la sortie", m.name, d))
				for _, death in deaths do
					local dd = Vector3.new(m.center.X - death.center.X, 0, m.center.Z - death.center.Z).Magnitude
					T.expect(dd > 100, string.format("%s à %.0f studs de %s", m.name, dd, death.name))
				end
			end
		end)

		T.it("met la camionnette près du centre, chaque emplacement d'objectif loin d'elle et du bord", function()
			local b = FarmLayout.bounds
			local car = FarmLayout.car
			local d = math.sqrt((car.x - (b.x0 + b.x1) / 2) ^ 2 + (car.z - (b.z0 + b.z1) / 2) ^ 2)
			T.expect(d <= 40, string.format("camionnette à %.0f studs du centre", d))
			local rules = {
				edge = GameConfig.OBJECTIVE_EDGE,
				bounds = b,
				car = car,
				carDistance = GameConfig.OBJECTIVE_CAR_DISTANCE,
			}
			local spots = tagged(MapTags.KeySpot)
			T.expect(#spots >= 12, #spots .. " emplacements")
			local inside, outside = 0, 0
			for _, s in spots do
				local spot = { id = s.name, room = s.room, x = s.center.X, z = s.center.Z, spacing = 0 }
				T.expect(Escape.isObjectiveCandidate(spot, rules :: any), s.name .. " trop près du but ou du bord")
				if byId[s.room].outdoor then
					outside += 1
				else
					inside += 1
				end
			end
			T.expect(inside >= 4 and outside >= 4, string.format("%d dedans, %d dehors", inside, outside))
		end)

		T.it("tague une cinquantaine de points de bascule des trois types, sur des portes existantes", function()
			local doors = {}
			for _, door in FarmLayout.doors do
				doors[door.id] = true
			end
			local points = tagged(MapTags.TippingPoint)
			T.expect(#points >= 35 and #points <= 60, #points .. " points de bascule")
			local kinds = {}
			for _, p in points do
				local kind = p.attributes[MapTags.Attributes.TippingKind]
				kinds[kind] = (kinds[kind] or 0) + 1
				if kind == MapTags.TippingKinds.Door then
					T.expect(doors[p.attributes[MapTags.Attributes.DoorId]], p.name .. " : porte inconnue")
				end
			end
			for kind in MapTags.TippingKinds do
				T.expect((kinds[kind] or 0) >= 3, kind .. " : " .. tostring(kinds[kind]))
			end
		end)

		T.it("garde les pièges v1 au corps de ferme : lustre, étagères, carrelage", function()
			local candidates = tagged(MapTags.TrapCandidate)
			local kinds = {}
			for _, p in candidates do
				T.expectEqual(buildingOf[p.room], buildingOf.Common, p.name)
				local kind = p.attributes[MapTags.Attributes.TrapKind]
				kinds[kind] = (kinds[kind] or 0) + 1
			end
			T.expectEqual(kinds.Chandelier, 1)
			T.expect((kinds.Shelf or 0) >= 1 and (kinds.WetFloor or 0) >= 1, "étagère et carrelage")
			T.expectEqual(#tagged(MapTags.Breaker), 1, "disjoncteur (lu par LightService)")
		end)

		T.it("reste sous deux fois le budget des blocs gris (2 426 Parts avant l'habillage de #165)", function()
			local visible = 0
			for _, p in plan.pieces do
				if p.kind ~= "Zone" and p.kind ~= "Anchor" and p.kind ~= "Boundary" and p.kind ~= "Barrier" then
					visible += 1
				end
			end
			T.expect(#plan.pieces < 2 * 2426, #plan.pieces .. " blocs")
			T.expect(visible > 1500, visible .. " blocs visibles")
		end)
	end)

	T.describe("HouseBuilder.build : ferme", function()
		local world = Instance.new("Folder")
		local farm = HouseBuilder.build(world)

		T.it("construit la ferme par défaut, la camionnette taguée dans la cour", function()
			local van = farm[FarmLayout.car.room].EscapeCar
			T.expectEqual(byId[FarmLayout.car.room].name, "Cour")
			T.expect(van:HasTag(MapTags.EscapeCar) and van.PrimaryPart ~= nil, "camionnette")
			T.expect(van:FindFirstChild("Cargo"), "caisse de la camionnette")
			T.expect(farm:FindFirstChild("Silo", true) and farm:FindFirstChild("Windmill", true), "silo et moulin")
		end)

		T.it("rend le maïs et les buissons traversables (ils arrêtent la vue), l'eau barrée", function()
			local corn, bushes, emitters = 0, 0, 0
			for _, d in farm:GetDescendants() do
				if d:IsA("BasePart") and (d:HasTag(MapTags.Corn) or d:HasTag(MapTags.Bush)) then
					if d:HasTag(MapTags.Corn) then
						corn += 1
					else
						bushes += 1
					end
					T.expect(
						not d.CanCollide and d.CanQuery and d.Transparency == 0,
						d.Name .. " : traversable, arrête la vue"
					)
				elseif d:IsA("ParticleEmitter") then
					emitters += 1
				end
			end
			T.expect(corn > 50 and bushes > 100, string.format("maïs %d, buissons %d", corn, bushes))
			T.expect(emitters >= 3, "brume au sol")
			local water = farm:FindFirstChild("PondWest", true)
			T.expect(water and water:HasTag(MapTags.Water) and not water.CanCollide, "eau")
			local barrier = farm:FindFirstChild("PondWestBarrier", true)
			T.expect(barrier and barrier.CanCollide and barrier.Transparency == 1 and not barrier.CanQuery, "barrière")
		end)

		T.it("rejette une teinte inconnue, colore chaque teinte connue", function()
			local broken = table.clone(FarmLayout)
			broken.decor = table.clone(FarmLayout.decor)
			broken.decor[1] = table.clone(FarmLayout.decor[1])
			broken.decor[1].tint = "Planck"
			local found = false
			for _, e in (HouseGeometry.validate(broken)) do
				found = found or string.find(e, "teinte inconnue Planck", 1, true) ~= nil
			end
			T.expect(found, "teinte inconnue signalée")
			-- Carte habillée : la teinte choisit la surface (planches du ponton) ; sans habillage, la couleur grise
			local pontoon = farm:FindFirstChild("Pontoon", true) :: BasePart
			T.expectEqual(pontoon.Material.Name, "WoodPlanks")
			for _, tint in HouseGeometry.TINTS do
				T.expect(HouseBuilder.COLORS[tint] ~= nil, tint .. " sans couleur")
			end
		end)

		T.it("écrit le relief en voxels alignés, sur une couche enfouie sous le sol", function()
			local writes, colors = {}, {}
			local terrain = {
				SetMaterialColor = function(_, material, color)
					colors[material] = color
				end,
				WriteVoxels = function(_, region, res, materials, occupancies)
					table.insert(
						writes,
						{ region = region, res = res, materials = materials, occupancies = occupancies }
					)
				end,
			}
			HouseBuilder.buildTerrain(terrain :: any, FarmLayout)
			T.expectEqual(#writes, #FarmLayout.hills)
			for i, w in writes do
				local hill = FarmLayout.hills[i]
				local size = w.region.Size
				local corner = w.region.CFrame.Position - size / 2
				T.expectEqual(corner.Y, -w.res, "couche enfouie sous le sol")
				T.expect(corner.X % w.res == 0 and corner.Z % w.res == 0, "région alignée sur la grille")
				T.expectEqual(#w.occupancies, size.X / w.res)
				T.expectEqual(#w.occupancies[1], size.Y / w.res)
				T.expectEqual(#w.occupancies[1][1], size.Z / w.res)
				-- Colonne la plus proche du sommet : pleine jusqu'à la hauteur de la butte
				local ci = math.floor((hill.x - corner.X) / w.res) + 1
				local ck = math.floor((hill.z - corner.Z) / w.res) + 1
				local column = 0
				for j = 2, #w.occupancies[ci] do
					column += w.occupancies[ci][j][ck] * w.res
				end
				T.expect(
					math.abs(column - hill.height) < 1,
					string.format("%s : %.1f studs au sommet", hill.id, column)
				)
				T.expect(w.occupancies[1][1][1] > 0.5, "couche enfouie pleine")
			end
		end)

		T.it("habille les bâtiments par famille (bois, chaux, pierre, tôle), sans blanc pur", function()
			T.expectEqual(farm.Nave.NaveWallSouth1Facade.Material.Name, "WoodPlanks")
			T.expectEqual(farm.Common.CommonWallSouth1Plinth.Material.Name, "Cobblestone")
			T.expectEqual(farm.Common.CommonFloor.Material.Name, "WoodPlanks")
			T.expect(farm:FindFirstChild("FarmhouseRoofPanel1", true) ~= nil, "toit du corps de ferme")
			for _, d in farm:GetDescendants() do
				if d:IsA("BasePart") and d.Transparency < 1 and d.Material ~= Enum.Material.Neon then
					local c = d.Color
					T.expect(
						math.min(c.R, c.G, c.B) < 0.9,
						d:GetFullName() .. " : blanc pur interdit (ferme à l'abandon)"
					)
				end
			end
		end)

		T.it(
			"ne fait gêner le joueur par aucun habillage, les meubles habillés arrêtent la vue par leur volume gris",
			function()
				local roofs, trims = 0, 0
				for _, d in farm:GetDescendants() do
					if not d:IsA("BasePart") then
						continue
					end
					if string.find(d.Name, "RoofPanel", 1, true) or string.find(d.Name, "Gable", 1, true) then
						roofs += 1
						T.expect(not d.CanCollide and d.CanQuery, d.Name .. " : toit sans collision, arrête la vue")
					elseif string.find(d.Name, "FrameJamb", 1, true) or string.find(d.Name, "RoofCorner", 1, true) then
						trims += 1
						T.expect(not d.CanCollide and not d.CanQuery, d.Name .. " : habillage qui ne gêne rien")
					end
				end
				T.expect(roofs > 20 and trims > 40, string.format("toits %d, habillages %d", roofs, trims))
				-- Meuble habillé : volume plein, invisible, qui arrête joueur et rayons de vue ; blocs visibles qui ne gênent rien
				local heap = farm:FindFirstChild("ManureHeap", true)
				T.expect(heap and heap:IsA("Model"), "fumier habillé en modèle")
				local volume = (heap :: Model).PrimaryPart :: BasePart
				T.expect(volume.CanCollide and volume.CanQuery and volume.Transparency == 1, "volume plein invisible")
				T.expect(volume:GetAttribute(MapTags.Attributes.SightBlocker) == true, "volume qui arrête la vue")
				for _, d in (heap :: Model):GetChildren() do
					if d ~= volume and d:IsA("BasePart") then
						T.expect(
							not d.CanCollide and not d.CanQuery and d.Transparency == 0,
							d.Name .. " : bloc visible"
						)
					end
				end
			end
		)
	end)
end
