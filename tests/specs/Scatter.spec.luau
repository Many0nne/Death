-- Placement naturel (Shared.Scatter, #159) : disque de Poisson à densité variable, déterministe, multi-classe sans
-- chevauchement, zones interdites, bruit basse fréquence.
return function(T, Loader)
	local Scatter = Loader.new():require("src/shared/Scatter")

	-- Cette méthode permet de lancer un tirage simple sur un carré de 200 studs lorsque plusieurs tests le partagent.
	local function draw(seed: number, extra: { [string]: any }?)
		local o: { [string]: any } = {
			x0 = 0,
			x1 = 200,
			z0 = 0,
			z1 = 200,
			seed = seed,
			rMin = 12,
			rMax = 30,
			spacing = function(x: number)
				return 12 + 18 * (x / 200)
			end,
		}
		for key, value in extra or {} do
			o[key] = value
		end
		return Scatter.poisson(o :: any)
	end

	T.describe("Scatter.poisson", function()
		T.it("respecte la distance minimale locale entre deux points", function()
			local points = draw(1)
			T.expect(#points > 40, #points .. " points")
			for i = 1, #points do
				for j = i + 1, #points do
					local a, b = points[i], points[j]
					local need = math.max(12 + 18 * (a.x / 200), 12 + 18 * (b.x / 200))
					local d = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
					T.expect(d >= need - 1e-6, string.format("%.1f < %.1f", d, need))
				end
			end
		end)

		T.it("est plus dense là où la distance est courte (densité variable)", function()
			local west, east = 0, 0
			for _, p in draw(2) do
				if p.x < 60 then
					west += 1
				elseif p.x > 140 then
					east += 1
				end
			end
			T.expect(west > east * 2, string.format("ouest %d, est %d", west, east))
		end)

		T.it("donne le même tirage pour la même graine, un autre pour une autre graine", function()
			local a, b, c = draw(3), draw(3), draw(4)
			T.expectEqual(#a, #b)
			for i, p in a do
				T.expect(p.x == b[i].x and p.z == b[i].z, "point " .. i)
			end
			T.expect(#a ~= #c or a[1].x ~= c[1].x, "graine ignorée")
		end)

		T.it("ne pose rien dans une zone interdite ni là où la classe est absente (clairière)", function()
			local points = draw(5, {
				blocked = function(x: number, z: number)
					return x > 80 and x < 120 and z > 80 and z < 120
				end,
				spacing = function(x: number, z: number)
					if z > 160 then
						return nil
					end
					return 14
				end,
			})
			for _, p in points do
				T.expect(not (p.x > 80 and p.x < 120 and p.z > 80 and p.z < 120), "point dans la zone interdite")
				T.expect(p.z <= 160, "point dans la clairière")
			end
		end)

		T.it("ne chevauche pas les emprises d'une classe déjà posée (multi-classe)", function()
			local trees = draw(6)
			for _, t in trees do
				t.r = 1
			end
			local rocks = draw(7, {
				others = trees,
				gap = 1,
				radius = function()
					return 3
				end,
				spacing = function()
					return 25
				end,
			})
			T.expect(#rocks > 10, #rocks .. " rochers")
			for _, r in rocks do
				for _, t in trees do
					local d = math.sqrt((r.x - t.x) ^ 2 + (r.z - t.z) ^ 2)
					T.expect(d >= 3 + 1 + 1 - 1e-6, string.format("rocher à %.1f d'un arbre", d))
				end
			end
		end)

		T.it("respecte la distance sur un domaine plus long que large", function()
			local points = Scatter.poisson({
				x0 = 0,
				x1 = 60,
				z0 = 0,
				z1 = 300,
				seed = 9,
				rMin = 12,
				rMax = 12,
				spacing = function()
					return 12
				end,
			})
			T.expect(#points > 40, #points .. " points")
			T.expect(Scatter.minDistance(points) >= 12 - 1e-6, string.format("%.2f", Scatter.minDistance(points)))
		end)

		T.it("peuple chaque îlot permis, même séparé des autres", function()
			local points = draw(8, {
				spacing = function(x: number)
					if x < 40 or x > 160 then
						return 14
					end
					return nil
				end,
			})
			local west, east = false, false
			for _, p in points do
				west = west or p.x < 40
				east = east or p.x > 160
			end
			T.expect(west and east, "un îlot sans point")
		end)
	end)

	T.describe("Scatter.noise", function()
		T.it("reste entre 0 et 1, varie lentement et dépend de la graine", function()
			local n, m = Scatter.noise(11, 60), Scatter.noise(12, 60)
			local lo, hi, jump, differs = 1, 0, 0, false
			for x = 0, 300, 3 do
				for z = 0, 300, 15 do
					local v = n(x, z)
					lo, hi = math.min(lo, v), math.max(hi, v)
					jump = math.max(jump, math.abs(n(x + 1, z) - v))
					differs = differs or math.abs(m(x, z) - v) > 0.05
				end
			end
			T.expect(lo >= 0 and hi <= 1, string.format("%.2f..%.2f", lo, hi))
			T.expect(hi - lo > 0.4, "bruit trop plat")
			T.expect(jump < 0.1, string.format("saut de %.2f en 1 stud", jump))
			T.expect(differs, "graine ignorée")
		end)
	end)
end
