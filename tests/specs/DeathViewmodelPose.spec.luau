-- DeathViewmodelPose (#74) : choix de l'état d'après les événements, poses et cadrage des mains et de la faux de la
-- Mort en première personne (un clone du maillage des mains par main montrée, faux tournée et glissée sur son
-- manche), manches d'ombre, rendu selon la lumière. Les règles de cadrage sont dans tests/lib/ViewmodelFraming.luau
-- (partagées avec le script de calage des poses) ; chaque règle doit relever zéro écart.
return function(T, Loader)
	local L = Loader.new()
	local P = L:require("src/shared/DeathViewmodelPose")
	local M = L:require("src/shared/ViewmodelMotion")
	local GameConfig = L:require("src/shared/GameConfig")
	local HudLayout = L:require("src/shared/HudLayout")
	local F = L:require("tests/lib/ViewmodelFraming")
	local State = P.State
	-- Flottement à t = 0 (les deux mains ont des phases différentes) : écart toléré sur une position imposée à l'écran
	local FLOAT_SLACK = 0.03
	local base = { t = 0, moving = 0 }

	-- Cette méthode permet d'exiger qu'une règle de cadrage ne relève aucun écart lorsqu'un test la contrôle (les
	-- premiers écarts sont cités).
	local function expectClean(issues, label: string)
		if #issues == 0 then
			return
		end
		local lines = {}
		for i = 1, math.min(#issues, 6) do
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
			T.expectEqual(P.REAP_TIME, 4)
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
		T.it(
			"ne pose rien sur les panneaux du HUD, cache les mains non montrées, couvre le bout ouvert des avant-bras",
			function()
				local issues = {}
				for _, sample in F.samples() do
					local sub = {}
					F.common(sample.frames, sub, sample.pulling)
					for _, issue in sub do
						issue.why = sample.label .. " : " .. issue.why
						table.insert(issues, issue)
					end
				end
				expectClean(issues, "règles communes")
			end
		)
		T.it("cadre le repos : griffes en bas à gauche, manche à droite, centre libre, manches par le bas", function()
			local issues = {}
			F.rest(P.frames(State.Rest, base), issues)
			expectClean(issues, "repos")
		end)
		T.it("fait s'abattre la faux devant le centre au fauchage, puis remonter", function()
			local issues = {}
			F.reap(issues)
			expectClean(issues, "fauchage")
		end)
		T.it("tient le manche à deux mains pendant la lutte, lame crochetée devant, recul visible", function()
			local issues = {}
			F.pull(issues)
			expectClean(issues, "traction")
		end)
	end)

	-- Cette méthode permet de savoir si un point est dans un ellipsoïde de manche lorsque son raccord à l'épaule est
	-- contrôlé.
	local function inside(part, point: Vector3): boolean
		local l = part.frame:PointToObjectSpace(point)
		local r = part.size / 2
		return (l.X / r.X) ^ 2 + (l.Y / r.Y) ^ 2 + (l.Z / r.Z) ^ 2 <= 1
	end

	T.describe("DeathViewmodelPose : manches d'ombre", function()
		local cuff = P.cuff(P.REST.right, "right")
		local shoulder = P.SLEEVES.right.shoulder
		local parts = P.sleeveParts(cuff, shoulder)
		T.it(
			"donne un ourlet puis des ellipsoïdes, tous opaques (rien de clair entre la main et la manche)",
			function()
				T.expectEqual(#parts, P.SLEEVE.count + 1)
				for i = 1, #parts do
					T.expectEqual(parts[i].transparency, 0)
				end
			end
		)
		T.it("couvre l'avant-bras depuis le poignet même, dans tous les états", function()
			T.expectEqual(F.STUMP.from, 0)
			T.expect(F.stumpCover(parts, cuff.Position) >= F.STUMP.radius, "poignet découvert")
		end)
		T.it("relève le repli d'une manche en épingle", function()
			-- épaule derrière le coude, dans le prolongement inverse de l'avant-bras : deux branches en V
			local hairpin = cuff.Position + cuff.LookVector * 0.4 + Vector3.new(0, -2, 0)
			local _, turn = F.sleeveFold(cuff, hairpin)
			T.expect(turn > F.MAX_FOLD, string.format("épingle non relevée (%.0f degrés)", turn))
			local _, rest = F.sleeveFold(cuff, shoulder)
			T.expect(rest <= F.MAX_FOLD, string.format("repos replié de %.0f degrés", rest))
		end)
		T.it("part du poignet le long de l'avant-bras et finit à l'épaule", function()
			T.expect((parts[1].frame.Position - cuff.Position).Magnitude < 0.1, "bout loin du poignet")
			T.expect(parts[2].frame.LookVector:Dot(cuff.LookVector) > 0.7, "manche qui ne suit pas l'avant-bras")
			T.expect(inside(parts[#parts], shoulder), "manche qui n'atteint pas l'épaule")
		end)
		T.it("s'élargit du poignet à l'épaule, et les ellipsoïdes se chevauchent", function()
			for i = 3, #parts do
				T.expect(parts[i].size.X >= parts[i - 1].size.X, "manche qui s'affine vers l'épaule")
				local gap = (parts[i].frame.Position - parts[i - 1].frame.Position).Magnitude
				T.expect(gap < parts[i].size.Z / 2, "ellipsoïdes disjoints")
			end
		end)
		T.it("suit la main tendue depuis la même épaule", function()
			local f = P.frames(State.Reach, { t = 0, moving = 0, target = Vector3.new(0, 0, -1) })
			local sleeves = P.sleeves(f)
			T.expect(inside(sleeves.left[#sleeves.left], P.SLEEVES.left.shoulder), "épaule déplacée")
			T.expect((sleeves.left[1].frame.Position - f.leftCuff.Position).Magnitude < 0.1, "manche détachée")
		end)
		T.it("suit la main gauche sur le manche pendant la lutte", function()
			local f = P.frames(State.Pull, { t = 0, moving = 0, pull = 0.5 })
			T.expect((f.leftCuff.Position - P.cuff(f.left, "left").Position).Magnitude < 1e-6, "manche détachée")
		end)
	end)

	T.describe("DeathViewmodelPose : repos", function()
		local f = P.frames(State.Rest, base)
		T.it("fait du groupe faux le clone droit tourné et glissé sur l'axe du manche", function()
			local onAxis = P.SCYTHE_AXIS.point + P.SCYTHE_AXIS.direction * 1.5
			local shifted = P.SCYTHE_AXIS.direction * P.REST.slide
			T.expectNear(((f.right * (onAxis + shifted)) - (f.scythe * onAxis)).Magnitude, 0, 1e-5)
			T.expect((P.twist(P.REST.twist) * Vector3.new(-1, 0, 0)).Z > 0.9, "lame vers l'arrière au repos")
		end)
	end)

	T.describe("DeathViewmodelPose.frames : états", function()
		T.it("amène les griffes vers une cible au centre, sous le centre", function()
			local f = P.frames(State.Reach, { t = 0, moving = 0, target = Vector3.new(0, 0, -1) })
			local claw = M.project(P.claw(f.left), P.FOV, P.ASPECT)
			T.expect(claw ~= nil and claw.Y <= P.REACH.maxY + FLOAT_SLACK, "griffes au-dessus de leur zone")
			local rest = M.project(P.claw(P.frames(State.Rest, base).left), P.FOV, P.ASPECT)
			T.expect(claw.X > rest.X + 0.2, "main pas tendue")
		end)
		T.it("garde les griffes dans leur zone même vers une cible de côté ou derrière", function()
			for _, dir in { Vector3.new(1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(-1, 1, -0.1), Vector3.zero } do
				local f = P.frames(State.Reach, { t = 0, moving = 0, target = dir })
				local s = M.project(P.claw(f.left), P.FOV, P.ASPECT)
				local r = P.REACH
				T.expect(
					s ~= nil
						and s.X >= r.minX - FLOAT_SLACK
						and s.X <= r.maxX + FLOAT_SLACK
						and s.Y >= r.minY - FLOAT_SLACK
						and s.Y <= r.maxY + FLOAT_SLACK,
					"hors zone"
				)
			end
		end)
		T.it("ne bouge que la main gauche pour se tendre", function()
			local f = P.frames(State.Reach, { t = 0, moving = 0, target = Vector3.new(0, 0, -1) })
			local rest = P.frames(State.Rest, base)
			T.expectNear((f.right.Position - rest.right.Position).Magnitude, 0, 1e-6)
			T.expect((f.left.Position - rest.left.Position).Magnitude > 0.2, "main gauche immobile")
		end)
		T.it("pousse la main gauche au milieu du souffle et la ramène à la fin", function()
			local mid = P.frames(State.Blow, { t = 0, moving = 0, blowAge = P.BLOW_TIME / 2 })
			local done = P.frames(State.Blow, { t = 0, moving = 0, blowAge = P.BLOW_TIME })
			local rest = P.frames(State.Rest, base)
			T.expect((P.claw(mid.left) - P.claw(rest.left)).Magnitude > 0.35, "geste trop faible")
			T.expectNear((done.left.Position - rest.left.Position).Magnitude, 0, 1e-6)
			T.expectNear((done.right.Position - rest.right.Position).Magnitude, 0, 1e-6)
		end)
		T.it("part du repos au début du fauchage", function()
			local start = P.frames(State.Reap, { t = 0, moving = 0, progress = 0 })
			local rest = P.frames(State.Rest, base)
			T.expectNear((start.scythe.Position - rest.scythe.Position).Magnitude, 0, 1e-6)
		end)
		T.it("tire par saccades lentes : recul de 0 à 1 sur la période, sans à-coup", function()
			local period = P.PULL.tug.period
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
		T.it("tremble pendant la lutte, peu", function()
			local a = P.frames(State.Pull, { t = 0.1, moving = 0, pull = 0.5 })
			local b = P.frames(State.Pull, { t = 0.11, moving = 0, pull = 0.5 })
			local d = (a.right.Position - b.right.Position).Magnitude
			T.expect(d > 0.001 and d < 0.08, string.format("tremblement de %.3f", d))
		end)
	end)

	T.describe("DeathViewmodelPose.look", function()
		T.it("voile et allège dans l'ombre, rend tout à la lumière", function()
			local t0, f0 = P.look(0)
			local t1, f1, s1 = P.look(1)
			T.expect(t0 > 0 and f0 < 1, "ombre : discrète")
			T.expectNear(t1, 0)
			T.expectNear(f1, 1)
			T.expectNear(s1, 0)
			local tm = P.look(0.5)
			T.expect(tm > t1 and tm < t0, "fondu")
		end)
		T.it("rend les manches moins lisibles que les mains dans l'ombre", function()
			local t0, _, s0 = P.look(0)
			T.expect(s0 > t0, "manche plus lisible que la main dans l'ombre")
		end)
	end)
end
