-- Ferme de la v2 (#147, docs/design.md « Première carte v2 ») : description valide, bâtiments à plusieurs issues,
-- boucles dehors sans cul-de-sac, lumières, apparitions loin de la sortie, emplacements tagués, budget de blocs, et
-- construction par Server.HouseBuilder (maïs traversable, eau barrée, brume, blocs gris).
return function(T, Loader)
	local loader = Loader.new()
	local FarmLayout = loader:require("src/shared/FarmLayout")
	local HouseGeometry = loader:require("src/shared/HouseGeometry")
	local HouseBuilder = loader:require("src/server/HouseBuilder")
	local MapTags = loader:require("src/shared/MapTags")
	local GameConfig = loader:require("src/shared/GameConfig")

	local errors, plan = HouseGeometry.validate(FarmLayout)
	local byId = HouseGeometry.roomsById(FarmLayout)

	-- Bâtiments : pièces de chacun (le reste est dehors)
	local BUILDINGS = {
		Farmhouse = {
			"Common",
			"Hall",
			"Pantry",
			"Parlour",
			"Scullery",
			"Stairs",
			"Landing",
			"BedroomSouth",
			"BedroomNorth",
			"Storeroom",
		},
		Barn = { "Nave", "Bays", "Mezzanine", "BarnStairs" },
		Hangar = { "Hangar" },
		Stable = { "Stable" },
		Cabin = { "Cabin" },
	}
	local buildingOf = {}
	for name, rooms in BUILDINGS do
		for _, id in rooms do
			buildingOf[id] = name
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

	T.describe("FarmLayout : description", function()
		T.it("est valide (aucune incohérence relevée)", function()
			T.expect(#errors == 0, table.concat(errors, "\n"))
		end)

		T.it("couvre environ 350 × 350 studs, tout le domaine pavé de pièces et de zones", function()
			local b = FarmLayout.bounds
			local w, d = b.x1 - b.x0, b.z1 - b.z0
			T.expect(w >= 300 and w <= 400 and d >= 300 and d <= 400, string.format("%d × %d", w, d))
			local area = 0
			for _, room in FarmLayout.rooms do
				if room.level == 0 then
					area += (room.x1 - room.x0) * (room.z1 - room.z0)
				end
			end
			T.expectEqual(area, w * d, "rez-de-chaussée et dehors pavent le terrain sans trou")
		end)

		T.it("garde au moins la moitié de la surface praticable dehors", function()
			local inside, outside = 0, 0
			for _, room in FarmLayout.rooms do
				local area = (room.x1 - room.x0) * (room.z1 - room.z0)
				if room.outdoor then
					outside += area
				else
					inside += area * (room.levels or 1)
				end
			end
			T.expect(
				outside / (inside + outside) >= 0.5,
				string.format("dehors %.0f %%", 100 * outside / (inside + outside))
			)
		end)
	end)

	T.describe("FarmLayout : bâtiments", function()
		T.it("a un corps de ferme d'environ 8 pièces sur deux niveaux", function()
			local rooms, levels = 0, {}
			for _, id in BUILDINGS.Farmhouse do
				local room = byId[id]
				levels[room.level] = true
				if not room.stairs and id ~= "Hall" and id ~= "Landing" then
					rooms += 1
				end
			end
			T.expect(rooms >= 7 and rooms <= 10, rooms .. " pièces")
			T.expect(levels[0] and levels[1], "deux niveaux")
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
			for name in BUILDINGS do
				T.expect((exits[name] or 0) >= 2, name .. " : " .. tostring(exits[name]) .. " issue(s)")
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
					T.expect(door.width >= depth * 0.8, "côté du hangar presque entièrement ouvert")
				end
			end
			T.expect(big >= 2, "grandes portes de la grange")
		end)

		T.it("entoure chaque bâtiment de zones extérieures (on en fait le tour dehors)", function()
			for name, rooms in BUILDINGS do
				local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
				for _, id in rooms do
					local r = byId[id]
					x0, x1, z0, z1 = math.min(x0, r.x0), math.max(x1, r.x1), math.min(z0, r.z0), math.max(z1, r.z1)
				end
				for x = x0 + 0.5, x1 - 0.5, 1 do
					T.expect(outdoorAt(x, z0 - 0.25) and outdoorAt(x, z1 + 0.25), name .. " : bord nord ou sud")
				end
				for z = z0 + 0.5, z1 - 0.5, 1 do
					T.expect(outdoorAt(x0 - 0.25, z) and outdoorAt(x1 + 0.25, z), name .. " : bord est ou ouest")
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

		T.it("relie chaque zone extérieure à au moins deux autres", function()
			local degree = {}
			for _, l in links do
				degree[l.a] = (degree[l.a] or 0) + 1
				degree[l.b] = (degree[l.b] or 0) + 1
			end
			for _, room in FarmLayout.rooms do
				if room.outdoor then
					T.expect((degree[room.id] or 0) >= 2, room.id .. " : cul-de-sac")
				end
			end
		end)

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

	T.describe("FarmLayout : lumières et terrain", function()
		T.it("n'éclaire que le porche, la cour, la grange, le ponton (et le lustre de la salle commune)", function()
			local rooms = {}
			for _, lamp in FarmLayout.lamps do
				rooms[lamp.room] = (rooms[lamp.room] or 0) + 1
			end
			T.expectEqual(#FarmLayout.lamps, 5)
			for _, id in { "Approach", "Yard", "Nave", "Pond", "Common" } do
				T.expectEqual(rooms[id], 1, id)
			end
			local lit = 0
			for _, room in FarmLayout.rooms do
				lit += if room.lit then 1 else 0
			end
			T.expectEqual(lit, 5, "le reste dans le noir")
		end)

		T.it("pose un maïs haut qu'on traverse et une eau qu'on contourne", function()
			local corn, barriers, waters = 0, 0, 0
			for _, p in plan.pieces do
				if p.kind == "Corn" then
					corn += 1
					T.expect(p.size.Y > 6, "maïs plus haut que les yeux")
				elseif p.kind == "Barrier" then
					barriers += 1
				elseif p.kind == "Water" then
					waters += 1
				end
			end
			T.expect(corn > 50, corn .. " rangs de maïs")
			T.expect(waters >= 1 and barriers == waters, "une barrière par bassin")
		end)

		T.it("met la camionnette dans la cour", function()
			T.expectEqual(FarmLayout.car.room, "Yard")
			T.expectEqual(FarmLayout.car.shape, "Van")
		end)

		T.it("reste sous le budget de blocs de la maison v1 (≈ 3 150)", function()
			local visible = 0
			for _, p in plan.pieces do
				if p.kind ~= "Zone" and p.kind ~= "Anchor" and p.kind ~= "Boundary" and p.kind ~= "Barrier" then
					visible += 1
				end
			end
			T.expect(#plan.pieces < 3150, #plan.pieces .. " blocs")
			T.expect(visible > 500, visible .. " blocs visibles")
		end)
	end)

	T.describe("FarmLayout : emplacements tagués", function()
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

		T.it("répartit une vingtaine d'emplacements d'objectif entre bâtiments et dehors, loin du but", function()
			local spots = tagged(MapTags.KeySpot)
			T.expect(#spots >= 18 and #spots <= 25, #spots .. " emplacements")
			local inside, outside, rooms = 0, 0, {}
			for _, s in spots do
				rooms[s.room] = true
				if byId[s.room].outdoor then
					outside += 1
				else
					inside += 1
				end
				T.expect(s.room ~= "Yard" and s.room ~= exit.room, s.name .. " trop près du but")
			end
			T.expect(inside >= 6 and outside >= 6, string.format("%d dedans, %d dehors", inside, outside))
		end)

		T.it("tague une quarantaine de points de bascule des trois types, sur des portes existantes", function()
			local doors = {}
			for _, door in FarmLayout.doors do
				doors[door.id] = true
			end
			local points = tagged(MapTags.TippingPoint)
			T.expect(#points >= 35 and #points <= 50, #points .. " points de bascule")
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
				T.expectEqual(buildingOf[p.room], "Farmhouse", p.name)
				local kind = p.attributes[MapTags.Attributes.TrapKind]
				kinds[kind] = (kinds[kind] or 0) + 1
			end
			T.expectEqual(kinds.Chandelier, 1)
			T.expect((kinds.Shelf or 0) >= 1 and (kinds.WetFloor or 0) >= 1, "étagère et carrelage")
			T.expectEqual(#tagged(MapTags.Breaker), 1, "disjoncteur (lu par LightService)")
		end)
	end)

	T.describe("HouseBuilder.build : ferme", function()
		local world = Instance.new("Folder")
		local farm = HouseBuilder.build(world)

		T.it("construit la ferme par défaut, la camionnette taguée dans la cour", function()
			T.expect(farm:FindFirstChild("Yard"), "dossier Yard")
			local van = farm.Yard.EscapeCar
			T.expect(van:HasTag(MapTags.EscapeCar) and van.PrimaryPart ~= nil, "camionnette")
			T.expect(van:FindFirstChild("Cargo"), "caisse de la camionnette")
		end)

		T.it(
			"rend le maïs traversable et la surface de l'eau sans collision, barrée par un bloc invisible",
			function()
				local corn, emitters = 0, 0
				for _, d in farm:GetDescendants() do
					if d:IsA("BasePart") and d:HasTag(MapTags.Corn) then
						corn += 1
						T.expect(
							not d.CanCollide and d.CanQuery and d.Transparency == 0,
							d.Name .. " : traversable, arrête la vue"
						)
					elseif d:IsA("ParticleEmitter") then
						emitters += 1
					end
				end
				T.expect(corn > 50, "maïs")
				T.expect(emitters >= 3, "brume au sol")
				local water = farm.Pond.PondWest
				T.expect(water:HasTag(MapTags.Water) and not water.CanCollide, "eau")
				local barrier = farm.Pond.PondWestBarrier
				T.expect(barrier.CanCollide and barrier.Transparency == 1 and not barrier.CanQuery, "barrière")
			end
		)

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
			T.expectEqual(farm.Pond.Pontoon.Color, HouseBuilder.COLORS.Planks)
			for _, tint in HouseGeometry.TINTS do
				T.expect(HouseBuilder.COLORS[tint] ~= nil, tint .. " sans couleur")
			end
		end)

		T.it("reste en blocs gris (aucun habillage)", function()
			T.expectEqual(farm.Common.CommonFloor.Material.Name, "SmoothPlastic")
			T.expectEqual(farm.Nave.NaveWallSouth1.Material.Name, "SmoothPlastic")
			local windows = 0
			for _, d in farm:GetDescendants() do
				if string.find(d.Name, "Window", 1, true) then
					windows += 1
				end
			end
			T.expectEqual(windows, 0, "aucune fenêtre factice")
		end)
	end)
end
