-- DeathRules : rôle effectif pour la lumière, voilée / révélée (#142), droit de préparer un piège.
return function(T, Loader)
	local loader = Loader.new()
	local DeathRules = loader:require("src/shared/DeathRules")
	local Illumination = loader:require("src/shared/Illumination")
	local Role = DeathRules.Role

	T.describe("DeathRules.lightRole", function()
		-- Cette méthode permet de construire un contexte de rôle avec des valeurs par défaut lorsque chaque cas ne
		-- précise que ce qui change.
		local function ctx(fields)
			local c = { running = false, matchRole = nil, alive = false, isStudio = false, debugDeath = false }
			for k, v in fields do
				c[k] = v
			end
			return c
		end

		T.it("en manche : la Mort tirée, les mortels vivants", function()
			T.expectEqual(DeathRules.lightRole(ctx({ running = true, matchRole = "Death" })), Role.Death)
			T.expectEqual(
				DeathRules.lightRole(ctx({ running = true, matchRole = "Mortal", alive = true })),
				Role.Mortal
			)
		end)

		T.it("en manche : un mortel à terre, mort ou sauvé n'agit plus, un spectateur non plus", function()
			T.expectEqual(DeathRules.lightRole(ctx({ running = true, matchRole = "Mortal", alive = false })), nil)
			T.expectEqual(DeathRules.lightRole(ctx({ running = true })), nil)
		end)

		T.it("en manche, DebugDeath ne change rien", function()
			local c = ctx({ running = true, matchRole = "Mortal", alive = true, isStudio = true, debugDeath = true })
			T.expectEqual(DeathRules.lightRole(c), Role.Mortal)
		end)

		T.it("hors manche en Studio : bac à sable (DebugDeath = Mort, les autres mortels)", function()
			T.expectEqual(DeathRules.lightRole(ctx({ isStudio = true, debugDeath = true })), Role.Death)
			T.expectEqual(DeathRules.lightRole(ctx({ isStudio = true })), Role.Mortal)
		end)

		T.it("hors manche en jeu publié : personne", function()
			T.expectEqual(DeathRules.lightRole(ctx({ debugDeath = true })), nil)
			T.expectEqual(DeathRules.lightRole(ctx({})), nil)
		end)
	end)

	T.describe("DeathRules : voilée / révélée (#142)", function()
		local Veil = DeathRules.Veil

		T.it("commence voilée, prête à se révéler", function()
			local v = DeathRules.newVeil(10)
			T.expectEqual(v.state, Veil.Veiled)
			T.expectEqual(DeathRules.veilProgress(v, 10), 1)
		end)

		T.it(
			"vitesses : voilée plus rapide que révélée, révélée plus rapide qu'un mortel, au pas en se révélant",
			function()
				T.expectEqual(DeathRules.speedOf(Veil.Veiled), 22)
				T.expectEqual(DeathRules.speedOf(Veil.Revealed), 18.5)
				T.expect(DeathRules.speedOf(Veil.Revealed) > DeathRules.MORTAL_SPEED)
				T.expect(DeathRules.speedOf(Veil.Revealing) < DeathRules.MORTAL_SPEED / 2, "au pas")
				T.expectEqual(
					DeathRules.speedOf(Veil.Raised),
					DeathRules.speedOf(Veil.Revealing),
					"faux dressée : au pas"
				)
				T.expectEqual(DeathRules.speedOf(Veil.Veiling), 0, "immobile en se voilant")
			end
		)

		T.it(
			"se révèle en REVEAL_TIME, puis faux dressée RAISE_TIME : premier coup possible au bout de 2 s",
			function()
				T.expectNear(DeathRules.REVEAL_TIME + DeathRules.RAISE_TIME, 2, 1e-9)
				local v = DeathRules.newVeil(0)
				T.expectEqual(DeathRules.toggleVeil(v, 1), true)
				T.expectEqual(v.state, Veil.Revealing)
				T.expectEqual(DeathRules.canStrike(v.state), false)
				T.expectEqual(DeathRules.isShown(v.state), false, "en fondu pendant la révélation")
				T.expectEqual(DeathRules.stepVeil(v, 1 + DeathRules.REVEAL_TIME - 0.01), false)
				T.expectNear(DeathRules.veilProgress(v, 1 + DeathRules.REVEAL_TIME / 2), 0.5, 1e-9)
				T.expectEqual(DeathRules.stepVeil(v, 1 + DeathRules.REVEAL_TIME), true)
				T.expectEqual(v.state, Veil.Raised)
				T.expectEqual(DeathRules.isShown(v.state), true, "faux dressée : pleinement visible")
				T.expectEqual(DeathRules.canStrike(v.state), false, "faux dressée : pas encore de coup")
				T.expectEqual(DeathRules.canBlow(v.state), false)
				local ok, err = DeathRules.toggleVeil(v, 1 + DeathRules.REVEAL_TIME + 0.1)
				T.expectEqual(ok, false, "pas de voile pendant la faux dressée")
				T.expectEqual(err, "transition en cours")
				local ready = 1 + DeathRules.REVEAL_TIME + DeathRules.RAISE_TIME
				T.expectEqual(DeathRules.stepVeil(v, ready - 0.01), false)
				T.expectEqual(DeathRules.stepVeil(v, ready + 1e-9), true)
				T.expectEqual(v.state, Veil.Revealed)
				T.expectNear(v.since, 3, 1e-9)
				T.expectEqual(DeathRules.canStrike(v.state), true)
			end
		)

		T.it("une frame très en retard enchaîne révélation et faux dressée d'un coup", function()
			local v = DeathRules.newVeil(0)
			DeathRules.toggleVeil(v, 0)
			T.expectEqual(DeathRules.stepVeil(v, 2.5), true)
			T.expectEqual(v.state, Veil.Revealed)
			T.expectNear(v.since, 2, 1e-9)
		end)

		T.it("se voile en VEIL_TIME, puis recharge avant la révélation suivante", function()
			local v = DeathRules.newVeil(0)
			DeathRules.toggleVeil(v, 0)
			DeathRules.stepVeil(v, DeathRules.REVEAL_TIME + DeathRules.RAISE_TIME)
			T.expectEqual(DeathRules.toggleVeil(v, 5), true)
			T.expectEqual(v.state, Veil.Veiling)
			local done = 5 + DeathRules.VEIL_TIME
			T.expectEqual(DeathRules.stepVeil(v, done - 0.01), false)
			T.expectEqual(DeathRules.stepVeil(v, done), true)
			T.expectEqual(v.state, Veil.Veiled)
			local ok, err = DeathRules.toggleVeil(v, done + DeathRules.REVEAL_COOLDOWN - 0.1)
			T.expectEqual(ok, false)
			T.expect(err ~= nil and string.find(err, "révélation possible") ~= nil, tostring(err))
			T.expectEqual(DeathRules.toggleVeil(v, done + DeathRules.REVEAL_COOLDOWN), true)
		end)

		T.it(
			"une frame en retard ne décale pas l'état suivant (l'état commence à la fin exacte de la transition)",
			function()
				local v = DeathRules.newVeil(0)
				DeathRules.toggleVeil(v, 0)
				DeathRules.stepVeil(v, DeathRules.REVEAL_TIME + 0.3)
				T.expectNear(v.since, DeathRules.REVEAL_TIME, 1e-9)
			end
		)

		T.it("refuse la bascule pendant une transition ou immobilisée par une lutte", function()
			local v = DeathRules.newVeil(0)
			T.expectEqual(DeathRules.toggleVeil(v, 0, true), false)
			DeathRules.toggleVeil(v, 0)
			local ok, err = DeathRules.toggleVeil(v, 0.5)
			T.expectEqual(ok, false)
			T.expectEqual(err, "transition en cours")
		end)

		T.it("souffle voilée seulement, fauche révélée seulement", function()
			T.expectEqual(DeathRules.canBlow(Veil.Veiled), true)
			for _, state in { Veil.Revealing, Veil.Raised, Veil.Revealed, Veil.Veiling } do
				T.expectEqual(DeathRules.canBlow(state), false, state)
			end
			T.expectEqual(DeathRules.canStrike(Veil.Revealed), true)
			for _, state in { Veil.Veiled, Veil.Revealing, Veil.Raised, Veil.Veiling } do
				T.expectEqual(DeathRules.canStrike(state), false, state)
			end
		end)

		T.it("âge publié : depuis l'instant de début, ou la part figée de la durée (debug)", function()
			T.expectEqual(DeathRules.veilAge(Veil.Revealing, 10, nil, 10.5), 0.5)
			T.expectEqual(DeathRules.veilAge(Veil.Revealing, 10, nil, 9), 0, "horloge en retard : jamais négatif")
			T.expectNear(DeathRules.veilAge(Veil.Veiling, 10, 0.5, 99), DeathRules.VEIL_TIME / 2, 1e-9)
			T.expectEqual(DeathRules.veilAge(Veil.Veiled, nil, nil, 5), 0)
		end)

		T.it("debug : impose un état stable, ou fige une transition à une avancée", function()
			local v = DeathRules.newVeil(0)
			T.expectEqual(DeathRules.forceVeil(v, "Revealed", 3), true)
			T.expectEqual(v.state, Veil.Revealed)
			T.expectEqual(DeathRules.forceVeil(v, "Revealing:0.25", 4), true)
			T.expectEqual(DeathRules.veilProgress(v, 100), 0.25, "figée")
			T.expectEqual(DeathRules.stepVeil(v, 100), false, "une transition figée ne finit pas")
			T.expectEqual(DeathRules.forceVeil(v, "Raised:0.5", 5), true)
			T.expectNear(DeathRules.veilAge(v.state, v.since, v.hold, 50), DeathRules.RAISE_TIME / 2, 1e-9)
			T.expectEqual(DeathRules.forceVeil(v, "Veiling", 10), true)
			T.expectEqual(v.hold, nil)
			T.expectEqual(DeathRules.stepVeil(v, 10 + DeathRules.VEIL_TIME), true)
			T.expectEqual(DeathRules.forceVeil(v, "Nope", 0), false)
			T.expectEqual(DeathRules.forceVeil(v, 3, 0), false)
		end)
	end)

	T.describe("DeathRules.canPrepare", function()
		local m = Illumination.new({
			{ id = "A", wingId = "W", min = Vector3.new(0, 0, 0), max = Vector3.new(30, 10, 10) },
		}, {
			{ id = "L", roomId = "A", wingId = "W", position = Vector3.new(5, 9, 5), reach = 10 },
		})

		T.it("refuse la préparation dans la lumière, l'accepte dans l'ombre", function()
			T.expectEqual(DeathRules.canPrepare(m, Vector3.new(5, 1, 5)), false)
			T.expectEqual(DeathRules.canPrepare(m, Vector3.new(28, 1, 5)), true)
		end)

		T.it("l'accepte sous une lampe éteinte", function()
			m:setWingPowered("W", false)
			T.expectEqual(DeathRules.canPrepare(m, Vector3.new(5, 1, 5)), true)
		end)

		T.it("l'accepte sous une lampe cassée (lustre tombé), jusqu'à la remise à zéro", function()
			m:setWingPowered("W", true)
			T.expectEqual(m:breakLamp("L"), true)
			T.expectEqual(m:breakLamp("L"), false, "déjà cassée")
			T.expectEqual(DeathRules.canPrepare(m, Vector3.new(5, 1, 5)), true)
			m:reset()
			T.expectEqual(DeathRules.canPrepare(m, Vector3.new(5, 1, 5)), false)
		end)
	end)

	T.describe("DeathRules.isHoldValid", function()
		T.it("accepte un maintien tenu jusqu'au bout, latence près", function()
			T.expectEqual(DeathRules.isHoldValid(2, 2), true)
			T.expectEqual(DeathRules.isHoldValid(2 - DeathRules.HOLD_TOLERANCE, 2), true)
			T.expectEqual(DeathRules.isHoldValid(nil, 0), true, "invite sans maintien")
		end)

		T.it("refuse un maintien trop court, inconnu ou périmé", function()
			T.expectEqual(DeathRules.isHoldValid(1, 2), false)
			T.expectEqual(DeathRules.isHoldValid(nil, 2), false)
			T.expectEqual(DeathRules.isHoldValid(2 + DeathRules.HOLD_STALE + 0.1, 2), false)
		end)
	end)

	T.describe("DeathRules.bodyChange", function()
		local Change = DeathRules.BodyChange

		T.it("revêt le corps de la Mort quand le joueur devient la Mort, une seule fois", function()
			T.expectEqual(DeathRules.bodyChange(Role.Death, false), Change.Dress)
			T.expectEqual(DeathRules.bodyChange(Role.Death, true), nil, "déjà revêtu")
		end)

		T.it("rend l'avatar quand le joueur n'est plus la Mort (fin de manche, mortel, spectateur)", function()
			T.expectEqual(DeathRules.bodyChange(nil, true), Change.Undress)
			T.expectEqual(DeathRules.bodyChange(Role.Mortal, true), Change.Undress)
		end)

		T.it("ne touche pas à l'avatar d'un mortel ou d'un joueur hors manche", function()
			T.expectEqual(DeathRules.bodyChange(Role.Mortal, false), nil)
			T.expectEqual(DeathRules.bodyChange(nil, false), nil)
		end)
	end)
end
