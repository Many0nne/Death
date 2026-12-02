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

		T.it("révélée : plus rien à l'écran", function()
			local f = G.frame(Veil.Revealed, 0)
			T.expect(not G.visible(f), "cachée")
			T.expectEqual(covered(f), 0)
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
