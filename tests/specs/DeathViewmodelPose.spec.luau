-- DeathViewmodelPose (#74, refait en #111) : choix de l'état d'après les événements, poses du rig du corps en
-- première personne (images clés de Shared.DeathViewmodelKeys, doigts compris), faux tenue par la main droite, cadrage
-- et rendu selon la lumière. Les règles de cadrage sont dans tests/lib/ViewmodelFraming.luau (sommets réels du
-- modèle, posés comme le jeu pose le maillage) ; chaque règle doit relever zéro écart.
return function(T, Loader)
	local L = Loader.new()
	local P = L:require("src/shared/DeathViewmodelPose")
	local Keys = L:require("src/shared/DeathViewmodelKeys")
	local GameConfig = L:require("src/shared/GameConfig")
	local HudLayout = L:require("src/shared/HudLayout")
	local F = L:require("tests/lib/ViewmodelFraming")
	local FingerFlex = L:require("tests/lib/FingerFlex")
	local State = P.State
	local base = { t = 0, moving = 0 }

	-- Cette méthode permet d'exiger qu'une règle de cadrage ne relève aucun écart lorsqu'un test la contrôle (les
	-- premiers écarts sont cités).
	local function expectClean(issues, label: string)
		if #issues == 0 then
			return
		end
		local lines = {}
		for i = 1, math.min(#issues, 8) do
			table.insert(lines, issues[i].why)
		end
		error(string.format("%s : %d écart(s), dont %s", label, #issues, table.concat(lines, " ; ")), 2)
	end

	T.describe("DeathViewmodelPose.choose", function()
		T.it("donne le repos sans événement", function()
			T.expectEqual(P.choose({ reaping = false, reaching = false }), State.Rest)
		end)
		T.it("tend la main pendant une invite tenue", function()
			T.expectEqual(P.choose({ reaping = false, reaching = true }), State.Reach)
		end)
		T.it("joue le souffle pendant BLOW_TIME, même main tendue", function()
			T.expectEqual(P.choose({ reaping = false, reaching = true, blowAge = 0.1 }), State.Blow)
			T.expectEqual(P.choose({ reaping = false, reaching = false, blowAge = P.BLOW_TIME }), State.Rest)
		end)
		T.it("fait passer le fauchage avant le souffle, et la lutte avant tout", function()
			T.expectEqual(P.choose({ reaping = true, reaching = false, blowAge = 0.1 }), State.Reap)
			T.expectEqual(P.choose({ pull = 0.5, reaping = true, reaching = true, blowAge = 0.1 }), State.Pull)
		end)
		T.it("fauche le temps de l'invite « Faucher »", function()
			T.expectEqual(P.REAP_TIME, GameConfig.REAP_DURATION)
		end)
		T.it(
			"joue la révélation et le voile pendant leur transition, avant la lutte et le fauchage (#142)",
			function()
				T.expectEqual(P.choose({ reaping = false, reaching = false, veil = "Revealing" }), State.Reveal)
				T.expectEqual(P.choose({ pull = 0.5, reaping = true, reaching = false, veil = "Veiling" }), State.Veil)
				T.expectEqual(P.choose({ reaping = false, reaching = false, veil = "Raised" }), State.Raise)
				T.expectEqual(P.choose({ reaping = false, reaching = false, veil = "Revealed" }), State.Rest)
				T.expectEqual(P.choose({ reaping = false, reaching = false, veil = "Veiled" }), State.Rest)
				T.expectEqual(
					P.choose({ reaping = false, reaching = false, strikeAge = 0.1, veil = "Veiling" }),
					State.Strike,
					"une frappe commencée se finit"
				)
			end
		)
		T.it("joue la frappe en entier à la fin de l'invite, même si la lutte commence", function()
			T.expectEqual(P.choose({ reaping = false, reaching = false, strikeAge = 0 }), State.Strike)
			T.expectEqual(P.choose({ pull = 0, reaping = false, reaching = false, strikeAge = 0.5 }), State.Strike)
			T.expectEqual(
				P.choose({ pull = 0, reaping = false, reaching = false, strikeAge = P.STRIKE_TIME }),
				State.Pull
			)
			T.expectEqual(P.choose({ reaping = false, reaching = false, strikeAge = P.STRIKE_TIME }), State.Rest)
		end)
	end)

	T.describe("DeathViewmodelPose : coup de faux et éblouie (#150)", function()
		local G = L:require("src/shared/ScytheGesture")
		T.it("joue le coup de faux en entier selon son issue, même si le voile commence", function()
			T.expectEqual(P.choose({ reaping = false, reaching = false, swingAge = 0 }), State.Swing)
			T.expectEqual(
				P.choose({ reaping = false, reaching = false, swingAge = 0.6, veil = "Veiling" }),
				State.Swing,
				"un coup commencé se finit"
			)
			T.expectEqual(P.choose({ reaching = false, reaping = false, swingAge = 2.2, swingHit = true }), State.Swing)
			T.expectEqual(
				P.choose({ reaching = false, reaping = false, swingAge = 2.2, swingHit = false }),
				State.Rest,
				"le raté finit avant l'essuie"
			)
			T.expectEqual(
				P.choose({ reaping = false, reaching = false, swingAge = G.HIT_TIME, swingHit = true }),
				State.Rest
			)
			T.expectEqual(P.choose({ reaping = false, reaching = false, swingAge = -0.1 }), State.Rest)
		end)
		T.it("fait passer l'éblouissement avant le coup, pendant DAZZLE_TIME", function()
			T.expectEqual(
				P.choose({ reaping = false, reaching = false, swingAge = 0.2, dazzleAge = 0.1 }),
				State.Dazzle
			)
			T.expectEqual(P.choose({ reaping = false, reaching = false, dazzleAge = P.DAZZLE_TIME }), State.Rest)
		end)
		T.it("lit le coup imposé par le debug avec son issue, et l'éblouie", function()
			local s, v, hit = P.parseDebug("Swing:0.3")
			T.expectEqual(s, State.Swing)
			T.expectNear(v, 0.3)
			T.expectEqual(hit, nil)
			s, v, hit = P.parseDebug("SwingHit:1.2")
			T.expectEqual(s, State.Swing)
			T.expectNear(v, 1.2)
			T.expectEqual(hit, true)
			s, _, hit = P.parseDebug("SwingMiss")
			T.expectEqual(s, State.Swing)
			T.expectEqual(hit, false)
			s, v = P.parseDebug("Dazzle:0.5")
			T.expectEqual(s, State.Dazzle)
			T.expectNear(v, 0.5)
		end)
		T.it("part de la garde et y revient, touché comme raté", function()
			local rest = P.fk(P.pose(State.Rest, base))
			for _, hit in { true, false } do
				local start = P.fk(P.pose(State.Swing, { t = 0, moving = 0, swingAge = 0, swingHit = hit }))
				local done =
					P.fk(P.pose(State.Swing, { t = 0, moving = 0, swingAge = G.duration(hit) - 1e-4, swingHit = hit }))
				T.expectNear((start.R_Hand.Position - rest.R_Hand.Position).Magnitude, 0, 1e-3)
				T.expectNear((done.R_Hand.Position - rest.R_Hand.Position).Magnitude, 0, 0.01)
			end
		end)
		T.it("armé chargé, frappe en diagonale, hitstop, essuie et dépassement lisibles", function()
			local issues = {}
			F.swingRules(issues)
			expectClean(issues, "coup de faux")
		end)
		T.it("éblouie : l'avant-bras gauche devant les yeux, la faux baissée", function()
			local issues = {}
			F.dazzleRules(issues)
			expectClean(issues, "éblouie")
		end)
	end)

	T.describe("DeathViewmodelPose.parseDebug", function()
		T.it("lit un état et sa valeur", function()
			local s, v = P.parseDebug("Reap:0.6")
			T.expectEqual(s, State.Reap)
			T.expectNear(v, 0.6)
			s, v = P.parseDebug("Rest")
			T.expectEqual(s, State.Rest)
			T.expectEqual(v, nil)
		end)
		T.it("refuse une valeur inconnue", function()
			T.expectEqual(P.parseDebug("Dance"), nil)
			T.expectEqual(P.parseDebug(nil), nil)
			T.expectEqual(P.parseDebug(3), nil)
		end)
	end)

	T.describe("DeathViewmodelKeys : poses clés générées", function()
		T.it("range les os parent avant enfant, avec les os des manches sous l'avant-bras", function()
			local seen = {}
			for _, b in Keys.BONES do
				T.expect(b.parent == nil or seen[b.parent], b.name .. " avant son parent")
				seen[b.name] = true
			end
			for _, s in P.SLEEVES do
				T.expectEqual(P.BONE[s.first].parent, s.parent)
				T.expectEqual(P.BONE[s.second].parent, s.first)
			end
			T.expectEqual(#Keys.BONES, 43)
		end)
		T.it("a toutes les poses des états, chacune posant les doigts de la main gauche", function()
			for _, name in
				{
					"Rest",
					"RestCurl",
					"Reach",
					"Blow",
					"Reap0",
					"Reap1",
					"Reap2",
					"PullFrom",
					"PullTo",
					"PullTug",
					"HoodGrab",
					"HoodThrow",
					"ScytheRaise",
					"VeilStart",
					"VeilSweep",
					"GauzeLow",
					"GauzeHigh",
					"Swing0",
					"Swing1",
					"Swing2",
					"SwingOver",
					"WipeA",
					"WipeB",
					"Dazzle",
				}
			do
				local key = Keys.KEYS[name]
				T.expect(key ~= nil, "pose " .. name .. " absente")
				-- main droite : la prise du modèle (doigts au repos par rapport à la main), sauf geste
				T.expect(key.L_Index2 and key.L_Thumb2, name .. " : doigts non posés")
			end
		end)
		T.it("donne des rotations unitaires", function()
			for name, key in Keys.KEYS do
				for bone, q in key do
					T.expectNear(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2, 1, 1e-3)
					T.expect(P.BONE[bone] ~= nil, name .. " : os inconnu " .. bone)
				end
			end
		end)
		T.it("ne bouge pas le haut du corps : épaules fixes", function()
			local d = P.fk(P.pose(State.Reap, { t = 0, moving = 0, progress = 0.55 }))
			for _, n in { "L_UpperArm", "R_UpperArm" } do
				local h = P.BONE[n].head
				T.expectNear((d[n] * h - h).Magnitude, 0, 1e-4)
			end
		end)
		T.it("plie chaque doigt d'une courbe continue vers la paume, sans phalange vers le dos (deux mains)", function()
			local issues = {}
			for name in Keys.KEYS do
				local d = P.fk(P.key(name))
				for _, side in { "L", "R" } do
					for _, issue in FingerFlex.issues(d, side, name) do
						table.insert(issues, issue)
					end
				end
			end
			expectClean(issues, "flexion des doigts")
		end)
		T.it("garde chaque os sur son parent (aucun trou aux articulations)", function()
			local d = P.fk(P.key("Reap2"))
			for _, b in Keys.BONES do
				if b.parent then
					local parentTail = P.BONE[b.parent].tail
					-- tête d'un enfant au bout de son parent : même déplacement des deux côtés
					if (parentTail - b.head).Magnitude < 1e-3 then
						T.expectNear((d[b.parent] * b.head - d[b.name] * b.head).Magnitude, 0, 1e-4)
					end
				end
			end
		end)
	end)

	T.describe("DeathViewmodelPose : panneaux du HUD, lus dans HudLayout", function()
		T.it("couvre le panneau du rôle (bas droite) par sa zone interdite", function()
			local corner, far = HudLayout.rolePanel(F.POINTS, HudLayout.DEATH_LINES)
			T.expect(corner.X > P.HUD_CLEAR.x and corner.Y > P.HUD_CLEAR.y, "panneau hors de la zone interdite")
			T.expect(far.X <= 1 and far.Y <= 1, "panneau hors de l'écran")
		end)
		T.it("couvre la liste des mortels (haut gauche, quatre mortels) par sa zone interdite", function()
			local corner, far = HudLayout.rosterPanel(F.POINTS, GameConfig.MORTALS_PER_MATCH, F.INSET)
			T.expect(corner.X >= 0 and corner.Y >= 0, "liste hors de l'écran")
			T.expect(
				far.X < P.TOP_CLEAR.x and far.Y < P.TOP_CLEAR.y,
				string.format("liste jusqu'en (%.2f ; %.2f), hors de la zone interdite", far.X, far.Y)
			)
		end)
	end)

	T.describe("DeathViewmodelPose : cadrage dans tous les états", function()
		T.it("ne pose ni main ni faux sur le HUD, ne coupe rien, ne croise jamais les bras", function()
			local issues = {}
			for _, sample in F.samples() do
				F.common(F.view(sample.state, sample.info), issues, sample.label, sample.handNear)
			end
			expectClean(issues, "règles communes")
		end)
		T.it("cadre le repos : main gauche en bas à gauche, faux à droite, lame cachée, centre libre", function()
			local issues = {}
			for i = 0, 4 do
				F.rest(F.view(State.Rest, { t = i * 1.15, moving = 0 }), issues, "repos " .. i)
			end
			expectClean(issues, "repos")
		end)
		T.it("fauche en diagonale, de haut à droite vers le bas à gauche, main gauche sous la droite", function()
			local issues = {}
			F.reap(issues)
			expectClean(issues, "fauchage")
		end)
		T.it("tire l'âme de la main gauche seule, paume vers l'avant, par à-coups, faux au repos", function()
			local issues = {}
			F.pull(issues)
			expectClean(issues, "traction")
		end)
	end)

	T.describe("DeathViewmodelPose : gestes", function()
		T.it("tient la faux par la main droite : elle ne glisse jamais", function()
			for _, sample in F.samples() do
				local d = P.fk(P.pose(sample.state, sample.info))
				T.expect(P.scythe(d) == d.R_Hand, sample.label)
			end
		end)
		T.it("bouge lentement les doigts gauches au repos, sans bouger la faux", function()
			local a = F.view(State.Rest, { t = 0, moving = 0 })
			local b = F.view(State.Rest, { t = P.FINGERS.period / 2, moving = 0 })
			local tipA = F.joint(a, "L_Index3", true) - F.joint(a, "L_Hand")
			local tipB = F.joint(b, "L_Index3", true) - F.joint(b, "L_Hand")
			T.expect((tipA - tipB).Magnitude > 0.03, "doigts figés")
		end)
		T.it("vise de l'index le point regardé (centre de l'écran, vers l'horizon), à 10 degrés près", function()
			local worst = 0
			for _, info in
				{ { t = 0, moving = 0 }, { t = 1.3, moving = 0 }, { t = 0.4, moving = 1 }, { t = 2.2, moving = 1 } }
			do
				local d = P.fk(P.pose(State.Reach, info))
				local base, tip = P.index(d)
				local axis = (tip - base).Unit
				local toPoint = (P.aimPoint() - base).Unit
				worst = math.max(worst, math.deg(math.acos(math.clamp(axis:Dot(toPoint), -1, 1))))
				-- l'index entier à l'écran, hors des panneaux du HUD
				for _, c in { base, tip } do
					local f = F.fraction(c) :: Vector2
					T.expect(F.onScreen(f, -0.02), "index coupé par le bord")
					T.expect(not (f.X > P.HUD_CLEAR.x and f.Y > P.HUD_CLEAR.y), "index sous le panneau du rôle")
				end
			end
			T.expect(worst <= 10, string.format("index à %.1f degrés du point regardé", worst))
		end)
		T.it(
			"frappe d'un seul trait : descente de 0,15 à 0,25 s qui accélère, pointe sans arrêt ni demi-tour",
			function()
				local s = P.STRIKE
				T.expect(s.descent >= 0.15 and s.descent <= 0.25, "descente hors de 0,15 à 0,25 s")
				-- la pointe de la lame tourne autour de l'épaule droite toujours dans le même sens pendant la descente
				-- et le suivi, et va de plus en plus vite pendant la descente
				local shoulder = P.toCamera(P.BONE.R_UpperArm.head)
				local prev: Vector3?, prevSpeed, first: Vector3? = nil, 0, nil
				local steps = 30
				for i = 0, steps do
					local age = (s.descent + s.follow) * i / steps
					local tip = F.strike(age).marks.tip - shoulder
					if prev then
						local w = prev:Cross(tip)
						local angle = math.atan2(w.Magnitude, prev:Dot(tip))
						if first == nil and angle > 1e-4 then
							first = w.Unit
						end
						T.expect(
							angle <= 1e-4 or first == nil or w:Dot(first :: Vector3) > 0,
							string.format("demi-tour de la pointe à %.3f s", age)
						)
						if age <= s.descent then
							T.expect(
								angle > 0 and angle >= prevSpeed * 0.98,
								string.format("la pointe ralentit à %.3f s", age)
							)
							prevSpeed = angle
						end
					end
					prev = tip
				end
			end
		)
		T.it("part de l'armé et finit au repos", function()
			local armed = P.fk(P.pose(State.Reap, { t = 0, moving = 0, progress = 1 }))
			local start = P.fk(P.pose(State.Strike, { t = 0, moving = 0, strikeAge = 0 }))
			T.expectNear((armed.R_Hand.Position - start.R_Hand.Position).Magnitude, 0, 1e-3)
			local done = P.fk(P.pose(State.Strike, { t = 0, moving = 0, strikeAge = P.STRIKE_TIME }))
			local rest = P.fk(P.pose(State.Rest, base))
			T.expectNear((done.R_Hand.Position - rest.R_Hand.Position).Magnitude, 0, 1e-3)
		end)
		T.it("ne bouge que le bras gauche pour se tendre ou souffler", function()
			local rest = P.fk(P.pose(State.Rest, base))
			for _, view in
				{
					F.view(State.Reach, { t = 0, moving = 0 }),
					F.view(State.Blow, { t = 0, moving = 0, blowAge = P.BLOW_TIME / 2 }),
				}
			do
				T.expectNear((view.deltas.R_Hand.Position - rest.R_Hand.Position).Magnitude, 0, 1e-5)
			end
		end)
		T.it("pousse la main gauche au milieu du souffle et la ramène à la fin", function()
			local mid = F.view(State.Blow, { t = 0, moving = 0, blowAge = P.BLOW_TIME / 2 })
			local done = F.view(State.Blow, { t = 0, moving = 0, blowAge = P.BLOW_TIME })
			local rest = F.view(State.Rest, base)
			T.expect((P.claw(mid.deltas) - P.claw(rest.deltas)).Magnitude > 0.3, "geste trop faible")
			T.expectNear((P.claw(done.deltas) - P.claw(rest.deltas)).Magnitude, 0, 1e-4)
		end)
		T.it("part du repos au début du fauchage", function()
			local start = P.fk(P.pose(State.Reap, { t = 0, moving = 0, progress = 0 }))
			local rest = P.fk(P.pose(State.Rest, base))
			T.expectNear((start.R_Hand.Position - rest.R_Hand.Position).Magnitude, 0, 1e-5)
		end)
		T.it("tire par saccades lentes : recul de 0 à 1 sur la période, sans à-coup", function()
			local period = P.PULL.period
			T.expect(period >= 0.8 and period <= 1.5, "cycle de traction hors de 1 s environ")
			T.expectNear(P.tug(0), 0)
			T.expectNear(P.tug(period / 2), 1)
			local prev = P.tug(0)
			for k = 1, 120 do
				local v = P.tug(k / 60)
				T.expect(math.abs(v - prev) < 0.06, "à-coup")
				prev = v
			end
		end)
		T.it("fond deux poses sans saut : à mi-chemin entre les deux", function()
			local a, b = P.key("Rest"), P.key("Reap2")
			local mid = P.fk(P.blend(a, b, 0.5)).R_Hand.Position
			local pa, pb = P.fk(a).R_Hand.Position, P.fk(b).R_Hand.Position
			T.expect((mid - pa).Magnitude < (pb - pa).Magnitude, "fondu hors du chemin")
			T.expect((mid - pb).Magnitude < (pb - pa).Magnitude, "fondu hors du chemin")
		end)
	end)

	T.describe("DeathViewmodelPose : révélation et voile (#142)", function()
		-- Cette méthode permet de donner un point du rig posé dans l'espace caméra pour un geste à un instant.
		local function at(state, age, bone)
			local d = P.fk(P.pose(state, { t = 0, moving = 0, veilAge = age }))
			return P.toCamera(d[bone] * P.BONE[bone].head)
		end

		-- Cette méthode permet de donner le point de prise de la main gauche à l'écran (fraction) pour un geste à un instant.
		local function grip(state, age): Vector2?
			return F.fraction(P.gripPoint(P.fk(P.pose(state, { t = 0, moving = 0, veilAge = age }))))
		end

		T.it(
			"révélation : la main gauche saisit la gaze en bas du cadre, la soulève jusqu'en haut, la faux se dresse",
			function()
				local low = grip(State.Reveal, 0.3)
				assert(low)
				T.expect(low.Y > 0.6 and F.onScreen(low), string.format("prise en bas du cadre (y %.2f)", low.Y))
				local high = grip(State.Reveal, 0.6)
				assert(high)
				T.expect(
					high.Y < 0.3 and F.onScreen(high),
					string.format("soulevée en haut du cadre (y %.2f)", high.Y)
				)
				local thrown = F.fraction(at(State.Reveal, 0.68, "L_Hand"))
				T.expect(thrown ~= nil and F.onScreen(thrown), "la main lance la gaze sans sortir du cadre")
				local raised = F.view(State.Reveal, { t = 0, moving = 0, veilAge = 1.1 })
				local head = F.fraction(raised.marks.head)
				T.expect(
					head ~= nil and F.onScreen(head) and head.Y < 0.35,
					"tête de la faux dressée en haut du cadre"
				)
				local seen = F.seen(raised.sets["lame"])
				T.expect(seen > 0.5, string.format("lame visible (%.0f %%)", seen * 100))
			end
		)

		T.it("part du repos et finit faux dressée ; le voile part du repos et y revient", function()
			for _, bone in { "L_Hand", "R_Hand" } do
				T.expectNear((at(State.Reveal, 0, bone) - at(State.Rest, 0, bone)).Magnitude, 0, 0.05, bone)
				T.expectNear((at(State.Veil, 0, bone) - at(State.Rest, 0, bone)).Magnitude, 0, 0.05, bone)
				T.expectNear((at(State.Veil, P.VEIL_TIME, bone) - at(State.Rest, 0, bone)).Magnitude, 0, 0.05, bone)
			end
		end)

		T.it("voile : la main monte en haut du cadre, y reprend la gaze et la ramène jusqu'au bas du cadre", function()
			local high = grip(State.Veil, 0.62)
			assert(high)
			T.expect(high.Y < 0.3 and F.onScreen(high), string.format("reprise en haut du cadre (y %.2f)", high.Y))
			local low = grip(State.Veil, 1.28)
			assert(low)
			T.expect(low.Y > 0.6 and F.onScreen(low), string.format("ramenée en bas du cadre (y %.2f)", low.Y))
		end)

		T.it(
			"faux dressée (itération 4) : part de la faux dressée de la révélation, finit en garde, main sur le manche",
			function()
				for _, bone in { "R_Hand", "L_Hand" } do
					T.expect(
						(at(State.Reveal, P.REVEAL_TIME, bone) - at(State.Raise, 0, bone)).Magnitude < 1e-3,
						"pas de saut : " .. bone
					)
				end
				local d = P.fk(P.pose(State.Raise, { t = 0, moving = 0, veilAge = P.RAISE_TIME }))
				local armed = P.fk(P.pose(State.Reap, { t = 0, moving = 0, progress = 1 }))
				T.expect(
					(d.R_Hand.Position - armed.R_Hand.Position).Magnitude < 0.15,
					"en garde comme la faux armée du fauchage"
				)
			end
		)

		T.it("aucun saut : la main gauche avance sans à-coup d'une image à l'autre", function()
			for _, s in { { State.Reveal, P.REVEAL_TIME }, { State.Raise, P.RAISE_TIME }, { State.Veil, P.VEIL_TIME } } do
				local prev = at(s[1], 0, "L_Hand")
				for i = 1, math.floor(s[2] * 60) do
					local p = at(s[1], i / 60, "L_Hand")
					-- un saut se compterait en studs ; le geste le plus vif (main à la capuche) fait moins de 0,25 stud par image
					T.expect((p - prev).Magnitude < 0.25, string.format("%s à %.2f s", s[1], i / 60))
					prev = p
				end
			end
		end)
	end)

	T.describe("DeathViewmodelPose.look", function()
		T.it(
			"voilée : bras assombris, jamais transparents (vus à travers la gaze) ; révélée : tout plein",
			function()
				local t0, f0 = P.look(0)
				local t1, f1 = P.look(1)
				T.expect(t0 == 0 and f0 < 1, "voilée : assombris")
				T.expectNear(t1, 0)
				T.expectNear(f1, 1)
				local _, fm = P.look(0.5)
				T.expect(fm > f0 and fm < f1, "fondu")
			end
		)
	end)
end
