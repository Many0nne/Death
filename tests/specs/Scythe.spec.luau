-- Scythe : la faux en deux coups (#144) : touché (portée, cône, étage), phases du coup (armé, récupération, essuie),
-- issue d'un coup reçu, relève intacte ; MarkLook : écran du mortel frappé.
return function(T, Loader)
	local loader = Loader.new()
	local Scythe = loader:require("src/shared/Scythe")
	local MarkLook = loader:require("src/shared/MarkLook")
	local DeathRules = loader:require("src/shared/DeathRules")
	local Veil = DeathRules.Veil
	local Phase = Scythe.Phase

	-- La Mort regarde vers -Z depuis l'origine
	local ORIGIN = Vector3.new(0, 3.65, 0)
	local LOOK = Vector3.new(0, 0, -1)

	-- Cette méthode permet de placer un mortel (racine) à `forward` studs devant la Mort et `side` studs de côté
	-- lorsqu'un cas de touché est construit.
	local function at(forward: number, side: number?, height: number?): Vector3
		return Vector3.new(side or 0, height or 3, -forward)
	end

	T.describe("Scythe.inCone", function()
		T.it("touche à 6 studs devant, rate à 8 (portée 7)", function()
			T.expect((Scythe.inCone(ORIGIN, LOOK, at(6))), "6 studs devant : touché")
			T.expect((Scythe.inCone(ORIGIN, LOOK, at(6.99))), "juste sous la portée : touché")
			T.expect(not (Scythe.inCone(ORIGIN, LOOK, at(8))), "8 studs : raté")
			T.expect(not (Scythe.inCone(ORIGIN, LOOK, at(7.05))), "juste au-delà : raté")
		end)

		T.it("cône étroit : raté de côté, derrière ; touché un peu de biais", function()
			T.expect(not (Scythe.inCone(ORIGIN, LOOK, at(0, 5))), "à côté (90°) : raté")
			T.expect(not (Scythe.inCone(ORIGIN, LOOK, at(5, 4.5))), "à 42° à 6,7 studs : raté")
			T.expect(not (Scythe.inCone(ORIGIN, LOOK, at(-4))), "derrière : raté")
			T.expect((Scythe.inCone(ORIGIN, LOOK, at(6, 2))), "à 18° : touché")
		end)

		T.it("de près, le gabarit de la cible élargit le cône", function()
			-- 1,5 stud devant, 1 de côté : 34° du regard, mais le corps déborde dans le cône
			T.expect((Scythe.inCone(ORIGIN, LOOK, at(1.5, 1))), "collé, un peu de côté : touché")
		end)

		T.it("pas d'un étage à l'autre", function()
			T.expect(not (Scythe.inCone(ORIGIN, LOOK, at(4, 0, 3 + 9))), "étage au-dessus : raté")
			T.expect((Scythe.inCone(ORIGIN, LOOK, at(4, 0, 1))), "marche plus bas : touché")
		end)

		T.it("la hauteur du regard ne compte pas, seule sa direction horizontale", function()
			local down = Vector3.new(0, -0.8, -0.6)
			T.expect((Scythe.inCone(ORIGIN, down, at(6))), "regard baissé : touché")
		end)

		T.it("pickTarget : le plus proche dans le cône", function()
			local far = { name = "loin", position = at(6) }
			local near = { name = "près", position = at(3, 0.5) }
			local side = { name = "côté", position = at(1, 6) }
			T.expectEqual(Scythe.pickTarget(ORIGIN, LOOK, { far, side, near }), near)
			T.expectEqual(Scythe.pickTarget(ORIGIN, LOOK, { side }), nil)
		end)
	end)

	T.describe("Scythe : phases du coup", function()
		T.it("seulement révélée, faux prête", function()
			for _, state in { Veil.Veiled, Veil.Revealing, Veil.Raised, Veil.Veiling } do
				local swing = Scythe.newSwing()
				local ok = Scythe.begin(swing, 0, state)
				T.expect(not ok, "refusé : " .. state)
				T.expectEqual(swing.phase, nil)
			end
			local swing = Scythe.newSwing()
			T.expect((Scythe.begin(swing, 10, Veil.Revealed)), "révélée : le coup part")
			T.expectEqual(swing.phase, Phase.WindUp)
			T.expectEqual(swing.at, 10)
		end)

		T.it("armé 0,4 s, puis touché : essuie 2 s (arrêtée), sans autre coup", function()
			local swing = Scythe.newSwing()
			Scythe.begin(swing, 10, Veil.Revealed)
			T.expectEqual(Scythe.step(swing, 10.39), nil)
			T.expect(not (Scythe.begin(swing, 10.2, Veil.Revealed)), "pas de second coup pendant l'armé")
			T.expectEqual(Scythe.step(swing, 10.4), "Land")
			-- une frame en retard ne rallonge pas l'essuie : comptée depuis la fin de l'armé
			Scythe.land(swing, true)
			T.expectEqual(swing.phase, Phase.Wipe)
			T.expectEqual(swing.hit, true)
			T.expectNear(Scythe.phaseEnd(swing.phase, swing.at, swing.landedAt) :: number, 12.4)
			T.expectEqual(Scythe.speedDuring(swing.phase), 0)
			T.expect(Scythe.blocksVeil(swing.phase), "pas de voile pendant l'essuie")
			T.expect(not (Scythe.begin(swing, 11, Veil.Revealed)), "pas de coup pendant l'essuie")
			T.expectEqual(Scythe.step(swing, 12.39), nil)
			T.expectEqual(Scythe.step(swing, 12.4), "Ready")
			T.expectEqual(swing.phase, nil)
			T.expect((Scythe.begin(swing, 12.5, Veil.Revealed)), "prête de nouveau")
		end)

		T.it("raté : récupération 1,5 s, elle peut marcher et se voiler", function()
			local swing = Scythe.newSwing()
			Scythe.begin(swing, 0, Veil.Revealed)
			Scythe.step(swing, 0.45)
			Scythe.land(swing, false)
			T.expectEqual(swing.phase, Phase.Recover)
			T.expectEqual(swing.hit, false)
			T.expectNear(Scythe.phaseEnd(swing.phase, swing.at, swing.landedAt) :: number, 1.9)
			T.expectEqual(Scythe.speedDuring(swing.phase), nil)
			T.expect(not Scythe.blocksVeil(swing.phase), "se voiler reste possible")
			T.expect(not (Scythe.begin(swing, 1.5, Veil.Revealed)), "pas d'autre coup pendant la récupération")
			T.expectEqual(Scythe.step(swing, 1.9), "Ready")
		end)

		T.it("annulé (dissipée pendant l'armé) : prête, sans récupération", function()
			local swing = Scythe.newSwing()
			Scythe.begin(swing, 0, Veil.Revealed)
			Scythe.cancel(swing)
			T.expectEqual(swing.phase, nil)
			T.expectEqual(swing.at, nil, "début effacé : aucun geste rejoué")
			T.expectEqual(Scythe.step(swing, 5), nil)
			T.expect(Scythe.blocksVeil(Phase.WindUp), "pas de voile pendant l'armé")
		end)
	end)

	T.describe("Scythe : coup reçu et relève", function()
		T.it("1er coup : marqué ; 2e : à terre", function()
			T.expectEqual(Scythe.outcome(false), Scythe.Outcome.Mark)
			T.expectEqual(Scythe.outcome(true), Scythe.Outcome.Down)
		end)

		T.it("la poussée dépasse la Mort révélée, le temps de fuir", function()
			T.expect(Scythe.BOOST_SPEED > DeathRules.SPEED_REVEALED, "plus vite que la Mort révélée")
			T.expectEqual(Scythe.BOOST_TIME, 2)
		end)

		T.it("relève intacte tant que personne ne bouge (au-delà de 1,5 stud)", function()
			local a, b = Vector3.new(0, 3, 0), Vector3.new(3, 3, 0)
			T.expect(Scythe.helpIntact(a, a + Vector3.new(1, 0, 0), b, b), "petit écart : tient")
			T.expect(Scythe.helpIntact(a, a + Vector3.new(0, 4, 0), b, b), "la hauteur ne compte pas")
			T.expect(not Scythe.helpIntact(a, a + Vector3.new(2, 0, 0), b, b), "celui qui relève bouge")
			T.expect(not Scythe.helpIntact(a, a, b, b + Vector3.new(0, 0, 2)), "le marqué bouge")
		end)
	end)

	T.describe("MarkLook", function()
		T.it("trébucher : la vue plonge vite puis revient droite", function()
			local p0 = MarkLook.shake("Mark", 0)
			T.expectEqual(p0, 0)
			local peak, roll, drop = MarkLook.shake("Mark", 0.15)
			T.expectNear(peak, MarkLook.SHAKE.Mark.pitch)
			T.expect(roll > 0 and drop > 0, "penche et descend")
			local s = MarkLook.SHAKE.Mark
			local endAge = s.rise + s.hold + s.back
			T.expectNear((MarkLook.shake("Mark", endAge + 0.01)), 0)
			T.expect(MarkLook.shakeDone("Mark", endAge), "fini")
			T.expect(not MarkLook.shakeDone("Mark", 0.2), "en cours")
		end)

		T.it("chuter : bien plus fort que trébucher", function()
			local mark = MarkLook.shake("Mark", 0.2)
			local down = MarkLook.shake("Down", 0.4)
			T.expect(down > 2 * mark, "la chute plonge plus")
			T.expectEqual((MarkLook.shake("Autre", 0.2)), 0)
			T.expectEqual((MarkLook.shake(nil, 0.2)), 0)
		end)

		T.it("teinte grise : monte en 0,35 s, redescend en 0,8 s", function()
			local amount = MarkLook.approachTint(0, true, 0.2)
			T.expect(amount > 0 and amount < 1, "monte")
			T.expectEqual(MarkLook.approachTint(amount, true, 1), 1)
			T.expectNear(MarkLook.approachTint(1, false, 0.4), 0.5)
			T.expectEqual(MarkLook.approachTint(0.1, false, 1), 0)
		end)
	end)
end
