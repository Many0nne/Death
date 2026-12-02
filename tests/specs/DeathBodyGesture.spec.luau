-- Coup de faux et éblouie vus d'un mortel (#150, itération 2) : le corps a ses propres poses (Shared.DeathLook.BODY_KEYS),
-- lisibles de loin pour esquiver. Les règles chiffrées sont dans tests/lib/BodyFraming.luau.
return function(T, Loader)
	local L = Loader.new()
	local B = L:require("tests/lib/BodyFraming")
	local Look = L:require("src/shared/DeathLook")
	local G = L:require("src/shared/ScytheGesture")

	-- Cette méthode permet d'échouer avec la liste des écarts (les plus forts d'abord) lorsqu'une règle n'est pas tenue.
	local function expectClean(issues, what: string)
		table.sort(issues, function(a, b)
			return a.amount > b.amount
		end)
		local lines = {}
		for k = 1, math.min(8, #issues) do
			table.insert(lines, issues[k].why)
		end
		T.expect(#issues == 0, string.format("%s : %d écart(s), dont %s", what, #issues, table.concat(lines, " ; ")))
	end

	T.describe("DeathLook : poses du corps (#150, itération 2)", function()
		T.it("remplace chaque pose clé du coup et de l'éblouie par sa pose du corps", function()
			local f = Look.swingFrame(G.WINDUP - 0.01) :: any
			T.expectEqual(f.to, "BodySwing0", "armé : pose du corps")
			f = Look.swingFrame(G.WINDUP + 0.03, false) :: any
			T.expectEqual(f.from, "BodySwing0")
			T.expectEqual(f.to, "BodySwing1")
			f = Look.swingFrame(1.0, true) :: any
			T.expectEqual(string.sub(f.to, 1, 4), "Body", "essuie : pose du corps")
			T.expectEqual((Look.dazzleFrame(0.5) :: any).to, "BodyDazzle")
			T.expectEqual((Look.swingFrame(0) :: any).from, Look.BIND, "la garde devient la pose du modèle")
		end)
		T.it("frappe du corps à vitesse constante : contact avant celui du viewmodel", function()
			T.expect(G.contact(G.BODY_SWEEP_EASE) < G.CONTACT, "contact plus tôt sur le corps")
			T.expectNear(G.sweepPath(G.contact(G.BODY_SWEEP_EASE), G.BODY_SWEEP_EASE), 1, 1e-6)
		end)
		T.it("armé lisible, frappe à hauteur du torse, mains sur le manche (règles chiffrées)", function()
			local issues = {}
			B.rules(issues)
			expectClean(issues, "corps")
		end)
	end)
end
