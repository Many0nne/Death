-- BotBrain (#66) : choix d'objectif des bots qui jouent (mortel, Mort), machine à états d'une action, lampe.
return function(T, Loader)
	local loader = Loader.new()
	local BotBrain = loader:require("src/shared/BotBrain")
	local GameConfig = loader:require("src/shared/GameConfig")
	local Match = loader:require("src/shared/Match")
	local Traps = loader:require("src/shared/Traps")
	local Goal = BotBrain.Goal
	local S = Match.MortalState

	local ORIGIN = Vector3.new(0, 3, 0)

	-- Cette méthode permet de construire la vue d'un mortel vivant lorsqu'un test change un seul élément.
	local function mortalView(fields)
		local view = {
			state = S.Alive,
			position = ORIGIN,
			keys = {},
			car = { position = Vector3.new(50, 0, 0), available = false },
			exit = { position = Vector3.new(80, 0, 0), open = false },
			wander = Vector3.new(0, 0, 30),
		}
		for key, value in fields or {} do
			view[key] = value
		end
		return view
	end

	T.describe("BotBrain.mortalGoal", function()
		T.it("va à la clé la plus proche, maintient la durée de ramassage", function()
			local goal = BotBrain.mortalGoal(mortalView({
				keys = {
					{ id = "Loin", position = Vector3.new(40, 0, 0) },
					{ id = "Pres", position = Vector3.new(5, 0, 0) },
				},
			}))
			T.expectEqual(goal.kind, Goal.Key)
			T.expectEqual(goal.id, "Pres")
			T.expectEqual(goal.hold, GameConfig.KEY_PICKUP_DURATION)
		end)
		T.it("ne voit pas une clé trop loin ou à un autre étage : il fouille", function()
			local far = { { id = "Loin", position = Vector3.new(BotBrain.KEY_SIGHT + 5, 3, 0) } }
			T.expectEqual(BotBrain.mortalGoal(mortalView({ keys = far })).kind, Goal.Wander)
			local upstairs = { { id = "Haut", position = Vector3.new(2, 3 + Traps.LEVEL_HEIGHT + 4, 0) } }
			T.expectEqual(BotBrain.mortalGoal(mortalView({ keys = upstairs })).kind, Goal.Wander)
		end)
		T.it("chaque objectif s'approche à portée d'action (voiture : carrosserie, sortie : dessus)", function()
			local car = { position = Vector3.new(50, 0, 0), available = true }
			local exit = { position = Vector3.new(80, 0, 0), open = true }
			local keys = { { id = "K", position = Vector3.new(5, 0, 0) } }
			for _, view in { mortalView({ car = car }), mortalView({ exit = exit }), mortalView({ keys = keys }) } do
				local goal = BotBrain.mortalGoal(view)
				for _, radius in goal.approach or BotBrain.APPROACH_RADII do
					T.expect(radius < goal.reach, goal.kind .. " : rayon d'approche hors de portée")
				end
			end
			T.expectEqual(BotBrain.mortalGoal(mortalView({ car = car })).approach, BotBrain.CAR_APPROACH)
		end)
		T.it("voiture démarrable avant les clés, sortie ouverte avant tout", function()
			local keys = { { id = "K", position = Vector3.new(5, 0, 0) } }
			local car = { position = Vector3.new(50, 0, 0), available = true }
			T.expectEqual(BotBrain.mortalGoal(mortalView({ keys = keys, car = car })).kind, Goal.Car)
			local exit = { position = Vector3.new(80, 0, 0), open = true }
			T.expectEqual(BotBrain.mortalGoal(mortalView({ keys = keys, car = car, exit = exit })).kind, Goal.Exit)
		end)
		T.it("erre sans objectif, ne fait rien hors de l'état vivant", function()
			T.expectEqual(BotBrain.mortalGoal(mortalView()).kind, Goal.Wander)
			for _, state in { S.Agony, S.Dead, S.Saved } do
				T.expectEqual(BotBrain.mortalGoal(mortalView({ state = state })), nil)
			end
		end)
	end)

	T.describe("BotBrain.deathGoal", function()
		local trapA =
			{ id = "A", state = Traps.State.Idle, position = Vector3.new(5, 0, 0), preparable = true, nextStep = 2.5 }
		local trapB = {
			id = "B",
			state = Traps.State.Preparing,
			position = Vector3.new(30, 0, 0),
			preparable = true,
			nextStep = 5,
		}
		local lit =
			{ id = "C", state = Traps.State.Idle, position = Vector3.new(1, 0, 0), preparable = false, nextStep = 2.5 }

		T.it("souffle d'abord, puis fauche, puis finit un piège commencé avant d'en commencer un", function()
			local base = { position = ORIGIN, traps = { trapA, trapB }, wander = Vector3.new(0, 0, 30) }
			T.expectEqual(BotBrain.deathGoal(base).id, "B")
			T.expectEqual(BotBrain.deathGoal(base).hold, 5)
			base.agonizing = { { id = 7, position = Vector3.new(60, 0, 0) } }
			local reap = BotBrain.deathGoal(base)
			T.expectEqual(reap.kind, Goal.Reap)
			T.expectEqual(reap.id, 7)
			T.expectEqual(reap.hold, GameConfig.REAP_DURATION)
			base.blowable = { { id = "Z", position = Vector3.new(40, 0, 0) } }
			local blow = BotBrain.deathGoal(base)
			T.expectEqual(blow.kind, Goal.Blow)
			T.expectEqual(blow.id, "Z")
			-- à portée de souffle seulement, comme l'invite de la Mort
			T.expect(blow.reach < Traps.BREATH_DISTANCE, "portée de souffle du bot sous celle de l'invite")
			T.expectEqual(BotBrain.advance(BotBrain.newMemory(), blow, ORIGIN, 0), "move")
		end)
		T.it("ignore un piège qu'elle ne peut pas préparer (lumière, limite, armé)", function()
			local goal = BotBrain.deathGoal({ position = ORIGIN, traps = { lit, trapA } })
			T.expectEqual(goal.id, "A")
			local none = BotBrain.deathGoal({ position = ORIGIN, traps = { lit }, wander = Vector3.new(0, 0, 9) })
			T.expectEqual(none.kind, Goal.Wander)
			T.expectEqual(BotBrain.deathGoal({ position = ORIGIN, traps = { lit } }), nil)
		end)
	end)

	T.describe("BotBrain : voile de la Mort bot (#142)", function()
		local reap = { kind = Goal.Reap, id = 7, position = Vector3.new(10, 0, 0), reach = 5, hold = 4 }
		local blow = { kind = Goal.Blow, id = "B", position = Vector3.new(2, 0, 0), reach = 18, hold = 0 }

		T.it("se révèle en approchant d'un agonisant, reste voilée pour le reste", function()
			T.expectEqual(BotBrain.wantedVeil(reap, ORIGIN), "Revealed")
			T.expectEqual(BotBrain.wantedVeil(reap, Vector3.new(-30, 3, 0)), "Veiled", "trop loin : voilée, rapide")
			T.expectEqual(BotBrain.wantedVeil(blow, ORIGIN), "Veiled")
			T.expectEqual(BotBrain.wantedVeil(nil, ORIGIN), "Veiled")
		end)

		T.it("déjà révélée, finit de faucher avant de souffler", function()
			local view = {
				position = ORIGIN,
				blowable = { { id = "B", position = Vector3.new(2, 0, 0) } },
				agonizing = { { id = 7, position = Vector3.new(6, 0, 0) } },
			}
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Blow, "voilée : le souffle d'abord")
			view.veil = "Revealed"
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Reap)
			view.veil = "Revealing"
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Reap)
			view.veil = "Raised"
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Reap, "faux dressée : elle attend de pouvoir faucher")
			-- agonisant hors de REVEAL_RANGE : elle se voilerait en chemin (wantedVeil), le souffle passe d'abord
			view.agonizing = { { id = 7, position = Vector3.new(40, 0, 0) } }
			view.veil = "Revealed"
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Blow)
		end)

		T.it("ne bascule que depuis un état stable", function()
			T.expect(BotBrain.shouldToggleVeil("Veiled", "Revealed"))
			T.expect(BotBrain.shouldToggleVeil("Revealed", "Veiled"))
			T.expect(not BotBrain.shouldToggleVeil("Revealing", "Veiled"), "transition en cours")
			T.expect(not BotBrain.shouldToggleVeil("Raised", "Veiled"), "faux dressée : pas de voile")
			T.expect(not BotBrain.shouldToggleVeil("Veiling", "Revealed"))
			T.expect(not BotBrain.shouldToggleVeil("Veiled", "Veiled"))
		end)

		T.it("fauche révélée, souffle voilée", function()
			T.expect(BotBrain.veilAllows(reap, "Revealed"))
			T.expect(not BotBrain.veilAllows(reap, "Revealing"), "pas pendant la révélation")
			T.expect(not BotBrain.veilAllows(reap, "Raised"), "pas pendant la faux dressée")
			T.expect(not BotBrain.veilAllows(reap, "Veiled"))
			T.expect(BotBrain.veilAllows(blow, "Veiled"))
			T.expect(not BotBrain.veilAllows(blow, "Revealed"))
			T.expect(BotBrain.veilAllows({ kind = Goal.Wander, reach = 4, hold = 0 }, "Veiling"))
		end)
	end)

	T.describe("BotBrain : coup de faux (#144)", function()
		local Scythe = loader:require("src/shared/Scythe")
		local mortal = { id = 5, position = Vector3.new(12, 3, 0) }

		T.it("chasse un mortel vivant proche, après le fauchage et avant les pièges", function()
			local trap =
				{ id = "A", state = Traps.State.Idle, position = Vector3.new(5, 0, 0), preparable = true, nextStep = 2 }
			local view = { position = ORIGIN, targets = { mortal }, traps = { trap } }
			local goal = BotBrain.deathGoal(view)
			T.expectEqual(goal.kind, Goal.Strike)
			T.expectEqual(goal.id, 5)
			T.expectEqual(goal.hold, 0)
			T.expect(goal.reach < Scythe.RANGE, "frappe sous la portée de la faux")
			view.agonizing = { { id = 7, position = Vector3.new(50, 3, 0) } }
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Reap, "un agonisant à faucher d'abord")
			view.agonizing = nil
			view.targets = { { id = 6, position = Vector3.new(BotBrain.HUNT_RANGE + 5, 3, 0) } }
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Prepare, "trop loin : les pièges")
			view.targets = { { id = 6, position = Vector3.new(5, 3 + Traps.LEVEL_HEIGHT + 4, 0) } }
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Prepare, "autre étage : les pièges")
		end)

		T.it("se révèle en approchant de sa cible, frappe révélée seulement", function()
			local goal = BotBrain.deathGoal({ position = ORIGIN, targets = { mortal } })
			T.expectEqual(BotBrain.wantedVeil(goal, ORIGIN), "Revealed")
			T.expectEqual(BotBrain.wantedVeil(goal, Vector3.new(-20, 3, 0)), "Veiled", "loin : voilée, rapide")
			-- déjà révélée en chasse : elle le reste tant que la cible est à portée de chasse
			T.expectEqual(BotBrain.wantedVeil(goal, Vector3.new(-10, 3, 0), "Revealed"), "Revealed")
			T.expectEqual(
				BotBrain.wantedVeil(goal, Vector3.new(12 - BotBrain.HUNT_RANGE - 5, 3, 0), "Revealed"),
				"Veiled",
				"cible hors de chasse : elle se voile"
			)
			local reap = { kind = Goal.Reap, id = 7, position = mortal.position, reach = 5, hold = 4 }
			T.expectEqual(
				BotBrain.wantedVeil(reap, Vector3.new(-10, 3, 0), "Revealed"),
				"Veiled",
				"fauchage : inchangé"
			)
			T.expect(BotBrain.veilAllows(goal, "Revealed"))
			T.expect(not BotBrain.veilAllows(goal, "Raised"), "pas pendant la faux dressée")
			T.expect(not BotBrain.veilAllows(goal, "Veiled"))
		end)

		T.it("déjà révélée près de sa cible, frappe avant de souffler", function()
			local view = {
				position = ORIGIN,
				veil = "Revealed",
				targets = { { id = 5, position = Vector3.new(6, 3, 0) } },
				blowable = { { id = "B", position = Vector3.new(2, 0, 0) } },
			}
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Strike)
			view.veil = "Veiled"
			T.expectEqual(BotBrain.deathGoal(view).kind, Goal.Blow)
		end)

		T.it("un mortel marqué fuit la Mort révélée proche, vers le point le plus loin d'elle", function()
			local spots = { Vector3.new(-40, 0, 0), Vector3.new(15, 0, 0), Vector3.new(0, 0, 25) }
			local death = { position = Vector3.new(10, 3, 0), shown = true }
			local goal = BotBrain.mortalGoal(mortalView({ marked = true, death = death, spots = spots }))
			T.expectEqual(goal.kind, Goal.Flee)
			T.expectEqual(goal.position, spots[1])
			T.expectEqual(
				BotBrain.mortalGoal(mortalView({ marked = false, death = death, spots = spots })).kind,
				Goal.Wander,
				"pas marqué : il ne fuit pas"
			)
			local veiled = { position = death.position, shown = false }
			T.expectEqual(
				BotBrain.mortalGoal(mortalView({ marked = true, death = veiled, spots = spots })).kind,
				Goal.Wander,
				"voilée : il ne la voit pas"
			)
			local far = { position = Vector3.new(BotBrain.FLEE_RANGE + 10, 3, 0), shown = true }
			T.expectEqual(
				BotBrain.mortalGoal(mortalView({ marked = true, death = far, spots = spots })).kind,
				Goal.Wander,
				"loin : il ne fuit pas"
			)
		end)
	end)

	T.describe("BotBrain.advance", function()
		local goal = { kind = Goal.Key, id = "K", position = Vector3.new(10, 0, 0), reach = 4, hold = 1 }

		T.it("marche hors de portée, tient le maintien, puis agit", function()
			local memory = BotBrain.newMemory()
			T.expectEqual(BotBrain.advance(memory, goal, ORIGIN, 0), "move")
			local near = Vector3.new(7, 3, 0)
			T.expectEqual(BotBrain.advance(memory, goal, near, 1), "hold")
			T.expectEqual(BotBrain.advance(memory, goal, near, 1.5), "hold")
			T.expectEqual(BotBrain.advance(memory, goal, near, 2), "act")
			-- le maintien repart pour l'action suivante
			T.expectEqual(BotBrain.advance(memory, goal, near, 2.1), "hold")
		end)
		T.it("sortir de portée ou changer d'objectif remet le maintien à zéro", function()
			local memory = BotBrain.newMemory()
			local near = Vector3.new(7, 3, 0)
			BotBrain.advance(memory, goal, near, 0)
			BotBrain.advance(memory, goal, ORIGIN, 0.9)
			T.expectEqual(BotBrain.advance(memory, goal, near, 1), "hold")
			T.expectEqual(BotBrain.advance(memory, goal, near, 1.9), "hold")
			local other = table.clone(goal)
			other.id = "K2"
			T.expectEqual(BotBrain.advance(memory, other, near, 2.5), "hold")
			T.expectEqual(BotBrain.advance(memory, other, near, 3.5), "act")
		end)
		T.it(
			"portée horizontale, sur le même niveau seulement ; sans position ni maintien : agit tout de suite",
			function()
				local high = { kind = Goal.Prepare, id = "L", position = Vector3.new(0, 10, 0), reach = 5, hold = 0 }
				T.expectEqual(BotBrain.advance(BotBrain.newMemory(), high, ORIGIN, 0), "act")
				local upstairs =
					{ kind = Goal.Prepare, id = "L", position = Vector3.new(0, 30, 0), reach = 5, hold = 0 }
				T.expectEqual(BotBrain.advance(BotBrain.newMemory(), upstairs, ORIGIN, 0), "move")
				local blow = { kind = Goal.Blow, id = "Z", position = Vector3.new(20, 0, 0), reach = 24, hold = 0 }
				T.expectEqual(BotBrain.advance(BotBrain.newMemory(), blow, ORIGIN, 0), "act")
				T.expectEqual(BotBrain.advance(BotBrain.newMemory(), nil, ORIGIN, 0), "idle")
			end
		)
	end)

	T.describe("BotBrain pièges et approche", function()
		T.it("la Mort choisit le piège libre le plus proche d'un mortel, d'elle sans mortel", function()
			local nearDeath = { id = "Cave", position = Vector3.new(2, 0, 0) }
			local nearMortal = { id = "Salon", position = Vector3.new(60, 0, 0) }
			local traps = { nearDeath, nearMortal }
			T.expectEqual(BotBrain.closestToMortals(traps, { Vector3.new(58, 3, 0) }, ORIGIN), nearMortal)
			T.expectEqual(BotBrain.closestToMortals(traps, {}, ORIGIN), nearDeath)
			T.expectEqual(BotBrain.closestToMortals({}, { ORIGIN }, ORIGIN), nil)
		end)
		T.it("points d'approche : la cible, puis 8 points par rayon, à portée d'action", function()
			local target = Vector3.new(10, 3, 10)
			local points = BotBrain.approachPoints(target)
			T.expectEqual(#points, 1 + 8 * #BotBrain.APPROACH_RADII)
			T.expectEqual(points[1], target)
			for k = 2, #points do
				local distance = BotBrain.flatDistance(points[k], target)
				T.expect(distance <= BotBrain.KEY_REACH, "point d'approche hors de portée d'une clé")
				T.expectNear(points[k].Y, target.Y)
			end
		end)
	end)

	T.describe("BotBrain lampe et errance", function()
		T.it("allume dans le noir, éteint à la lumière, sans clignoter", function()
			local memory = BotBrain.newMemory()
			local dark = { alive = true, lit = false, on = false, battery = 1 }
			T.expect(BotBrain.shouldToggleLight(memory, dark, 0), "allumer dans le noir")
			local litOn = { alive = true, lit = true, on = true, battery = 1 }
			T.expect(not BotBrain.shouldToggleLight(memory, litOn, 1), "pas deux bascules en moins de 2 s")
			T.expect(BotBrain.shouldToggleLight(memory, litOn, 2.5), "éteindre à la lumière")
			local empty = { alive = true, lit = false, on = false, battery = 0 }
			T.expect(not BotBrain.shouldToggleLight(memory, empty, 10), "batterie vide : rester éteinte")
		end)
		T.it("erre vers une autre pièce que la sienne", function()
			local spots = { Vector3.new(1, 0, 0), Vector3.new(2, 0, 0), Vector3.new(3, 0, 0) }
			for n = 1, 3 do
				local spot = BotBrain.pickWander(spots, spots[2], function()
					return n == 3 and 2 or 1
				end)
				T.expect(spot ~= spots[2], "même pièce tirée")
			end
			T.expectEqual(
				BotBrain.pickWander({ spots[1] }, spots[1], function()
					return 1
				end),
				spots[1]
			)
			T.expectEqual(
				BotBrain.pickWander({}, nil, function()
					return 1
				end),
				nil
			)
		end)
	end)
end
