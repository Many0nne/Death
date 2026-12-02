-- DeathDrape (#142) : tissu au bord du regard de la Mort en première personne : capuche en haut du cadre et pans de la
-- cape sur les côtés voilée, rabattus et ouverts à la révélation, refermés devant la caméra puis dissous au voile.
return function(T, Loader)
	local L = Loader.new()
	local D = L:require("src/shared/DeathDrape")
	local F = L:require("tests/lib/ViewmodelFraming")

	-- Cette méthode permet de donner la part de l'écran (abscisses de 0 à 1, au milieu de la hauteur) que couvre un pan
	-- de la cape lorsque le test mesure où il est : le bord intérieur projeté.
	local function edgeX(angle: number): number
		local f = F.fraction(Vector3.new(math.sin(angle), 0, -math.cos(angle)))
		return if f then f.X else (if angle < 0 then -1 else 2)
	end

	-- Cette méthode permet de donner le bas du bord de la capuche à l'écran (ordonnée, 0 en haut) au milieu du cadre
	-- lorsque le test mesure ce qu'elle cache : le plus bas des lés du milieu.
	local function hoodLow(frame): number
		local low = -math.huge
		for k, piece in D.pieces(frame, 0) do
			if k <= D.HOOD.strips then
				local bottom = piece.cframe * Vector3.new(0, -piece.size.Y / 2, 0)
				local f = F.fraction(bottom)
				if f and f.X > 0.35 and f.X < 0.65 then
					low = math.max(low, f.Y)
				end
			end
		end
		return low
	end

	T.describe("DeathDrape.frame", function()
		T.it("voilée : capuche en haut du cadre, pans sur les côtés, le centre libre", function()
			local f = D.frame("Veiled", 0)
			T.expectEqual(f.hood, 1)
			T.expectEqual(f.fade, 0)
			local left, right = edgeX(f.left), edgeX(f.right)
			T.expect(left > 0 and left < 0.15, string.format("pan gauche au bord (%.2f)", left))
			T.expect(right < 1 and right > 0.85, string.format("pan droit au bord (%.2f)", right))
			local low = hoodLow(f)
			T.expect(low > 0.03 and low < 0.2, string.format("capuche en haut du cadre (bas à %.2f)", low))
			T.expect(D.visible(f))
		end)

		T.it("tous les écrans : la même lisière de cape borde le regard (16:9, 4:3, Studio)", function()
			local fov = math.rad(80)
			for _, aspect in { 1611 / 759, 16 / 9, 4 / 3 } do
				local half = math.atan(math.tan(fov / 2) * aspect)
				local rest = D.restFor(fov, aspect)
				local f = D.frame("Veiled", 0, nil, rest)
				-- part de la demi-largeur couverte par le pan, au milieu de la hauteur
				local covered = 1 - math.tan(-f.left) / math.tan(half)
				T.expect(
					covered > 0.08 and covered < 0.25,
					string.format("rapport %.2f : pan sur %.0f %% du bord", aspect, covered * 100)
				)
				T.expectNear(f.right, -f.left, 1e-9, "symétrique")
			end
			T.expectNear(D.restFor(fov, 1611 / 759), D.CAPE.rest, math.rad(1), "valeur de référence")
		end)

		T.it("révélée : plus rien au bord du regard", function()
			local f = D.frame("Revealed", 0)
			T.expect(not D.visible(f))
			T.expect(edgeX(f.left) < 0 and edgeX(f.right) > 1)
		end)

		T.it("révélation : la capuche remonte avec la main, les pans sortent par les côtés", function()
			local start = D.frame("Revealing", 0)
			T.expectEqual(start.hood, 1, "pas de saut au début")
			T.expectNear(start.left, D.frame("Veiled", 0).left, 1e-9)
			local thrown = D.frame("Revealing", 0.6)
			T.expectEqual(thrown.hood, 0, "rabattue quand la main passe par-dessus la tête")
			local done = D.frame("Revealing", 1.2)
			T.expect(edgeX(done.left) < 0 and edgeX(done.right) > 1, "pans sortis du cadre")
			T.expect(not D.visible(done), "rien à la fin : pas de saut vers la Mort révélée")
		end)

		T.it("voile : le bord gauche suit la main, la cape se ferme au centre, puis se dissout", function()
			local grabbed = D.frame("Veiling", 0.3, math.rad(-40))
			T.expectNear(grabbed.left, math.rad(-40) + D.CAPE.lead, 1e-6, "le bord est sous les doigts")
			local closed = D.frame("Veiling", D.VEIL_TIMES.closed, math.rad(2))
			T.expect(closed.left >= closed.right, "les deux bords se croisent : plus rien ne passe")
			T.expectEqual(closed.fade, 0, "tissu plein")
			-- fermée, les pans couvrent le regard jusqu'aux bords du cadre (largeur de 16:9 comprise)
			local pieces = D.pieces(closed, 0)
			local half = math.atan(math.tan(math.rad(40)) * 16 / 9)
			for _, side in { -1, 1 } do
				local far = -math.huge
				for k = D.HOOD.strips + 1, D.count() do
					local p = pieces[k].cframe.Position
					far = math.max(far, side * math.atan2(p.X, -p.Z))
				end
				T.expect(far > half, string.format("côté %d couvert jusqu'à %.0f°", side, math.deg(far)))
			end
			local dissolved = D.frame("Veiling", D.VEIL_TIMES.dissolved, math.rad(2))
			T.expectEqual(dissolved.fade, 1)
			local half = D.frame("Veiling", (D.VEIL_TIMES.dissolve + D.VEIL_TIMES.dissolved) / 2, math.rad(2))
			local low, high = 1, 0
			for _, piece in D.pieces(half, 0) do
				low = math.min(low, piece.transparency)
				high = math.max(high, piece.transparency)
			end
			T.expect(low < 0.3 and high > 0.7, "les lés partent à leur tour, pas tous ensemble")
			for _, piece in D.pieces(dissolved, 0) do
				T.expectEqual(piece.transparency, 1)
			end
			local done = D.frame("Veiling", 2, nil)
			local veiled = D.frame("Veiled", 0)
			T.expectNear(done.hood, veiled.hood, 1e-6, "pas de saut vers la Mort voilée")
			T.expectNear(done.fade, veiled.fade, 1e-6)
			T.expectNear(done.left, veiled.left, 1e-6)
		end)
	end)

	T.describe("DeathDrape.pieces", function()
		T.it("toujours le même nombre de lés, dans le même ordre", function()
			T.expectEqual(#D.pieces(D.frame("Veiled", 0), 0), D.count())
			T.expectEqual(#D.pieces(D.frame("Veiling", 0.5, 0), 1.7), D.count())
		end)

		T.it("aucun lé coupé par le plan proche de la caméra", function()
			for _, frame in { D.frame("Veiled", 0), D.frame("Veiling", D.VEIL_TIMES.closed, 0) } do
				for _, piece in D.pieces(frame, 0.4) do
					local half = piece.size / 2
					for _, x in { -half.X, half.X } do
						for _, y in { -half.Y, half.Y } do
							local c = piece.cframe * Vector3.new(x, y, 0)
							local f = F.fraction(c)
							if f and F.onScreen(f) then
								T.expect(-c.Z > F.NEAR_CUT, string.format("coin à %.2f stud", -c.Z))
							end
						end
					end
				end
			end
		end)

		T.it("le tissu ondule : un lé bouge d'un instant à l'autre", function()
			local frame = D.frame("Veiled", 0)
			local a, b = D.pieces(frame, 0), D.pieces(frame, 0.7)
			T.expect(not a[2].cframe:FuzzyEq(b[2].cframe, 1e-4))
		end)
	end)
end
