-- HudFormat : textes du HUD de manche et de l'écran de fin (#9), calculés depuis les attributs répliqués.
return function(T, Loader)
	local HudFormat = Loader.new():require("src/shared/HudFormat")

	T.describe("HudFormat.displayName", function()
		T.it("préfère le DisplayName", function()
			T.expectEqual(HudFormat.displayName("Léa", "lea_2007"), "Léa")
		end)
		T.it("retombe sur le Name sans DisplayName (faux joueur) ou s'il est vide", function()
			T.expectEqual(HudFormat.displayName(nil, "Bot Mortel 1"), "Bot Mortel 1")
			T.expectEqual(HudFormat.displayName("", "lea_2007"), "lea_2007")
		end)
	end)

	T.describe("HudFormat.disambiguate", function()
		T.it("sans homonyme, les noms restent inchangés", function()
			local out = HudFormat.disambiguate({
				{ label = "Alex", account = "alex_42" },
				{ label = "Léa", account = "lea_2007" },
			})
			T.expectEqual(out[1], "Alex")
			T.expectEqual(out[2], "Léa")
		end)
		T.it("deux homonymes reçoivent leur @Name", function()
			local out = HudFormat.disambiguate({
				{ label = "Alex", account = "alex_42" },
				{ label = "Léa", account = "lea_2007" },
				{ label = "Alex", account = "alexandre" },
			})
			T.expectEqual(out[1], "Alex (@alex_42)")
			T.expectEqual(out[2], "Léa")
			T.expectEqual(out[3], "Alex (@alexandre)")
		end)
		T.it("trois homonymes, casse ignorée", function()
			local out = HudFormat.disambiguate({
				{ label = "Alex", account = "a" },
				{ label = "ALEX", account = "b" },
				{ label = "alex", account = "c" },
			})
			T.expectEqual(out[1], "Alex (@a)")
			T.expectEqual(out[2], "ALEX (@b)")
			T.expectEqual(out[3], "alex (@c)")
		end)
		T.it("homonyme avec un faux joueur : le faux joueur garde son nom", function()
			local out = HudFormat.disambiguate({
				{ label = "Bot Mortel 1", account = "Bot Mortel 1" },
				{ label = "Bot Mortel 1", account = "vrai_joueur" },
			})
			T.expectEqual(out[1], "Bot Mortel 1")
			T.expectEqual(out[2], "Bot Mortel 1 (@vrai_joueur)")
		end)
	end)

	T.describe("HudFormat.clock", function()
		T.it("écrit minutes et secondes, arrondi au-dessus", function()
			T.expectEqual(HudFormat.clock(245), "4:05")
			T.expectEqual(HudFormat.clock(59.2), "1:00")
			T.expectEqual(HudFormat.clock(0), "0:00")
		end)
		T.it("ne descend jamais sous zéro", function()
			T.expectEqual(HudFormat.clock(-3), "0:00")
		end)
	end)

	T.describe("HudFormat.hourglass", function()
		T.it("barre seule au-dessus d'une minute", function()
			local fraction, text = HudFormat.hourglass(240, 480)
			T.expectNear(fraction, 0.5)
			T.expectEqual(text, nil)
		end)
		T.it("chiffres sous une minute (seuil compris)", function()
			local _, atThreshold = HudFormat.hourglass(60, 480)
			T.expectEqual(atThreshold, "1:00")
			local fraction, text = HudFormat.hourglass(42, 480)
			T.expectNear(fraction, 42 / 480)
			T.expectEqual(text, "0:42")
		end)
		T.it("vide hors manche ou durée invalide", function()
			local fraction, text = HudFormat.hourglass(nil, 480)
			T.expectEqual(fraction, 0)
			T.expectEqual(text, nil)
			T.expectEqual((HudFormat.hourglass(10, 0)), 0)
		end)
		T.it("borne la part restante à [0, 1]", function()
			T.expectEqual((HudFormat.hourglass(600, 480)), 1)
		end)
	end)

	T.describe("HudFormat.role", function()
		T.it("nomme les deux rôles, nil hors rôle", function()
			T.expectEqual(HudFormat.role("Death"), "La Mort")
			T.expectEqual(HudFormat.role("Mortal"), "Mortel")
			T.expectEqual(HudFormat.role(nil), nil)
		end)
	end)

	T.describe("HudFormat.mortalState", function()
		T.it("vivant, enfui", function()
			T.expectEqual(HudFormat.mortalState("Alive"), "Vivant")
			T.expectEqual(HudFormat.mortalState("Saved"), "Enfui")
		end)
		T.it("agonie avec le temps restant arrondi au-dessus", function()
			T.expectEqual(HudFormat.mortalState("Agony", nil, 31.2), "Agonie · 32 s")
			T.expectEqual(HudFormat.mortalState("Agony"), "Agonie")
		end)
		T.it("sort de l'âme dit à la Mort seulement", function()
			T.expectEqual(HudFormat.mortalState("Dead", "Reaped", nil, true), "Fauché")
			T.expectEqual(HudFormat.mortalState("Dead", "Escaped", nil, true), "Mort · âme échappée")
			T.expectEqual(HudFormat.mortalState("Dead", "Reaped", nil, false), "Mort")
			T.expectEqual(HudFormat.mortalState("Dead", "Escaped", nil, false), "Mort")
		end)
		T.it("tiret hors manche", function()
			T.expectEqual(HudFormat.mortalState(nil), "—")
		end)
	end)

	T.describe("HudFormat : panneau de la Mort", function()
		T.it("souffle plein sans recharge", function()
			T.expectEqual(HudFormat.breath(3, 3, nil), "Souffle 3/3")
		end)
		T.it("souffle entamé avec la recharge en secondes", function()
			T.expectEqual(HudFormat.breath(1, 3, 11.3), "Souffle 1/3 · recharge 12 s")
		end)
		T.it("souffle inconnu compté à zéro", function()
			T.expectEqual(HudFormat.breath(nil, 3, nil), "Souffle 0/3")
		end)
		T.it("pièges armés sur la limite", function()
			T.expectEqual(HudFormat.traps(2, 4), "Pièges armés 2/4")
			T.expectEqual(HudFormat.traps(nil, 4), "Pièges armés 0/4")
		end)
		T.it("voilée, recharge, révélée et transitions, puis dissipation prioritaire (#142)", function()
			local veiled, alertVeiled = HudFormat.veil("Veiled", nil, "V", nil)
			T.expectEqual(veiled, "Voilée · V : se révéler")
			T.expectEqual(alertVeiled, false)
			T.expectEqual((HudFormat.veil("Veiled", 2.2, "V", nil)), "Voilée · révélation dans 3 s")
			T.expectEqual((HudFormat.veil("Veiled", 0, "L1", nil)), "Voilée · L1 : se révéler")
			local revealed, alertRevealed = HudFormat.veil("Revealed", nil, "V", nil)
			T.expectEqual(revealed, "Faux prête · V : se voiler")
			T.expectEqual(alertRevealed, true)
			T.expectEqual((HudFormat.veil("Revealing", nil, "V", nil)), "Se révèle…")
			local raised, alertRaised = HudFormat.veil("Raised", nil, "V", nil)
			T.expectEqual(raised, "Faux dressée…")
			T.expectEqual(alertRaised, true)
			T.expectEqual((HudFormat.veil("Veiling", nil, "V", nil)), "Se voile…")
			local beam, alertBeam = HudFormat.veil("Revealed", nil, "V", 0.4)
			T.expectEqual(beam, "Dans le faisceau : dissipation 40 %")
			T.expectEqual(alertBeam, true)
		end)
		T.it("coup de faux (#144) : touche de frappe, armé, récupération, essuie", function()
			T.expectEqual(
				(HudFormat.veil("Revealed", nil, "V", nil, nil, nil, "Clic")),
				"Clic : frapper · V : se voiler"
			)
			T.expectEqual(
				(HudFormat.veil("Revealed", nil, "L1", nil, nil, nil, "R2")),
				"R2 : frapper · L1 : se voiler"
			)
			T.expectEqual((HudFormat.veil("Revealed", nil, "V", nil, "WindUp", 0.3, "Clic")), "Armé…")
			T.expectEqual(
				(HudFormat.veil("Revealed", nil, "V", nil, "Recover", 1.24, "Clic")),
				"Raté · récupération 1,2 s"
			)
			local wipe, alert = HudFormat.veil("Revealed", nil, "V", nil, "Wipe", 1.96, "Clic")
			T.expectEqual(wipe, "Touché · essuie la faux 2,0 s")
			T.expectEqual(alert, true)
			T.expectEqual(
				(HudFormat.veil("Revealed", nil, "V", nil, "Recover", -0.2, "Clic")),
				"Raté · récupération 0,0 s"
			)
			local veiling, alertVeiling = HudFormat.veil("Veiling", nil, "V", nil, "Recover", 1, "Clic")
			T.expectEqual(veiling, "Se voile…", "se voiler pendant la récupération")
			T.expectEqual(alertVeiling, true)
			T.expectEqual(
				(HudFormat.veil("Veiled", 3, "V", nil, "Recover", 0.5, "Clic")),
				"Voilée · révélation dans 3 s"
			)
		end)
		T.it("un vivant marqué l'est dit à tous (#144)", function()
			T.expectEqual(HudFormat.mortalState("Alive", nil, nil, false, true), "Vivant · marqué")
			T.expectEqual(HudFormat.mortalState("Alive", nil, nil, true, true), "Vivant · marqué")
			T.expectEqual(HudFormat.mortalState("Agony", nil, 10, true, true), "Agonie · 10 s")
		end)
	end)

	T.describe("HudFormat.battery", function()
		T.it("pourcentage arrondi et état de la lampe", function()
			T.expectEqual(HudFormat.battery(0.734, true), "Lampe 73 % · allumée")
			T.expectEqual(HudFormat.battery(1, false), "Lampe 100 % · éteinte")
			T.expectEqual(HudFormat.battery(0, true), "Lampe 0 % · vide")
		end)
		T.it("nil sans lampe", function()
			T.expectEqual(HudFormat.battery(nil, nil), nil)
		end)
	end)

	T.describe("HudFormat.verdict", function()
		T.it("enfui, fauché, morts avec cause", function()
			T.expectEqual(HudFormat.verdict("Saved"), "Enfui")
			T.expectEqual(HudFormat.verdict("Dead", "Reaped", "Reaped"), "Fauché")
			T.expectEqual(HudFormat.verdict("Dead", "Escaped", "Accident"), "Mort sur le coup · âme échappée")
			T.expectEqual(HudFormat.verdict("Dead", "Escaped", "Agony"), "Mort en agonie · âme échappée")
			T.expectEqual(HudFormat.verdict("Dead", "Escaped", "TimeUp"), "Encore là à l'aube · âme échappée")
			T.expectEqual(HudFormat.verdict("Dead", "Escaped", "Left"), "Parti · âme échappée")
		end)
		T.it("mort sans cause connue", function()
			T.expectEqual(HudFormat.verdict("Dead", "Escaped", nil), "Mort · âme échappée")
		end)
		T.it("sort de l'âme inconnu : pas d'âme échappée annoncée", function()
			T.expectEqual(HudFormat.verdict("Dead", nil, nil), "Mort")
			T.expectEqual(HudFormat.verdict("Dead", nil, "Accident"), "Mort sur le coup")
			T.expectEqual(HudFormat.mortalState("Dead", nil, nil, true), "Mort")
		end)
	end)

	T.describe("HudFormat.summary", function()
		local result = {
			reason = "TimeUp",
			death = { userId = 1, name = "Faucheuse" },
			mortals = {
				{ userId = 2, name = "Ana", state = "Saved" },
				{ userId = 3, name = "Bob", state = "Dead", soul = "Reaped", cause = "Reaped" },
				{ userId = 4, name = "Cy", state = "Dead", soul = "Escaped", cause = "TimeUp" },
			},
			saved = 1,
			reaped = 1,
			escaped = 1,
		}

		T.it("titre, une ligne par mortel dans l'ordre, âmes de la Mort", function()
			local summary = HudFormat.summary(result, 3)
			T.expectEqual(summary.title, "La nuit s'achève")
			T.expectEqual(#summary.rows, 3)
			T.expectEqual(summary.rows[1].name, "Ana")
			T.expectEqual(summary.rows[1].verdict, "Enfui")
			T.expectEqual(summary.rows[2].verdict, "Fauché")
			T.expectEqual(summary.rows[3].verdict, "Encore là à l'aube · âme échappée")
			T.expectEqual(summary.souls, "Faucheuse a récolté 1 âme sur 3")
		end)
		T.it("repère le joueur local et la Mort", function()
			local mortal = HudFormat.summary(result, 3)
			T.expectEqual(mortal.rows[2].isLocal, true)
			T.expectEqual(mortal.rows[1].isLocal, false)
			T.expectEqual(mortal.isDeath, false)
			local death = HudFormat.summary(result, 1)
			T.expectEqual(death.isDeath, true)
			T.expectEqual(death.souls, "Tu as récolté 1 âme sur 3")
		end)
		T.it("réservé aux joueurs de la manche", function()
			T.expectEqual(HudFormat.summary(result, 1).involved, true)
			T.expectEqual(HudFormat.summary(result, 4).involved, true)
			T.expectEqual(HudFormat.summary(result, 99).involved, false)
			T.expectEqual(HudFormat.summary(result, nil).involved, false)
		end)
		T.it("pluriel des âmes et titre de fin anticipée", function()
			local all = {
				reason = "AllResolved",
				death = { userId = 1, name = "Faucheuse" },
				mortals = {
					{ userId = 2, name = "Ana", state = "Dead", soul = "Reaped", cause = "Reaped" },
					{ userId = 3, name = "Bob", state = "Dead", soul = "Reaped", cause = "Reaped" },
				},
				reaped = 2,
			}
			local summary = HudFormat.summary(all, nil)
			T.expectEqual(summary.title, "Tous les mortels ont connu leur sort")
			T.expectEqual(summary.souls, "Faucheuse a récolté 2 âmes sur 2")
		end)
		T.it("compte les âmes des lignes sans décompte du serveur", function()
			local partial = {
				reason = "TimeUp",
				death = { userId = 1 },
				mortals = { { userId = 2, state = "Dead", soul = "Reaped" } },
			}
			local summary = HudFormat.summary(partial, nil)
			T.expectEqual(summary.souls, "La Mort a récolté 1 âme sur 1")
			T.expectEqual(summary.rows[1].name, "2")
		end)
		T.it("nil pour un résultat absent ou illisible", function()
			T.expectEqual(HudFormat.summary(nil, 1), nil)
			T.expectEqual(HudFormat.summary("x", 1), nil)
			T.expectEqual(HudFormat.summary({ reason = "TimeUp" }, 1), nil)
		end)
	end)
end
