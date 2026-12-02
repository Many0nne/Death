-- DeathLook : ce que voit un joueur de la Mort (#80, #142) : voilée, un trouble lisible de près à la lumière ; révélée,
-- le vrai corps et la faux ; transitions calées sur le geste ; la Mort se voit toujours avec sa faux.
return function(T, Loader)
	local loader = Loader.new()
	local DeathLook = loader:require("src/shared/DeathLook")

	local View = DeathLook.View

	-- Cette méthode permet de faire avancer un fondu de `seconds` par frames de 1/60 s lorsque le test mesure sa durée ;
	-- renvoie la valeur atteinte et le temps mis pour atteindre la cible.
	local function run(current, target, rise, fall, seconds)
		local dt, t, reached = 1 / 60, 0, nil
		while t < seconds - 1e-9 do
			current = DeathLook.approach(current, target, rise, fall, dt)
			t += dt
			if reached == nil and current == target then
				reached = t
			end
		end
		return current, reached
	end

	T.describe("DeathLook.veilFrame : voilée / révélée calées sur le geste (#142)", function()
		local Veil = { Veiled = "Veiled", Revealing = "Revealing", Revealed = "Revealed", Veiling = "Veiling" }

		T.it("voilée : trouble seul ; révélée : vrai modèle seul", function()
			local veiled = DeathLook.veilFrame(Veil.Veiled, 0)
			T.expectEqual(veiled.body, 0)
			T.expectEqual(veiled.trouble, 1)
			local revealed = DeathLook.veilFrame(Veil.Revealed, 0)
			T.expectEqual(revealed.body, 1)
			T.expectEqual(revealed.trouble, 0)
		end)

		T.it("révélation : le trouble enfle, puis la silhouette en sort pendant que la cape se déploie", function()
			local start = DeathLook.veilFrame(Veil.Revealing, 0)
			T.expectEqual(start.body, 0, "rien encore")
			T.expectNear(start.trouble, 1, 1e-6, "pas de saut depuis la Mort voilée")
			local swell = DeathLook.veilFrame(Veil.Revealing, 0.3)
			T.expect(swell.trouble > 1.2, "l'air se déchire : " .. swell.trouble)
			local mid = DeathLook.veilFrame(Veil.Revealing, 0.55)
			T.expect(mid.body > 0.4 and mid.body < 0.9, "sort du trouble : " .. mid.body)
			T.expect(mid.flare > 0.6, "cape déployée : " .. mid.flare)
			local done = DeathLook.veilFrame(Veil.Revealing, 1.2)
			T.expectNear(done.body, 1, 1e-6)
			T.expectNear(done.trouble, 0, 1e-6)
			T.expectNear(done.flare, 0, 1e-6, "pas de saut vers la Mort révélée")
			T.expectEqual(done.to, "Bind", "le geste revient à la pose du modèle")
		end)

		T.it("voile : la cape s'enroule puis la silhouette se dissout dans le trouble", function()
			local start = DeathLook.veilFrame(Veil.Veiling, 0)
			T.expectEqual(start.body, 1, "pas de saut depuis la Mort révélée")
			T.expectEqual(start.trouble, 0)
			local wrapped = DeathLook.veilFrame(Veil.Veiling, 0.75)
			T.expect(wrapped.wrap > 0.9, "cape enroulée")
			T.expect(wrapped.body > 0.7, "encore là pendant le geste")
			local done = DeathLook.veilFrame(Veil.Veiling, 2)
			T.expectEqual(done.body, 0)
			T.expectNear(done.trouble, 1, 1e-6, "pas de saut vers la Mort voilée")
			T.expectNear(done.wrap, 0, 1e-6)
		end)

		T.it("geste : poses clés encadrantes, part lissée", function()
			local from, to, w = DeathLook.keyAt(DeathLook.REVEAL_KEYS, 0.15)
			T.expectEqual(from, "Bind")
			T.expectEqual(to, "HoodGrab")
			T.expectNear(w, 0.5, 1e-6)
			local a, b = DeathLook.keyAt(DeathLook.REVEAL_KEYS, 0.7)
			T.expectEqual(a, "HoodThrow")
			T.expectEqual(b, "ScytheRaise")
			local last, same, w2 = DeathLook.keyAt(DeathLook.REVEAL_KEYS, 5)
			T.expectEqual(last, "Bind")
			T.expectEqual(same, "Bind")
			T.expectEqual(w2, 0)
		end)

		T.it("transitions sans saut : aucune valeur ne bondit d'une frame à l'autre", function()
			for _, state in { Veil.Revealing, Veil.Veiling } do
				local duration = if state == Veil.Revealing then 1.2 else 2
				local prev = DeathLook.veilFrame(state, 0)
				for i = 1, math.floor(duration * 60) do
					local f = DeathLook.veilFrame(state, i / 60)
					for _, key in { "body", "trouble", "flare", "wrap" } do
						T.expect(
							math.abs(f[key] - prev[key]) < 0.1,
							string.format("%s %s à %.2f s", state, key, i / 60)
						)
					end
					prev = f
				end
			end
		end)
	end)

	T.describe("DeathLook : trouble vu d'un mortel (#142)", function()
		T.it("éclairée : lisible jusqu'à 15 studs, plus rien à 25", function()
			T.expectEqual(DeathLook.troubleSight(true, 10), 1)
			T.expectEqual(DeathLook.troubleSight(true, 15), 1)
			T.expect(DeathLook.troubleSight(true, 20) > 0 and DeathLook.troubleSight(true, 20) < 1)
			T.expectEqual(DeathLook.troubleSight(true, 25), 0)
		end)

		T.it("dans le noir : presque rien, même de près", function()
			T.expect(DeathLook.troubleSight(false, 2) <= 0.15)
			T.expectEqual(DeathLook.troubleSight(false, 15), 0)
		end)

		T.it("voilée : vrai corps et faux cachés, verre et remplissage du trouble selon la vue, fumée", function()
			local frame = DeathLook.veilFrame("Veiled", 0)
			local near = DeathLook.layers(View.Mortal, frame, 1)
			T.expectEqual(near.body, 1, "vrai corps caché")
			T.expectNear(near.glass, DeathLook.TROUBLE.glass, 1e-6)
			T.expectNear(near.fill, DeathLook.TROUBLE.fill, 1e-6)
			T.expect(near.fill > 0.8, "silhouette à peine devinable")
			T.expectEqual(near.smoke, 1)
			T.expectEqual(near.modelSmoke, false)
			local far = DeathLook.layers(View.Mortal, frame, 0)
			T.expectEqual(far.glass, 1, "rien au loin")
			T.expectEqual(far.fill, 1)
			T.expectEqual(far.smoke, 0, "ni fumée ni braises au loin")
			local dark = DeathLook.layers(View.Mortal, frame, DeathLook.troubleSight(false, 3))
			T.expect(dark.smoke <= 0.15, "presque rien dans le noir, même de près")
		end)

		T.it("révélée : vrai corps, plus de trouble ni de fumée du trouble, fumées du modèle rendues", function()
			local l = DeathLook.layers(View.Mortal, DeathLook.veilFrame("Revealed", 0), 1)
			T.expectEqual(l.body, 0)
			T.expectEqual(l.glass, 1)
			T.expectEqual(l.fill, 1)
			T.expectEqual(l.smoke, 0)
			T.expectEqual(l.modelSmoke, true)
		end)

		T.it("la Mort se voit : voile noir voilée, plein révélée, jamais de trouble", function()
			local veiled = DeathLook.layers(View.Self, DeathLook.veilFrame("Veiled", 0), 1)
			local revealed = DeathLook.layers(View.Self, DeathLook.veilFrame("Revealed", 0), 1)
			T.expectEqual(veiled.body, 0)
			T.expectNear(veiled.fill, DeathLook.SELF_VEIL.veiled)
			T.expectNear(revealed.fill, DeathLook.SELF_VEIL.revealed)
			T.expectEqual(veiled.glass, 1)
			T.expectEqual(veiled.smoke, 0)
		end)

		T.it("l'air ondule : chaque volume change un peu de taille, jamais plus que SHIMMER.amount", function()
			local sizes = { Vector3.new(2, 1, 1.6), Vector3.new(2.2, 1, 1.8) }
			local a, b = DeathLook.shimmer(sizes, 0.3), DeathLook.shimmer(sizes, 0.6)
			T.expect(a[1] ~= b[1], "bouge")
			for k, size in a do
				T.expect(math.abs(size.X / sizes[k].X - 1) <= DeathLook.SHIMMER.amount + 1e-9)
			end
		end)
	end)

	T.describe("DeathLook : téléportation (dissipation)", function()
		T.it("une glissade n'est pas un saut, même après une saccade ; une reformation lointaine l'est", function()
			local a = Vector3.new(0, 3, 0)
			T.expect(not DeathLook.jumped(a, a + Vector3.new(4.4, 0, 0), 0.2), "22 studs/s à 5 images/s")
			T.expect(not DeathLook.jumped(a, a + Vector3.new(17.6, 0, 0), 0.8), "22 studs/s, frame de 0,8 s")
			T.expect(DeathLook.jumped(a, a + Vector3.new(50, 0, 0), 1 / 60), "reformée à 50 studs")
			T.expect(not DeathLook.jumped(nil, a, 1 / 60), "position inconnue")
		end)

		T.it("cachée tout entière juste après un saut", function()
			local h = DeathLook.hidden()
			T.expectEqual(h.body, 1)
			T.expectEqual(h.glass, 1)
			T.expectEqual(h.fill, 1)
			T.expectEqual(h.smoke, 0)
		end)
	end)

	T.describe("DeathLook.approach", function()
		T.it("monte en riseTime, redescend en fallTime", function()
			local opened, openTime = run(0, 1, 0.4, 0.8, 2)
			T.expectEqual(opened, 1)
			T.expectNear(openTime, 0.4, 1 / 60 + 1e-6)
			local closed, closeTime = run(1, 0, 0.4, 0.8, 2)
			T.expectEqual(closed, 0)
			T.expectNear(closeTime, 0.8, 1 / 60 + 1e-6)
		end)

		T.it("durée nulle : immédiat", function()
			T.expectEqual(DeathLook.approach(0, 1, 0, 0, 1 / 60), 1)
		end)
	end)

	T.describe("DeathLook.bounds", function()
		T.it("mesure bas, haut et rayon dans le repère de la racine, même tournée", function()
			local root = CFrame.new(10, 5, 0) * CFrame.Angles(0, math.rad(90), 0)
			local boxes = {
				{ cframe = root * CFrame.new(0, -1, 0), size = Vector3.new(2, 6, 2) }, -- robe, de -4 à 2
				{ cframe = root * CFrame.new(0, 2.5, 0), size = Vector3.new(1, 1, 1) }, -- capuche, jusqu'à 3
			}
			local b = DeathLook.bounds(root, boxes)
			T.expect(b ~= nil)
			assert(b)
			T.expectNear(b.bottom, -4, 1e-4)
			T.expectNear(b.top, 3, 1e-4)
			T.expectNear(b.radius, math.sqrt(2), 1e-4)
		end)

		T.it("aucune pièce : nil", function()
			T.expectEqual(DeathLook.bounds(CFrame.new(), {}), nil)
		end)
	end)

	T.describe("DeathLook.column : volume du trouble (forme de la colonne d'ombre, #98)", function()
		-- La Mort de docs/assets.md : racine à 3,65 studs du sol, sommet à 7,4 ; tournée vers -Z (droite : +X)
		local floorY = 0
		local top = 7.4
		local C = DeathLook.COLUMN
		local headY = floorY + C.HEAD_AT * (top - floorY)
		local root = CFrame.new(0, 3.65, 0)
		-- Cette méthode permet de poser une colonne de test lorsque seuls la vitesse, l'instant, l'ourlet et la caméra
		-- changent.
		local function column(velocity: Vector3?, t: number?, hem: Vector3?, camera: Vector3?)
			return DeathLook.column({
				root = root,
				floorY = floorY,
				top = top,
				hem = hem,
				camera = camera,
				velocity = velocity or Vector3.zero,
				t = t or 0,
			})
		end
		-- Cette méthode permet de donner le bord de la silhouette à la hauteur y lorsque le test mesure le flanc : le plus
		-- loin, le long de `axis` (X : vue de face, Z : de profil), que va la réunion des couches.
		local function edge(c, y: number, axis: Vector3): number
			local best = -math.huge
			for k = 1, C.LAYERS do
				local piece = c.pieces[k]
				local p = piece.cframe.Position
				local half = piece.size / 2
				local dy = (y - p.Y) / half.Y
				if math.abs(dy) < 1 then
					local reach = if axis.X ~= 0 then half.X else half.Z
					best = math.max(best, p:Dot(axis) + reach * math.sqrt(1 - dy * dy))
				end
			end
			return best
		end
		-- Cette méthode permet de mesurer la plus grosse bosse du flanc lorsque le test vérifie qu'il est lisse : à chaque
		-- creux du bord (du pied à la capuche), sa profondeur sous les bords voisins à ±0,8 stud ; une courbe régulière
		-- (évasement, capuche) n'a pas de creux.
		local function bumpiness(c, axis: Vector3): number
			local es = {}
			local y = floorY + 0.3
			while y <= headY - 0.2 do
				table.insert(es, edge(c, y, axis))
				y += 0.05
			end
			local worst = 0
			for i = 2, #es - 1 do
				if es[i] < es[i - 1] and es[i] <= es[i + 1] then
					local left, right = es[i], es[i]
					for j = math.max(1, i - 16), i do
						left = math.max(left, es[j])
					end
					for j = i, math.min(#es, i + 16) do
						right = math.max(right, es[j])
					end
					worst = math.max(worst, math.min(left, right) - es[i])
				end
			end
			return worst
		end

		T.it("toujours le même nombre de morceaux, dans le même ordre", function()
			T.expectEqual(#column().pieces, DeathLook.columnPieces())
			T.expectEqual(#column(Vector3.new(0, 0, -16), 3.7).pieces, DeathLook.columnPieces())
		end)

		T.it(
			"flanc lisse : aucune bosse de plus de 0,05 stud, de face comme de profil, immobile ou penchée",
			function()
				for _, c in
					{ column(), column(nil, 1.7), column(Vector3.new(0, 0, -9), 0.6, Vector3.new(0.3, 1.1, 0.5)) }
				do
					T.expect(bumpiness(c, Vector3.xAxis) < 0.05, "de face : " .. bumpiness(c, Vector3.xAxis))
					T.expect(bumpiness(c, Vector3.zAxis) < 0.05, "de dos : " .. bumpiness(c, Vector3.zAxis))
					T.expect(bumpiness(c, -Vector3.zAxis) < 0.05, "de face (profil) : " .. bumpiness(c, -Vector3.zAxis))
				end
			end
		)

		T.it("profil : évasé progressivement vers le sol, régulier ensuite, rétréci vers la capuche", function()
			local c = column()
			local foot = edge(c, floorY + 0.75, Vector3.xAxis)
			local waist = edge(c, floorY + 0.3 * (headY - floorY), Vector3.xAxis)
			T.expect(foot > waist + 0.2, "le pied s'évase")
			T.expect(edge(c, floorY + C.LIFT - 0.05, Vector3.xAxis) == -math.huge, "pas de contact net avec le sol")
			local previous = math.huge
			local y = floorY + 0.75
			while y <= floorY + 0.3 * (headY - floorY) do
				local e = edge(c, y, Vector3.xAxis)
				T.expect(e <= previous + 0.005, "évasement sans escalier")
				previous = e
				y += 0.05
			end
			local widths = {}
			for u = 0.3, 0.7, 0.05 do
				table.insert(widths, edge(c, floorY + u * (headY - floorY), Vector3.xAxis))
			end
			T.expect(math.max(table.unpack(widths)) - math.min(table.unpack(widths)) < 0.15, "colonne régulière")
			T.expect(waist > 0.25 * 7.4 / 2, "assez large pour avaler le corps")
			T.expect(edge(c, headY, Vector3.xAxis) < waist * 0.75, "la capuche plus étroite que le corps")
		end)

		T.it("pointe de capuche au sommet du corps, plus étroite que la capuche", function()
			local c = column()
			local tip = c.pieces[C.LAYERS + 1]
			local apex = tip.cframe:PointToWorldSpace(Vector3.new(0, tip.size.Y / 2, 0))
			T.expectNear(apex.Y, top, 0.15)
			T.expect(tip.size.X < c.pieces[C.LAYERS].size.X * 0.6, "une pointe, pas une boule")
		end)

		T.it("jupe au ras du sol, pas plus large que le pied + 10 %, sans langue à l'arrêt", function()
			local c = column()
			local skirt = c.pieces[C.LAYERS + 2]
			T.expectNear(skirt.cframe.Position.Y, floorY, 1e-6)
			T.expect(skirt.size.Y <= 0.4, "basse")
			local foot = edge(c, floorY + 0.75, Vector3.xAxis)
			T.expect(skirt.size.X / 2 <= foot * 1.1, "pas plus large que le pied + 10 %")
			local tail = c.pieces[C.LAYERS + 3]
			T.expect(tail.size.X < 0.1 and tail.size.Z < 0.1, "immobile : pas de langue")
		end)

		T.it(
			"en glissant, une langue étroite qui part de sous le pied et s'effile en pointe vers l'arrière",
			function()
				local c = column(Vector3.new(0, 0, -9))
				local tail = c.pieces[C.LAYERS + 3]
				local skirt = c.pieces[C.LAYERS + 2]
				T.expect(tail.size.Z > 2, "longue")
				T.expect(tail.size.X < skirt.size.X, "plus étroite que la jupe")
				local ends = {
					tail.cframe:PointToWorldSpace(Vector3.new(0, 0, -tail.size.Z / 2)),
					tail.cframe:PointToWorldSpace(Vector3.new(0, 0, tail.size.Z / 2)),
				}
				local rear = math.max(ends[1].Z, ends[2].Z)
				T.expect(
					rear > 2.5 and rear < 4.5,
					"pointe 2,5 à 4,5 studs derrière la Mort qui avance vers -Z : " .. rear
				)
				T.expect(
					math.min(ends[1].Z, ends[2].Z) < skirt.cframe.Position.Z + skirt.size.Z / 2,
					"part de sous le pied"
				)
				T.expectNear(tail.cframe.Position.Y, floorY, 1e-6, "au ras du sol")
			end
		)

		T.it("le bas suit l'ourlet de la cape (os de la robe), la capuche reste sur la tête", function()
			local base = column()
			local swayed = column(nil, nil, Vector3.new(0.6, 1, 0.4))
			local foot = swayed.pieces[1].cframe.Position - base.pieces[1].cframe.Position
			T.expectNear(foot.X, 0.6, 1e-6)
			T.expectNear(foot.Z, 0.4, 1e-6)
			local hood = swayed.pieces[C.LAYERS].cframe.Position - base.pieces[C.LAYERS].cframe.Position
			T.expectNear(hood.X, 0, 1e-6)
		end)

		T.it(
			"onde lente : chaque bord bouge à son rythme (3 à 5 s), de 3 à 4 % de la largeur, sans bosse",
			function()
				local y = floorY + 0.45 * (headY - floorY)
				local rights, lefts = {}, {}
				for k = 0, 200 do
					local c = column(nil, k * 0.05)
					table.insert(rights, edge(c, y, Vector3.xAxis))
					table.insert(lefts, edge(c, y, -Vector3.xAxis))
					T.expect(bumpiness(c, Vector3.xAxis) < 0.05, "pas de bosse")
					T.expect(bumpiness(c, -Vector3.xAxis) < 0.05, "pas de bosse à gauche")
				end
				local width = edge(column(), y, Vector3.xAxis)
				local function swing(list)
					return (math.max(table.unpack(list)) - math.min(table.unpack(list))) / 2 / width
				end
				T.expect(swing(rights) > 0.025 and swing(rights) < 0.045, "amplitude à droite : " .. swing(rights))
				T.expect(swing(lefts) > 0.025 and swing(lefts) < 0.045, "amplitude à gauche : " .. swing(lefts))
				-- période : écart moyen entre deux passages par la moyenne, montants
				local function period(list)
					local mean = 0
					for _, v in list do
						mean += v / #list
					end
					local ups = {}
					for k = 2, #list do
						if list[k - 1] < mean and list[k] >= mean then
							table.insert(ups, k * 0.05)
						end
					end
					return (ups[#ups] - ups[1]) / (#ups - 1)
				end
				T.expect(period(rights) > 3 and period(rights) < 5, "période à droite : " .. period(rights))
				T.expect(period(lefts) > 3 and period(lefts) < 5, "période à gauche : " .. period(lefts))
				T.expect(math.abs(period(rights) - period(lefts)) > 0.3, "asymétrique")
				for k = 1, C.LAYERS do
					T.expectNear(column(nil, 0).pieces[k].size.X, column(nil, 1.7).pieces[k].size.X, 0.05 * width * 2)
				end
			end
		)

		T.it(
			"fumées du bord : sur les flancs vus de la caméra, tournées vers l'extérieur, sous les épaules",
			function()
				local camera = Vector3.new(10, 4, 0)
				local c = column(nil, nil, nil, camera)
				T.expectEqual(#c.flanks, 4)
				for k, flank in c.flanks do
					local out = flank.cframe.RightVector
					T.expectNear(out.X, 0, 1e-6, "perpendiculaire au regard")
					local p = flank.cframe.Position
					T.expect(p:Dot(out) > 0.6, "sur le bord, pas dans le cœur (" .. k .. ")")
					T.expect(p:Dot(out) < 1.4, "sur le bord, pas loin dans la pièce (" .. k .. ")")
				end
				T.expect(
					c.flanks[1].cframe.RightVector:Dot(c.flanks[2].cframe.RightVector) < -0.99,
					"un de chaque côté"
				)
				local low, high = c.flanks[1], c.flanks[3]
				local shoulderY = floorY + 0.62 * (headY - floorY)
				T.expect(low.cframe.Position.Y - low.size.Y / 2 < 0.5, "jusqu'au pied")
				T.expect(high.cframe.Position.Y + high.size.Y / 2 < shoulderY, "rien au-dessus des épaules")
			end
		)

		T.it(
			"volumes : déchirure sur le corps, fumée du sol au bord du pied, fumée de la langue derrière",
			function()
				local c = column()
				T.expect(c.body.size.Y > 3, "le corps")
				T.expect(c.floor.cframe.Position.Y < 0.5, "au ras du sol")
				local foot = edge(c, floorY + 0.75, Vector3.xAxis)
				T.expect(
					c.floor.size.X / 2 > foot * 1.2 and c.floor.size.X / 2 < foot * 1.5,
					"plus large que le pied, sans aller loin"
				)
				local moving = column(Vector3.new(0, 0, -9))
				local tail = moving.pieces[C.LAYERS + 3]
				T.expectNear(moving.tail.size.Z, tail.size.Z, 1e-6, "la fumée couvre toute la langue")
				T.expect(moving.tail.cframe.Position.Z > 0, "derrière la Mort qui avance vers -Z")
			end
		)
	end)
end
