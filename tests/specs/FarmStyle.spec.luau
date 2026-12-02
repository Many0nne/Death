-- Habillage de la ferme (#165) : profils et résolution des toits (Shared.Envelope), palette et familles
-- (Shared.FarmStyle), et garantie de fond : l'habillage ne change ni le passage ni la vue au sol (MapMetrics), la carte
-- se joue comme en blocs gris.
return function(T, Loader)
	local loader = Loader.new()
	local Envelope = loader:require("src/shared/Envelope")
	local FarmLayout = loader:require("src/shared/FarmLayout")
	local FarmStyle = loader:require("src/shared/FarmStyle")
	local HouseGeometry = loader:require("src/shared/HouseGeometry")
	local HouseStyle = loader:require("src/shared/HouseStyle")
	local MapMetrics = loader:require("src/shared/MapMetrics")

	local plan = HouseGeometry.build(FarmLayout)

	-- Cette méthode permet de copier la ferme sans son habillage (blocs gris, sans toits) lorsque l'on compare ce que
	-- l'habillage change.
	local function plainFarm()
		local plain = table.clone(FarmLayout)
		plain.style = nil
		plain.roofs = nil
		plain.plain = true
		local props = {}
		for i, p in FarmLayout.props do
			props[i] = table.clone(p)
			props[i].dress = nil
		end
		plain.props = props
		return plain
	end

	T.describe("Envelope.profile", function()
		T.it("donne un toit à deux pans symétrique, faîtage au milieu", function()
			local pts = Envelope.profile({ shape = "Gable", pitch = 45 }, 20)
			T.expectEqual(#pts, 3)
			T.expectEqual(pts[2][1], 10)
			T.expectNear(pts[2][2], 10, 1e-9)
			T.expectEqual(pts[1][2], 0)
			T.expectEqual(pts[3][2], 0)
		end)

		T.it("brise le toit de grange : pente raide en bas, douce en haut", function()
			local pts = Envelope.profile({ shape = "Gambrel", gambrel = { lowerRun = 5, lower = 60, upper = 20 } }, 40)
			T.expectEqual(#pts, 5)
			local low = pts[2][2] / pts[2][1]
			local high = (pts[3][2] - pts[2][2]) / (pts[3][1] - pts[2][1])
			T.expect(low > high, "pente basse plus raide")
			T.expectNear(pts[4][2], pts[2][2], 1e-9)
		end)

		T.it("replie un toit brisé trop étroit en deux pans (aucun segment nul)", function()
			local pts = Envelope.profile({ shape = "Gambrel", gambrel = { lowerRun = 7, lower = 56, upper = 22 } }, 12)
			T.expectEqual(#pts, 3)
			T.expect(pts[2][1] > pts[1][1] and pts[3][1] > pts[2][1], "points distincts")
		end)

		T.it("pose l'appentis bas du côté de sa pente", function()
			local north = Envelope.profile({ shape = "LeanTo", pitch = 10, fall = "North" }, 20)
			T.expect(north[1][2] > 0 and north[2][2] == 0, "bas au nord (u = largeur)")
			local south = Envelope.profile({ shape = "LeanTo", pitch = 10, fall = "South" }, 20)
			T.expect(south[1][2] == 0 and south[2][2] > 0, "bas au sud (u = 0)")
		end)
	end)

	T.describe("Envelope.resolve : toits de la ferme", function()
		local roofs, problems = Envelope.resolve(FarmLayout, HouseGeometry)

		T.it("couvre chaque pièce du haut d'un toit et d'un seul, sans incohérence", function()
			T.expectEqual(#problems, 0, table.concat(problems, " ; "))
			T.expectEqual(#roofs, #FarmLayout.roofs)
		end)

		T.it("pose chaque toit sur la plus haute dalle de ses pièces", function()
			local byId = HouseGeometry.roomsById(FarmLayout)
			for _, def in FarmLayout.roofs do
				for _, r in roofs do
					if r.id == def.id then
						local top = 0
						for _, id in def.rooms do
							top = math.max(top, HouseGeometry.topY(FarmLayout, byId[id]) + FarmLayout.SLAB)
						end
						T.expectEqual(r.base, top, r.id)
					end
				end
			end
		end)

		T.it("supprime le débord entre les deux toits de la grange (noue), le garde ailleurs", function()
			local nave, aisle
			for _, r in roofs do
				if r.id == "BarnRoof" then
					nave = r
				elseif r.id == "BarnAisleRoof" then
					aisle = r
				end
			end
			T.expectEqual(nave.overhang[2], 0, "nef côté bas-côté")
			T.expectEqual(aisle.overhang[1], 0, "bas-côté côté nef")
			T.expect(nave.overhang[1] > 0 and aisle.overhang[2] > 0, "avant-toits libres")
		end)

		T.it("donne la hauteur du toit en un point (faîtage le plus haut), rien dehors", function()
			local r = roofs[1]
			local top = 0
			for _, pt in r.points do
				top = math.max(top, pt[2])
			end
			local x = if r.ridge == "X" then (r.x0 + r.x1) / 2 else r.x0 + r.width / 2
			local z = if r.ridge == "X" then r.z0 + r.width / 2 else (r.z0 + r.z1) / 2
			T.expectNear(Envelope.roofTop(roofs, x, z) :: number, r.base + top + Envelope.ROOF_THICKNESS, 1e-6)
			T.expectEqual(Envelope.roofTop(roofs, 2, 2), nil)
		end)

		T.it("signale un toit sur une zone extérieure et une pièce du haut sans toit", function()
			local broken = table.clone(FarmLayout)
			broken.roofs = table.clone(FarmLayout.roofs)
			table.remove(broken.roofs, #broken.roofs)
			table.insert(broken.roofs, { id = "Bad", rooms = { "Yard" }, ridge = "X", shape = "Gable", pitch = 30 })
			local _, errs = Envelope.resolve(broken, HouseGeometry)
			local text = table.concat(errs, "\n")
			T.expect(string.find(text, "Bad", 1, true) ~= nil, "toit sur la cour")
			T.expect(string.find(text, "Cabin", 1, true) ~= nil, "cabane sans toit")
		end)
	end)

	T.describe("Habillage : la carte se joue comme en blocs gris", function()
		T.it("ne change aucune case praticable ni la vue au sol dehors (raster de MapMetrics)", function()
			local plain = plainFarm()
			local a = MapMetrics.raster(plain, HouseGeometry.build(plain))
			local b = MapMetrics.raster(FarmLayout, plan)
			local solid, sight = 0, 0
			for i = 1, #a.solid do
				if a.solid[i] ~= b.solid[i] then
					solid += 1
				end
				if a.outdoor[i] and math.abs(a.sight[i] - b.sight[i]) > 1e-6 then
					sight += 1
				end
			end
			T.expectEqual(solid, 0, "cases praticables changées")
			T.expectEqual(sight, 0, "obstacles de vue dehors changés")
		end)

		T.it("ne rend aucun toit plus bas que ce qu'il couvre (ni pan sous une dalle)", function()
			local roofs = plan.roofs
			for _, p in plan.pieces do
				if p.kind == "Roof" and string.find(p.name, "Panel", 1, true) then
					local minV = HouseGeometry.extent(p)
					local base = math.huge
					for _, r in roofs do
						if string.sub(p.name, 1, #r.id + 5) == r.id .. "Panel" then
							base = r.base
						end
					end
					-- Avant-toit : il descend sous la dalle de son débord (1,5 stud de pente) au plus
					T.expect(minV.Y > base - Envelope.EAVE - 1, p.name)
				end
			end
		end)

		T.it("donne des axes directs aux pans et aux pignons (coins Roblox bien orientés)", function()
			local wedges = 0
			for _, p in plan.pieces do
				if p.basis and (p.kind == "Roof" or p.kind == "Trim") then
					local x, y, z = p.basis[1], p.basis[2], p.basis[3]
					T.expectNear(x:Dot(y), 0, 1e-6)
					T.expectNear(x:Cross(y):Dot(z), 1, 1e-6)
					if p.shape == "Wedge" then
						wedges += 1
						T.expectNear(y.Y, 1, 1e-6)
					end
				end
			end
			T.expect(wedges >= 2 * #FarmLayout.roofs, wedges .. " coins de pignon")
		end)
	end)

	T.describe("FarmStyle : palette et familles", function()
		T.it("fond la palette dans HouseStyle sans écraser une surface de la maison", function()
			for name, surface in FarmStyle.surfaces do
				T.expect(HouseStyle.surfaces[name] == surface, name)
				T.expect(Enum.Material[surface.material] ~= nil, name .. " : matériau " .. surface.material)
			end
		end)

		T.it("donne une famille connue à chaque bâtiment, des surfaces connues à chaque famille", function()
			for _, room in FarmLayout.rooms do
				if not room.outdoor then
					T.expect(FarmStyle.families[room.family] ~= nil, room.id .. " sans famille")
				end
			end
			for id, f in FarmStyle.families do
				for _, key in { "facade", "wall", "floor", "ceiling", "roof" } do
					T.expect(HouseStyle.surfaces[f[key]] ~= nil, id .. "." .. key)
				end
			end
		end)

		T.it("distingue les familles par leur façade ou leur toit", function()
			local seen = {}
			for id, f in FarmStyle.families do
				local key = f.facade .. "/" .. f.roof
				T.expect(seen[key] == nil, id .. " comme " .. tostring(seen[key]))
				seen[key] = id
			end
		end)

		T.it("habille chaque meuble de la ferme hors pièges et disjoncteur", function()
			for _, p in FarmLayout.props do
				if not p.style and not p.tag then
					T.expect(p.dress ~= nil, p.id .. " sans habillage")
				end
			end
		end)

		T.it("comble le haut des structures et des machines (on ne tient jamais en l'air au-dessus)", function()
			-- Volume plein invisible : son dessus doit être couvert par l'habillage là où l'on peut monter
			local tops = {}
			for _, p in plan.pieces do
				if p.kind == "Dressing" and p.group then
					local _, maxV = HouseGeometry.extent(p)
					tops[p.group] = math.max(tops[p.group] or -math.huge, maxV.Y)
				end
			end
			for _, p in plan.pieces do
				if p.collider then
					local _, maxV = HouseGeometry.extent(p)
					T.expect(
						(tops[p.group] or -math.huge) >= maxV.Y - 0.35,
						string.format("%s : habillage %.2f sous le volume %.2f", p.name, tops[p.group] or 0, maxV.Y)
					)
				end
			end
		end)

		T.it("garde les fenêtres aux familles qui en ont (aucune au hangar)", function()
			local byId = HouseGeometry.roomsById(FarmLayout)
			local hangar, house, shutters = 0, 0, 0
			for _, p in plan.pieces do
				if p.kind == "Window" then
					local family = byId[p.room].family
					if family == "Hangar" then
						hangar += 1
					elseif family == "Farmhouse" then
						house += 1
						if string.find(p.name, "Shutter", 1, true) then
							shutters += 1
						end
					end
				end
			end
			T.expectEqual(hangar, 0)
			T.expect(
				house > 10 and shutters > 0,
				string.format("corps de ferme : %d blocs, %d volets", house, shutters)
			)
		end)
	end)
end
