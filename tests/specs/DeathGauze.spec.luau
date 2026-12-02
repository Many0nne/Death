-- DeathGauze (#142, itération 2) : gaze du voile de la Mort en première personne : couvre tout l'écran voilée, la main
-- gauche la soulève par l'ourlet et la lance par-dessus la tête pour se révéler, la rattrape en haut du cadre et la
-- ramène sur le visage pour se voiler ; pendant la prise, l'ourlet est sous les doigts du viewmodel.
return function(T, Loader)
	local L = Loader.new()
	local G = L:require("src/shared/DeathGauze")
	local P = L:require("src/shared/DeathViewmodelPose")
	local F = L:require("tests/lib/ViewmodelFraming")

	local Veil = { Veiled = "Veiled", Revealing = "Revealing", Revealed = "Revealed", Veiling = "Veiling" }

	-- Cette méthode permet de donner la place de la gaze à un instant d'un geste lorsque le test la cale sur la vraie
	-- main du viewmodel (point de prise projeté comme le fait le jeu).
	local function frameAt(state: string, age: number)
		local viewState = if state == Veil.Revealing then P.State.Reveal else P.State.Veil
		local grip = F.fraction(P.gripPoint(P.fk(P.pose(viewState, { t = 0, moving = 0, veilAge = age }))))
		return G.frame(state, age, grip), grip
	end

	-- Cette méthode permet de donner la part de l'écran que la gaze couvre encore, en moyenne sur la largeur.
	local function covered(frame): number
		local sum = 0
		for k = 0, 20 do
			sum += math.clamp(G.hemAt(frame, k / 20), 0, 1)
		end
		return sum / 21
	end

	T.describe("DeathGauze : voilée et révélée", function()
		T.it("voilée : la gaze couvre tout l'écran, ourlet et effilochures sous le bas", function()
			local f = G.frame(Veil.Veiled, 0)
			T.expect(G.visible(f), "visible")
			T.expectEqual(covered(f), 1)
			T.expect(f.hem > 1.05, "ourlet sous l'écran")
			T.expectEqual(G.frame(nil, 0).hem, f.hem, "sans état : voilée")
		end)

		T.it("révélée et faux dressée : plus rien à l'écran", function()
			for _, state in { Veil.Revealed, "Raised" } do
				local f = G.frame(state, 0)
				T.expect(not G.visible(f), "cachée : " .. state)
				T.expectEqual(covered(f), 0)
			end
		end)
	end)

	T.describe("DeathGauze : révélation (1,2 s)", function()
		T.it("part de la gaze en place, sans saut", function()
			T.expectEqual(frameAt(Veil.Revealing, 0).hem, G.REST_HEM)
		end)

		T.it("pendant la prise, l'ourlet suit les doigts de la main gauche", function()
			for _, age in { 0.35, 0.45, 0.55, 0.6 } do
				local f, grip = frameAt(Veil.Revealing, age)
				assert(grip)
				T.expectNear(f.hem, grip.Y, 0.02, string.format("ourlet sous les doigts à %.2f s", age))
				T.expectNear(f.pinch, grip.X, 1e-6)
			end
		end)

		T.it(
			"le bas de l'écran se dégage d'abord ; soulevée, les côtés pendent plus bas que les doigts",
			function()
				local f = frameAt(Veil.Revealing, 0.45)
				T.expect(covered(f) < 0.9 and covered(f) > 0.2, "à demi soulevée : " .. covered(f))
				T.expect(G.hemAt(f, 0) > f.hem and G.hemAt(f, 1) > f.hem, "côtés plus bas que la prise")
				T.expect(G.gatherAt(f, f.pinch) > 0.9, "tissu froncé sous les doigts")
			end
		)

		T.it("lancée par-dessus la tête : sort par le haut, plus rien à l'écran à 0,95 s, ni ensuite", function()
			for _, age in { G.REVEAL.gone, 1, 1.2 } do
				T.expect(not G.visible(frameAt(Veil.Revealing, age)), string.format("cachée à %.2f s", age))
			end
		end)

		T.it("la part couverte ne fait que baisser, sans à-coup", function()
			local prev = covered(frameAt(Veil.Revealing, 0))
			for i = 1, 72 do
				local c = covered(frameAt(Veil.Revealing, i / 60))
				T.expect(c <= prev + 0.01, string.format("remonte à %.2f s", i / 60))
				T.expect(prev - c < 0.12, string.format("saut à %.2f s", i / 60))
				prev = c
			end
		end)
	end)

	T.describe("DeathGauze : voile (2 s)", function()
		T.it("part de rien ; la gaze retombe par le haut jusqu'à la main", function()
			T.expect(not G.visible(frameAt(Veil.Veiling, 0)), "rien au départ")
			T.expect(not G.visible(frameAt(Veil.Veiling, 0.45)), "pas encore retombée")
			local f = frameAt(Veil.Veiling, 0.75)
			T.expect(G.visible(f) and covered(f) < 0.4, "en haut du cadre avec la main")
		end)

		T.it("ramenée sur le visage : ourlet sous les doigts, côtés encore relevés", function()
			for _, age in { 0.8, 1, 1.2 } do
				local f, grip = frameAt(Veil.Veiling, age)
				assert(grip)
				T.expectNear(f.hem, grip.Y, 0.02, string.format("ourlet sous les doigts à %.2f s", age))
				T.expect(G.hemAt(f, 0) < f.hem, "côté gauche relevé")
			end
		end)

		T.it("lâchée : la gaze couvre tout, se balance puis s'arrête", function()
			local fallen = frameAt(Veil.Veiling, G.VEIL.fallen)
			T.expectEqual(covered(fallen), 1)
			local swing = 0
			for i = 0, 20 do
				swing = math.max(swing, math.abs(frameAt(Veil.Veiling, G.VEIL.release + i * 0.02).settle))
			end
			T.expect(swing > 0.3, "elle se balance")
			T.expect(math.abs(frameAt(Veil.Veiling, 2).settle) < 0.15, "presque arrêtée à la fin")
			T.expectEqual(frameAt(Veil.Veiling, 2).hem, G.REST_HEM, "pas de saut vers la Mort voilée")
		end)

		T.it("la part couverte ne fait que monter", function()
			local prev = covered(frameAt(Veil.Veiling, 0))
			for i = 1, 120 do
				local c = covered(frameAt(Veil.Veiling, i / 60))
				T.expect(c >= prev - 0.01, string.format("redescend à %.2f s", i / 60))
				prev = c
			end
		end)
	end)

	-- Cette méthode permet de donner l'ourlet moyen loin de la prise (à plus de 0,3 écran des doigts) lorsqu'un test
	-- compare la pointe au reste de l'ourlet.
	local function restOfHem(frame): number
		local sum, n = 0, 0
		for k = 0, 40 do
			local x = k / 40
			if math.abs(x - frame.pinch) > 0.3 then
				sum += G.hemAt(frame, x)
				n += 1
			end
		end
		return sum / n
	end

	T.describe("DeathGauze : ourlet pincé (itération 3)", function()
		T.it("soulevée : pointe tirée vers la main, 15 à 20 % de l'écran au-dessus du reste, raide", function()
			for _, age in { 0.4, 0.5 } do
				local f = frameAt(Veil.Revealing, age)
				local tip = G.hemAt(f, f.pinch)
				local height = restOfHem(f) - tip
				T.expect(height >= 0.14 and height <= 0.21, string.format("pointe de %.3f à %.2f s", height, age))
				-- une pointe, pas une vague : à 0,05 écran des doigts, l'ourlet a déjà fait plus de 40 % du chemin
				local near = G.hemAt(f, f.pinch + 0.05) - tip
				T.expect(near > 0.4 * height, string.format("pointe raide : %.3f sur %.3f", near, height))
			end
		end)

		T.it("ramenée sur le visage : pointe tirée vers la main, vers le bas cette fois", function()
			local f = frameAt(Veil.Veiling, 1)
			local height = G.hemAt(f, f.pinch) - restOfHem(f)
			T.expect(height >= 0.14 and height <= 0.21, string.format("pointe de %.3f", height))
		end)

		T.it("ailleurs, un bord irrégulier de 2 à 3 % de la hauteur, pas une sinusoïde", function()
			local flat = { hem = 0.5, pinch = 0.5, sag = 0, hold = 0, settle = 0, ripple = 0 }
			local deviation = 0
			local peaks = {}
			local prev, before = G.hemAt(flat, 0), nil
			for k = 1, 400 do
				local y = G.hemAt(flat, k / 400)
				if math.abs(k / 400 - 0.5) > 0.2 then
					deviation = math.max(deviation, math.abs(y - 0.5))
				end
				if before and prev > before and prev >= y then
					table.insert(peaks, (k - 1) / 400)
				end
				before, prev = prev, y
			end
			T.expect(deviation >= 0.015 and deviation <= 0.03, "amplitude " .. deviation)
			T.expect(#peaks >= 3, "plusieurs bosses")
			local spacing = {}
			for i = 2, #peaks do
				table.insert(spacing, peaks[i] - peaks[i - 1])
			end
			table.sort(spacing)
			T.expect(spacing[#spacing] - spacing[1] > 0.03, "bosses inégales")
			T.expectEqual(G.hemAt(flat, 0.5), 0.5, "net sous les doigts")
		end)

		T.it("2 ou 3 plis partent de la pointe en éventail, vers le haut, seulement quand la main tient", function()
			local f = frameAt(Veil.Revealing, 0.45)
			local folds = G.folds(f)
			T.expect(#folds >= 2 and #folds <= 3, "plis : " .. #folds)
			local low, high = math.huge, -math.huge
			for _, fold in folds do
				T.expectNear(fold.origin.X, f.pinch, 1e-6)
				T.expectNear(fold.origin.Y, G.hemAt(f, f.pinch), 1e-6)
				T.expect(math.abs(fold.angle) < 80, "vers le haut, dans le tissu")
				T.expect(fold.strength > 0.5 and fold.length > 0.15)
				low, high = math.min(low, fold.angle), math.max(high, fold.angle)
			end
			T.expect(high - low >= 60, "en éventail")
			T.expectEqual(#G.folds(G.frame(Veil.Veiled, 0)), 0, "aucun pli au repos")
			T.expectEqual(#G.folds(frameAt(Veil.Revealing, G.REVEAL.gone)), 0, "aucun pli une fois lancée")
		end)

		T.it(
			"les plis restent dans le tissu (au-dessus de l'ourlet), pointe en haut comme en bas, 16:9 et 4:3",
			function()
				for _, case in { { Veil.Revealing, 0.45 }, { Veil.Veiling, 1 } } do
					local f = frameAt(case[1], case[2])
					for _, aspect in { 9 / 16, 3 / 4 } do
						for _, fold in G.folds(f) do
							local a = math.rad(fold.angle)
							-- le long du pli, jusqu'à la moitié de sa longueur (au-delà, il est loin de l'ourlet)
							for i = 1, 20 do
								local s = fold.length * 0.5 * i / 20
								local x = fold.origin.X + s * math.sin(a) * aspect
								local y = fold.origin.Y - s * math.cos(a)
								T.expect(
									y <= G.hemAt(f, x) + 1e-6,
									string.format(
										"%s : pli de %d° sous l'ourlet (aspect %.2f)",
										case[1],
										fold.angle,
										aspect
									)
								)
							end
						end
					end
				end
			end
		)

		T.it("visible dès que la pointe entre, même entre deux échantillons", function()
			local f = { hem = 0.004, pinch = 0.5 + 0.5 / 64, sag = -0.17, hold = 1, settle = 0, ripple = 0 }
			T.expect(G.visible(f), "pointe à l'écran")
		end)

		T.it("colonnes : couvrent la largeur, plus serrées sous les doigts", function()
			local f = frameAt(Veil.Revealing, 0.45)
			local b = G.columns(f, 80)
			T.expectEqual(#b, 81)
			T.expectEqual(b[1], 0)
			T.expectEqual(b[81], 1)
			local nearest, widest = math.huge, 0
			for i = 1, 80 do
				local width = b[i + 1] - b[i]
				T.expect(width > 0, "colonne vide")
				widest = math.max(widest, width)
				if b[i] <= f.pinch and b[i + 1] >= f.pinch then
					nearest = width
				end
			end
			T.expect(nearest < 0.4 * widest, string.format("sous les doigts %.4f, au plus large %.4f", nearest, widest))
			local even = G.columns(G.frame(Veil.Veiled, 0), 4)
			T.expectNear(even[2], 0.25, 1e-4, "régulières au repos")
		end)
	end)

	T.describe("DeathGauze : sans main posée", function()
		T.it("révélation et voile se jouent quand même, prise au milieu", function()
			local mid = G.frame(Veil.Revealing, 0.5)
			T.expect(mid.hem < G.REST_HEM and mid.hem > G.GONE_HEM)
			T.expectEqual(mid.pinch, G.DEFAULT_PINCH)
			T.expect(not G.visible(G.frame(Veil.Revealing, 1)))
			T.expectEqual(G.frame(Veil.Veiling, 2).hem, G.REST_HEM)
		end)
	end)
end
