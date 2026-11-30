-- SleeveMotion (#111) : le pan de la manche de la Mort ondule au repos, traîne quand elle glisse, suit les gestes et la
-- rotation de la caméra avec du retard, retombe quand le bras se lève ; mêmes réglages en première personne et vu d'un
-- mortel. Chaîne prise sur les vrais os de la manche droite (Shared.DeathViewmodelKeys).
return function(T, Loader)
	local L = Loader.new()
	local S = L:require("src/shared/SleeveMotion")
	local Keys = L:require("src/shared/DeathViewmodelKeys")
	local DeathRules = L:require("src/shared/DeathRules")
	local bones = {}
	for _, b in Keys.BONES do
		bones[b.name] = b
	end
	local DT = 1 / 60

	-- Cette méthode permet de créer la chaîne de la manche droite lorsqu'un test démarre.
	local function chain()
		return S.new(bones.R_Sleeve1.head, bones.R_Sleeve2.head, bones.R_Sleeve2.tail, 0)
	end

	-- Cette méthode permet de faire tourner la simulation pendant `seconds` lorsque le repère suit `frameAt(t)` ;
	-- renvoie la chaîne et les angles relevés (degrés) à chaque image.
	local function run(c, seconds: number, frameAt, t0: number?)
		local angles = {}
		local t = t0 or 0
		for _ = 1, math.floor(seconds / DT + 0.5) do
			t += DT
			S.step(c, DT, frameAt(t), t)
			table.insert(angles, math.deg(S.swing(c)))
		end
		return angles, t
	end

	-- Cette méthode permet de donner la plus grande valeur d'une liste à partir de l'indice `from`.
	local function maxFrom(list, from: number): number
		local m = -math.huge
		for i = from, #list do
			m = math.max(m, list[i])
		end
		return m
	end

	T.describe("SleeveMotion : au repos", function()
		T.it("ondule sans jamais se figer, en restant près de la pose du modèle", function()
			local c = chain()
			local angles = run(c, 12, function()
				return CFrame.identity
			end)
			local hi, lo = maxFrom(angles, 120), math.huge
			for i = 120, #angles do
				lo = math.min(lo, angles[i])
			end
			T.expect(hi > 1, string.format("manche figée (%.1f°)", hi))
			T.expect(hi < 10, string.format("ondulation trop forte (%.1f°)", hi))
			T.expect(hi - lo > 0.5, "aucune variation")
		end)
		T.it("part de la pose de repos au premier pas", function()
			local c = chain()
			S.step(c, DT, CFrame.new(5, 0, 3), 0)
			T.expectNear(S.swing(c), 0, 1e-6)
		end)
	end)

	T.describe("SleeveMotion : déplacements", function()
		local speed = DeathRules.SPEED_SHADOW
		T.it("traîne à l'opposé du déplacement, à pleine vitesse", function()
			local c = chain()
			local angles = run(c, 4, function(t)
				return CFrame.new(0, 0, -speed * t)
			end)
			local steady = angles[#angles]
			T.expect(steady > 10 and steady < 50, string.format("traîne de %.1f° à %.1f studs/s", steady, speed))
			-- le bas de l'ourlet est derrière sa place de repos (+Z : l'arrière)
			local hem = c.points :: { Vector3 }
			T.expect(hem[2].Z + speed * 4 > bones.R_Sleeve2.tail.Z, "ourlet pas en arrière")
		end)
		T.it("garde son élan à l'arrêt : le pan passe devant sa place, avec du retard, puis s'amortit", function()
			local c = chain()
			local x = 0
			run(c, 4, function(t)
				x = speed * t
				return CFrame.new(0, 0, -x)
			end)
			local stop = CFrame.new(0, 0, -x)
			local rest = stop * bones.R_Sleeve2.tail
			local crossed, ahead = nil, 0
			for i = 1, 180 do
				S.step(c, DT, stop, 4 + i * DT)
				local hem = (c.points :: { Vector3 })[2]
				-- devant sa place (-Z) : le pan continue sur sa lancée
				if crossed == nil and hem.Z < rest.Z then
					crossed = i * DT
				end
				ahead = math.max(ahead, rest.Z - hem.Z)
			end
			T.expect(
				crossed ~= nil and crossed > 0.04 and crossed < 0.6,
				string.format("repasse en %s s", tostring(crossed))
			)
			T.expect(ahead > 0.03, string.format("pas d'élan (%.3f stud)", ahead))
			T.expect(S.swing(c) < math.rad(12), "pas amorti après 3 s")
		end)
		T.it("balance le pan quand la caméra tourne vite (bras à 2 studs de l'axe)", function()
			local c = chain()
			run(c, 2, function()
				return CFrame.identity
			end)
			local angles = run(c, 0.6, function(t)
				return CFrame.Angles(0, math.min((t - 2) / 0.4, 1) * math.pi, 0) * CFrame.new(0, 0, -2)
			end, 2)
			T.expect(maxFrom(angles, 1) > 8, string.format("rotation à peine vue (%.1f°)", maxFrom(angles, 1)))
		end)
	end)

	T.describe("SleeveMotion : pesanteur et bornes", function()
		T.it("fait retomber le pan quand le bras se lève", function()
			local c = chain()
			local raised = CFrame.new(bones.R_Sleeve1.head)
				* CFrame.Angles(math.rad(70), 0, 0)
				* CFrame.new(-bones.R_Sleeve1.head)
			run(c, 4, function()
				return raised
			end)
			local points = c.points :: { Vector3 }
			local pivot = raised * bones.R_Sleeve1.head
			local hemNow = (points[2] - pivot).Unit
			local hemRigid = (raised * bones.R_Sleeve2.tail - pivot).Unit
			local down = Vector3.new(0, -1, 0)
			T.expect(hemNow:Dot(down) > hemRigid:Dot(down) + 0.05, "le pan ne retombe pas")
		end)
		T.it("repart de sa place de repos après un téléport (pas de balancement bloqué)", function()
			local c = chain()
			run(c, 1, function()
				return CFrame.identity
			end)
			S.step(c, DT, CFrame.new(30, 0, -12), 1.1)
			T.expectNear(S.swing(c), 0, 1e-6)
		end)
		T.it("reste borné et stable avec une image très longue ou un saut du repère", function()
			local c = chain()
			S.step(c, DT, CFrame.identity, 0)
			S.step(c, 2, CFrame.new(0, 0, -40), 2)
			S.step(c, DT, CFrame.new(0, 0, -40) * CFrame.Angles(0, 3, 0), 2.1)
			local a = S.swing(c)
			T.expect(a == a, "angle NaN")
			T.expect(a <= 2 * S.PARAMS.maxAngle + 1e-3, string.format("angle de %.0f°", math.deg(a)))
		end)
	end)
end
