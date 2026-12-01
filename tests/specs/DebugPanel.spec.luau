-- DebugPanel (#66) : règles du panneau de debug (bots à créer, validation des demandes, état affiché).
return function(T, Loader)
	local loader = Loader.new()
	local DebugPanel = loader:require("src/shared/DebugPanel")
	local GameConfig = loader:require("src/shared/GameConfig")
	local Match = loader:require("src/shared/Match")
	local Role = Match.Role
	local Action = DebugPanel.Action

	T.describe("DebugPanel bots", function()
		T.it("seul en Studio : mortel face à une Mort bot et 0 à 3 mortels bots, ou Mort face à 1 à 4", function()
			local min, max = DebugPanel.botRange(Role.Mortal, 0)
			T.expectEqual(min, 0)
			T.expectEqual(max, GameConfig.MORTALS_PER_MATCH - 1)
			min, max = DebugPanel.botRange(Role.Death, 0)
			T.expectEqual(min, GameConfig.TEST_MIN_MORTALS)
			T.expectEqual(max, GameConfig.MORTALS_PER_MATCH)
		end)
		T.it("d'autres vrais joueurs prennent des places de mortel", function()
			local _, max = DebugPanel.botRange(Role.Mortal, 2)
			T.expectEqual(max, 1)
			local min
			min, max = DebugPanel.botRange(Role.Death, 1)
			T.expectEqual(min, 0)
			T.expectEqual(max, 3)
			T.expectEqual(DebugPanel.clampBots(Role.Death, 9, 0), 4)
			T.expectEqual(DebugPanel.clampBots(Role.Death, 0, 0), 1)
			T.expectEqual(DebugPanel.clampBots(Role.Mortal, 2.7, 0), 2)
		end)
		T.it("une Mort bot quand le joueur est mortel, puis les mortels", function()
			local plan = DebugPanel.plan(Role.Mortal, 2)
			T.expectEqual(#plan, 3)
			T.expectEqual(plan[1], Role.Death)
			T.expectEqual(plan[3], Role.Mortal)
			plan = DebugPanel.plan(Role.Death, 2)
			T.expectEqual(#plan, 2)
			T.expect(not table.find(plan, Role.Death), "pas de Mort bot quand le joueur est la Mort")
		end)
	end)

	T.describe("DebugPanel.parse", function()
		T.it("accepte les commandes du panneau", function()
			local play = DebugPanel.parse(Action.Play, Role.Death, 3)
			T.expectEqual(play.role, Role.Death)
			T.expectEqual(play.mortalBots, 3)
			T.expectEqual(DebugPanel.parse(Action.Stop).action, Action.Stop)
			T.expectEqual(DebugPanel.parse(Action.TimeScale, 10).scale, 10)
		end)
		T.it("refuse ce qu'un client modifié enverrait", function()
			local cases = {
				{ Action.Play, "Admin", 1 },
				{ Action.Play, Role.Mortal, -1 },
				{ Action.Play, Role.Mortal, 0 / 0 },
				{ Action.Play, Role.Mortal, "2" },
				{ Action.Play, Role.Mortal, 99 },
				{ Action.TimeScale, 1000 },
				{ Action.TimeScale, "10" },
				{ "Kick", 1 },
			}
			for _, case in cases do
				local command, err = DebugPanel.parse(case[1], case[2], case[3])
				T.expectEqual(command, nil, tostring(case[1]) .. " " .. tostring(case[2]))
				T.expect(type(err) == "string", "raison du refus")
			end
		end)
		T.it("x1 retire l'attribut DebugTimeScale", function()
			T.expectEqual(DebugPanel.timeScaleAttribute(1), nil)
			T.expectEqual(DebugPanel.timeScaleAttribute(10), 10)
		end)
	end)

	T.describe("DebugPanel.status", function()
		T.it("dit la phase, le rôle, le temps restant et la vitesse", function()
			T.expectEqual(
				DebugPanel.status(Match.Phase.Running, Role.Mortal, 125, 10),
				"En manche, mortel : 2:05 (x10)"
			)
			T.expectEqual(DebugPanel.status(Match.Phase.Running, Role.Death, 59, 1), "En manche, la Mort : 0:59")
			T.expectEqual(DebugPanel.status(Match.Phase.Ended, Role.Death, 0, 1), "Manche terminée : bilan affiché")
			T.expectEqual(DebugPanel.status(Match.Phase.Waiting, nil, nil, 30), "En attente (x30)")
		end)
	end)
end
