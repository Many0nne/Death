-- DeathSight : vue de la Mort dans l'ombre (#69) : réservée au rôle Mort, plus claire que la nuit des mortels, lampes
-- reconnaissables, mortels en jeu repérés, brûlure à l'exposition.
return function(T, Loader)
	local loader = Loader.new()
	local Sight = loader:require("src/shared/DeathSight")
	local Night = loader:require("src/shared/NightLighting")
	local Match = loader:require("src/shared/Match")

	local S = Match.MortalState

	-- Cette méthode permet de mesurer la luminance relative (0 à 1) d'une couleur lorsque le test compare deux teintes.
	local function luminance(c: Color3): number
		return 0.2126 * c.R + 0.7152 * c.G + 0.0722 * c.B
	end

	T.describe("DeathSight.active", function()
		T.it("seul le rôle Mort voit dans l'ombre", function()
			T.expect(Sight.active("Death"))
			T.expect(not Sight.active("Mortal"))
			T.expect(not Sight.active(nil))
		end)
	end)

	T.describe("DeathSight.isPrey", function()
		T.it("montre un mortel en jeu et un agonisant", function()
			T.expect(Sight.isPrey("Mortal", S.Alive))
			T.expect(Sight.isPrey("Mortal", nil)) -- bac à sable de Studio, hors manche
			T.expect(Sight.isPrey(nil, S.Agony))
		end)

		T.it("ne montre ni la Mort, ni un mort, ni un sauvé, ni un joueur hors rôle", function()
			T.expect(not Sight.isPrey("Death", nil))
			T.expect(not Sight.isPrey(nil, S.Dead))
			T.expect(not Sight.isPrey(nil, S.Saved))
			T.expect(not Sight.isPrey(nil, nil))
		end)

		T.it("ne montre pas un faux joueur Mort hors manche (rôle Mortal, corps de la Mort)", function()
			T.expect(not Sight.isPrey("Mortal", nil, true))
			T.expect(Sight.isPrey("Mortal", nil, false))
		end)
	end)

	T.describe("DeathSight.lighting", function()
		T.it("l'ombre de la Mort est nettement plus claire que celle des mortels", function()
			local ratio = luminance(Sight.lighting.Ambient) / luminance(Night.lighting.Ambient)
			T.expect(ratio >= 1.6, string.format("rapport de lumière ambiante %.2f", ratio))
			T.expect(Sight.atmosphere.Density < Night.atmosphere.Density)
		end)

		T.it("teinte propre au rôle : ombre violette (bleu au-dessus du vert)", function()
			local a = Sight.lighting.Ambient
			T.expect(a.B > a.G and a.R > a.G)
		end)

		T.it(
			"ne règle que des propriétés que la nuit commune règle aussi (rétablies en quittant le rôle)",
			function()
				for property in Sight.lighting do
					T.expect(Night.lighting[property] ~= nil, property)
				end
				for property in Sight.atmosphere do
					T.expect(Night.atmosphere[property] ~= nil, property)
				end
			end
		)
	end)

	T.describe("DeathSight : vue voilée / normale (#142)", function()
		T.it("voilée, la teinte de la nuit de la Mort ; révélée, une vue neutre", function()
			local revealed, veiled = Sight.gradeAt(0), Sight.gradeAt(1)
			T.expectNear(veiled.Saturation, Sight.grade.veiled.Saturation)
			T.expect(veiled.TintColor == Sight.grade.veiled.TintColor)
			T.expect(revealed.TintColor == Color3.fromRGB(255, 255, 255), "vue normale : sans teinte")
			T.expectNear(revealed.Saturation, 0)
		end)

		T.it("borne la part voilée entre 0 et 1 et mélange à mi-chemin", function()
			T.expectNear(Sight.gradeAt(-1).Saturation, Sight.grade.revealed.Saturation)
			T.expectNear(Sight.gradeAt(2).Saturation, Sight.grade.veiled.Saturation)
			local half = Sight.gradeAt(0.5)
			T.expectNear(half.Saturation, (Sight.grade.revealed.Saturation + Sight.grade.veiled.Saturation) / 2)
		end)

		T.it(
			"voilée (#169) : plus rien au-delà d'une vingtaine de studs, masses floues au-delà de quelques studs",
			function()
				T.expectEqual(Sight.focus.FocusDistance, 0)
				T.expect(Sight.focus.InFocusRadius <= 5, "floue dès quelques studs")
				T.expect(Sight.focus.FarIntensity > 0.3)
				T.expectEqual(Sight.focus.NearIntensity, 0)
				local start, finish = Sight.fogRange(1)
				assert(start and finish)
				T.expect(finish >= 18 and finish <= 30, "brouillard plein vers 18 à 30 studs : " .. finish)
				T.expect(start < finish / 2, "masses sombres en deçà")
				T.expect(Sight.fog.color.R < 0.06 and Sight.fog.color.G < 0.06, "brouillard sombre")
				T.expectEqual(Sight.fogRange(0), nil, "révélée : aucun brouillard")
				T.expectEqual(Sight.fogRange(Sight.fog.threshold - 0.01), nil, "sous le seuil : l'Atmosphere épaissie")
				local _, half = Sight.fogRange(0.5)
				assert(half)
				T.expect(half > finish * 3, "s'éloigne vite en se révélant")
				local _, edge = Sight.fogRange(Sight.fog.threshold)
				assert(edge)
				T.expect(edge < 100, "au seuil, le brouillard prend déjà la place de la brume : " .. edge)
				T.expectNear(Sight.hazeAt(0), Sight.atmosphere.Density)
				T.expectNear(Sight.hazeAt(Sight.fog.threshold), Sight.fog.haze)
				T.expect(Sight.hazeAt(0.15) > Sight.hazeAt(0.05), "la brume s'épaissit jusqu'au seuil")
			end
		)

		T.it(
			"halos des lumières à travers la gaze : à toute distance, plus petits et plus pâles au loin",
			function()
				local nearSize, nearOpacity = Sight.haloLook(5, 2.4, false)
				local farSize, farOpacity = Sight.haloLook(30, 2.4, false)
				local veryFar, veryFarOpacity = Sight.haloLook(120, 2.4, false)
				T.expect(nearSize > farSize and farSize >= veryFar, "plus petit au loin")
				T.expect(nearOpacity > farOpacity and farOpacity > veryFarOpacity, "plus pâle au loin")
				T.expect(farOpacity > 0.5, "lampadaire à 30 studs bien visible : " .. farOpacity)
				T.expect(veryFarOpacity > 0.3 and veryFar >= Sight.halo.minSize * 0.7, "encore là à 120 studs")
				T.expect(nearSize <= Sight.halo.maxSize, "borné de près")
				local _, beam = Sight.haloLook(30, 2.4, true)
				T.expect(beam > farOpacity, "faisceau tourné vers elle : plus fort")
				local off, offOpacity = Sight.haloLook(10, 0, false)
				T.expectEqual(off, 0)
				T.expectEqual(offOpacity, 0, "lumière éteinte : pas de halo")
			end
		)

		T.it("silhouettes des mortels de tout près seulement (itération 4)", function()
			T.expectEqual(Sight.silhouetteAt(2), 1)
			T.expectEqual(Sight.silhouetteAt(Sight.prey.far), 0)
			T.expectEqual(Sight.silhouetteAt(20), 0)
			local mid = Sight.silhouetteAt((Sight.prey.near + Sight.prey.far) / 2)
			T.expect(mid > 0 and mid < 1)
		end)

		T.it(
			"la vue suit le geste : s'éclaircit à la capuche rabattue, se voile une fois la cape dissoute",
			function()
				T.expectEqual(Sight.veiledAmount("Veiled", 0), 1)
				T.expectEqual(Sight.veiledAmount("Revealed", 0), 0)
				T.expectEqual(Sight.veiledAmount("Raised", 0), 0, "faux dressée : vue normale")
				T.expectEqual(Sight.veiledAmount("Revealing", 0), 1, "pas de saut au début")
				T.expectEqual(Sight.veiledAmount("Revealing", 1.2), 0, "normale avant la fin")
				T.expectEqual(Sight.veiledAmount("Veiling", 0.5), 0, "nette tant que la gaze n'est pas ramenée")
				T.expectEqual(Sight.veiledAmount("Veiling", 2), 1)
			end
		)

		T.it("silhouettes des mortels voilée seulement (en attendant les cœurs, #143)", function()
			T.expect(Sight.seesPrey(1))
			T.expect(not Sight.seesPrey(0))
		end)

		T.it("teinte de l'éblouissement (#145) gardée chaude, vue voilée froide", function()
			local cold, warm = Sight.grade.veiled.TintColor, Sight.grade.dazzled.TintColor
			T.expect(cold.B > cold.R, "voilée froide")
			T.expect(warm.R > warm.B, "éblouie chaude")
		end)

		T.it("les lampes de la Mort brûlent : rouges à travers la teinte de l'ombre, plus fortes", function()
			local lamp = Sight.lamp.Color
			local tint = Sight.grade.veiled.TintColor
			T.expect(lamp.R * tint.R > 2 * lamp.B * tint.B, "lampe filtrée nettement plus rouge que bleue")
			local night = Night.lampColor
			T.expect(lamp.R / lamp.B > night.R / night.B, "plus rouge que la lampe des mortels")
			T.expect(Sight.lamp.brightnessFactor > 1)
		end)
	end)

	T.describe("DeathSight.silhouette", function()
		T.it("silhouette pâle, voilée au remplissage, nette au contour", function()
			T.expect(Sight.silhouette.FillTransparency > Sight.silhouette.OutlineTransparency)
			T.expect(luminance(Sight.silhouette.OutlineColor) > 0.8)
		end)
	end)
end
