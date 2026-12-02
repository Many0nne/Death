-- ScytheGesture (#150) : chronologie du coup de faux (armé, frappe, hitstop et essuie au touché, dépassement et
-- récupération au raté) et de la pose éblouie, partagée par le viewmodel et le corps vu des mortels. Durées calées sur
-- les règles (Shared.Scythe) ; aucun saut quand l'issue arrive en retard.
return function(T, Loader)
	local L = Loader.new()
	local G = L:require("src/shared/ScytheGesture")
	local Scythe = L:require("src/shared/Scythe")
	local P = L:require("src/shared/DeathViewmodelPose")
	local Phase = G.Phase
	local W = G.WINDUP

	-- Cette méthode permet de donner le déplacement de la pointe de la lame (espace caméra) d'une image du geste à
	-- l'autre lorsque la continuité est contrôlée : pose du viewmodel complète (prise de la main gauche comprise).
	local function tip(age: number, hit: boolean?, known: number?): Vector3
		local d = P.fk(P.pose(P.State.Swing, { t = 0, moving = 0, swingAge = age, swingHit = hit, swingKnown = known }))
		return P.VIEW * (P.scythe(d) * Vector3.new(0, 3.6, 0))
	end

	T.describe("ScytheGesture : durées calées sur les règles", function()
		T.it(
			"armé de Scythe.WINDUP, essuie jusqu'à WIPE après la frappe, récupération jusqu'à RECOVER",
			function()
				T.expectEqual(W, Scythe.WINDUP)
				T.expectNear(G.HIT_TIME, Scythe.WINDUP + Scythe.WIPE)
				T.expectNear(G.MISS_TIME, Scythe.WINDUP + Scythe.RECOVER)
				T.expectEqual(G.duration(true), G.HIT_TIME)
				T.expectEqual(G.duration(false), G.MISS_TIME)
			end
		)
		T.it("frappe rapide (0,1 à 0,15 s), hitstop de 60 à 100 ms", function()
			T.expect(G.TIMING.sweep >= 0.1 and G.TIMING.sweep <= 0.15, "frappe hors de 0,1 à 0,15 s")
			T.expect(G.TIMING.hitstop >= 0.06 and G.TIMING.hitstop <= 0.1, "hitstop hors de 60 à 100 ms")
		end)
	end)

	T.describe("ScytheGesture.swing : les temps du brief", function()
		T.it("armé à 0,2 et 0,38 s, frappe à 0,45 s, hitstop à 0,5 s, essuie à 1,2 s", function()
			T.expectEqual(G.swing(0.2).phase, Phase.WindUp)
			local armed = G.swing(0.38)
			T.expectEqual(armed.phase, Phase.WindUp)
			T.expectEqual(armed.from, "Swing0", "faux armée derrière l'épaule")
			T.expect(armed.tension > 0.9, "armé tendu")
			T.expect(armed.kick.back > 0.1 and armed.kick.yaw > 0, "la vue recule et tourne à l'armé")
			T.expectEqual(G.swing(0.45, true).phase, Phase.Strike)
			local stop = G.swing(0.5, true)
			T.expectEqual(stop.phase, Phase.HitStop)
			T.expect(stop.shake > 0, "la vue tremble au hitstop")
			local wipe = G.swing(1.2, true)
			T.expectEqual(wipe.phase, Phase.Wipe)
			T.expect(wipe.from == "WipeA" or wipe.from == "WipeB", "la main glisse le long de la lame : " .. wipe.from)
			T.expectEqual(wipe.hold, 0, "main gauche sur la lame, pas sur le manche")
		end)
		T.it("raté : dépassement à 0,6 s, récupération à 1,2 s, plus lente que l'armé", function()
			local over = G.swing(0.6, false)
			T.expectEqual(over.phase, Phase.Follow)
			T.expectEqual(over.to, "SwingOver")
			T.expect(over.kick.yaw < G.KICK.low.yaw, "la vue suit la lame vers la gauche")
			local back = G.swing(1.2, false)
			T.expectEqual(back.phase, Phase.Recover)
			local T_ = G.TIMING
			local recover = Scythe.RECOVER - (T_.sweep + T_.over + T_.overHold)
			T.expect(recover > 2 * W, string.format("remise en garde de %.2f s, pas plus lente que l'armé", recover))
		end)
		T.it("finit à la garde, sans écart de la vue ni torsion", function()
			for _, hit in { true, false } do
				local f = G.swing(G.duration(hit) - 1e-4, hit)
				T.expectEqual(f.to, "Rest")
				T.expectNear(f.weight, 1, 1e-3)
				T.expectNear(f.kick.yaw, 0, 1e-3)
				T.expectNear(f.kick.back, 0, 1e-3)
				T.expectNear(f.twist, 0, 1e-3)
			end
		end)
		T.it("frappe qui accélère jusqu'au bout, contact au milieu du chemin", function()
			local prev, speed = 0, 0
			for i = 1, 12 do
				local p = G.sweepPath(G.TIMING.sweep * i / 12)
				T.expect(p - prev >= speed - 1e-9, "la frappe ralentit")
				speed, prev = p - prev, p
			end
			T.expectNear(G.sweepPath(G.CONTACT), 1, 1e-6)
			T.expectNear(G.sweepPath(G.TIMING.sweep), 2, 1e-6)
		end)
		T.it("issue en retard : le hitstop part de là où en est la lame, sans retour en arrière", function()
			local late = W + G.TIMING.sweep * 0.95
			local before = G.swing(late - 0.004, nil)
			local after = G.swing(late + 0.004, true, late)
			T.expectEqual(after.phase, Phase.HitStop)
			T.expectEqual(before.to, after.to)
			T.expect(after.weight >= before.weight - 1e-6, "la lame recule")
		end)
		T.it(
			"issue arrivée après la frappe (ping élevé) : le hitstop et le tremblement jouent quand même",
			function()
				local known = W + 0.25
				local f = G.swing(known + 0.02, true, known)
				T.expectEqual(f.phase, Phase.HitStop)
				T.expect(f.shake > 0, "tremblement")
				T.expectEqual(G.swing(known - 0.02, true, known).phase, Phase.Pending, "la lame attend l'issue")
				-- très en retard : borné, l'essuie garde sa place et finit à la garde
				local last = G.swing(G.HIT_TIME - 1e-4, true, W + 1.5)
				T.expectEqual(last.to, "Rest")
				local miss = G.swing(G.MISS_TIME - 1e-4, false, W + 1.5)
				T.expectEqual(miss.to, "Rest")
			end
		)
		T.it("aucun saut de la pointe hors de la frappe (touché, raté, issue en retard)", function()
			for _, case in { { true, nil }, { false, nil }, { true, W + 0.1 }, { false, W + 0.2 } } do
				local hit, known = case[1], case[2]
				local dt = 1 / 120
				local prev = tip(0, hit, known)
				local age = dt
				while age < G.duration(hit) do
					local p = tip(age, hit, known)
					local inStrike = age > W - dt and age < W + G.TIMING.sweep + G.TIMING.finish + G.TIMING.hitstop + dt
					-- hors de la frappe, la pointe ne file pas à plus de 45 studs/s
					if not inStrike then
						T.expect(
							(p - prev).Magnitude / dt <= 45,
							string.format(
								"saut de %.2f stud à %.3f s (issue %s)",
								(p - prev).Magnitude,
								age,
								tostring(hit)
							)
						)
					end
					prev = p
					age += dt
				end
			end
		end)
	end)

	T.describe("ScytheGesture.trails : traînée de la lame", function()
		T.it("pendant la frappe et le dépassement seulement", function()
			T.expect(not G.trails(G.swing(0.3)), "pas à l'armé")
			T.expect(G.trails(G.swing(W + 0.05, false)), "pendant la frappe")
			T.expect(not G.trails(G.swing(W + G.CONTACT + 0.03, true)), "pas au hitstop")
			T.expect(G.trails(G.swing(W + G.TIMING.sweep + 0.03, false)), "au début du dépassement")
			T.expect(not G.trails(G.swing(1.2, true)), "pas à l'essuie")
			T.expect(not G.trails(G.swing(1.2, false)), "pas à la récupération")
		end)
	end)

	T.describe("ScytheGesture.dazzle : éblouie (pour #145)", function()
		T.it("monte vite, tenue, puis retombe ; la vue recule et se détourne", function()
			local d = G.DAZZLE
			T.expectNear(G.dazzle(0).weight, 0)
			local held = G.dazzle(d.time / 2)
			T.expectNear(held.weight, 1)
			T.expect(held.kick.back > 0.2, "la vue recule")
			T.expect(
				held.kick.yaw <= math.rad(-10) and held.kick.yaw >= math.rad(-15),
				"la vue se détourne de 10 à 15° vers la gauche"
			)
			T.expectNear(G.dazzle(d.time).weight, 0, 1e-6)
			T.expect(G.dazzle(0.05).shake > 0, "tremblement de recul au début")
			T.expectEqual(G.dazzle(1).hold, 0, "main gauche libre")
		end)
	end)

	T.describe("ScytheGesture.viewOffset", function()
		T.it("recule la vue, la tourne à droite pour un yaw positif", function()
			local f = G.swing(W - 0.01)
			local o = G.viewOffset(f, 0)
			T.expect(o.Position.Z > 0.1, "recul")
			T.expect(o.LookVector.X > 0, "tourné vers la droite")
			local rest = G.viewOffset(G.swing(G.HIT_TIME - 1e-4, true), 0)
			T.expectNear(rest.Position.Magnitude, 0, 1e-3)
		end)
	end)
end
