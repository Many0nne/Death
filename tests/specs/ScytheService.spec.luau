-- ScytheService : coups de faux reçus sur une manche simulée (#144) : touché décidé par le serveur (cône, portée, vue),
-- marque et poussée, agonie au 2e coup, mort par Roblox (#48), ranimé marqué, relève de 8 s interrompue si l'on bouge.
return function(T, Loader)
	local loader = Loader.new()
	local ScytheService = loader:require("src/server/ScytheService")
	local Scythe = loader:require("src/shared/Scythe")
	local SA = loader:require("src/shared/ScytheAttributes")
	local LA = loader:require("src/shared/LightAttributes")
	local Signal = loader:require("src/shared/Signal")

	-- Cette méthode permet de créer un faux participant (personnage avec racine et Humanoid) lorsque le test agit à sa
	-- place ; la racine regarde vers -Z.
	local function fakePlayer(id, name, role, position)
		local character = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.CFrame = CFrame.new(position or Vector3.zero)
		root.Parent = character
		local humanoid = Instance.new("Humanoid")
		humanoid.WalkSpeed = 16
		humanoid.Parent = character
		local player = { UserId = id, Name = name, role = role, Character = character, attributes = {} }
		-- Cette méthode permet de lire un attribut du faux participant lorsque le service le consulte.
		function player.GetAttribute(self, key)
			return self.attributes[key]
		end
		-- Cette méthode permet d'écrire un attribut du faux participant lorsque le service publie un état.
		function player.SetAttribute(self, key, value)
			self.attributes[key] = value
		end
		-- Cette méthode permet de lire la vitesse de marche du personnage lorsque le test vérifie la poussée.
		function player.speed(self)
			return self.Character:FindFirstChildOfClass("Humanoid").WalkSpeed
		end
		-- Cette méthode permet de déplacer le personnage lorsque le test simule un pas.
		function player.moveTo(self, p)
			self.Character.HumanoidRootPart.CFrame = CFrame.new(p)
		end
		return player
	end

	-- Cette méthode permet de monter un service isolé sur une manche simulée lorsqu'un test démarre ; renvoie le service
	-- et l'environnement (horloge, participants, états, messages, accidents, massages arrêtés).
	local function setup()
		local env = { now = 0, los = true, list = {}, states = {}, notices = {}, accidents = {}, stopped = {} }
		local match = {
			MortalStateChanged = Signal.new(),
			PhaseChanged = Signal.new(),
			MatchStarted = Signal.new(),
		}
		-- Cette méthode permet de changer l'état d'un mortel simulé et de prévenir les abonnés comme MatchService.
		local function set(player, to)
			local from = env.states[player.UserId]
			env.states[player.UserId] = to
			match.MortalStateChanged:Fire({ player = player, userId = player.UserId, from = from, to = to })
		end
		env.set = set
		-- Cette méthode permet de lire le rôle de manche d'un participant simulé.
		function match.getRole(_, player)
			return player.role
		end
		-- Cette méthode permet de lire l'état d'un mortel simulé.
		function match.getMortalState(_, player)
			return env.states[player.UserId]
		end
		-- Cette méthode permet d'appliquer un accident (agonie) à un mortel vivant simulé.
		function match.accident(_, player)
			if env.states[player.UserId] ~= "Alive" then
				return false, "pas vivant"
			end
			table.insert(env.accidents, player.Name)
			set(player, "Agony")
			return true
		end
		env.match = match
		local service = ScytheService.new({
			match = match,
			players = {
				GetPlayers = function()
					return env.list
				end,
			},
			agony = {
				stopMassage = function(_, player)
					table.insert(env.stopped, player.Name)
				end,
			},
			isStudio = true,
			clock = function()
				return env.now
			end,
			serverTime = function()
				return 1000 + env.now
			end,
			lineOfSight = function()
				return env.los
			end,
			connectPrompt = function(prompt, fn, began, ended)
				env[prompt] = { fn = fn, began = began, ended = ended }
			end,
			notify = function(player, text)
				table.insert(env.notices, player.Name .. " : " .. text)
			end,
			heartbeat = nil,
			log = function() end,
			warn = function() end,
		})
		service:start()

		-- Cette méthode permet d'ajouter un participant (mortel vivant ou Mort) au serveur simulé.
		function env.join(id, name, role, position)
			local player = fakePlayer(id, name, role, position)
			table.insert(env.list, player)
			if role == "Mortal" then
				env.states[id] = "Alive"
			end
			return player
		end

		-- Cette méthode permet de laisser passer le temps par pas de `dt` lorsque le test attend une échéance.
		function env.run(seconds, dt)
			local step = dt or 0.05
			local t = 0
			while t < seconds - 1e-9 do
				env.now += step
				t += step
				service:step()
			end
		end
		return service, env
	end

	-- Cette méthode permet de lire l'invite « Relever » posée sur un mortel marqué (nil sinon).
	local function helpPrompt(player)
		return player.Character.HumanoidRootPart:FindFirstChild(SA.HelpPromptName)
	end

	T.describe("ScytheService : touché", function()
		T.it("touche le mortel devant à 6 studs : marqué, poussée 2 s, massage interrompu", function()
			local service, env = setup()
			local death = env.join(1, "Mort", "Death", Vector3.new(0, 3.65, 0))
			local victim = env.join(2, "Victime", "Mortal", Vector3.new(0, 3, -6))
			T.expect(service:strike(death), "touché")
			T.expect(service:isMarked(victim), "marqué")
			T.expectEqual(victim:GetAttribute(SA.Marked), true)
			T.expectEqual(victim:GetAttribute(SA.MarkedAt), 1000)
			T.expectEqual(victim:GetAttribute(SA.Hit), Scythe.Outcome.Mark)
			T.expectEqual(victim:speed(), Scythe.BOOST_SPEED, "poussée")
			T.expectEqual(env.stopped[1], "Victime", "massage interrompu")
			env.run(1.9)
			T.expectEqual(victim:speed(), Scythe.BOOST_SPEED, "encore poussé à 1,9 s")
			env.run(0.2)
			T.expectEqual(victim:speed(), 16, "vitesse rendue à 2 s")
			T.expectEqual(victim:GetAttribute(SA.Marked), true, "toujours marqué")
		end)

		T.it("rate à 8 studs, de côté, derrière un mur ; ne frappe pas un agonisant", function()
			local service, env = setup()
			local death = env.join(1, "Mort", "Death", Vector3.new(0, 3.65, 0))
			local victim = env.join(2, "Victime", "Mortal", Vector3.new(0, 3, -8))
			T.expect(not service:strike(death), "8 studs : raté")
			victim:moveTo(Vector3.new(5, 3, -1))
			T.expect(not service:strike(death), "de côté : raté")
			victim:moveTo(Vector3.new(0, 3, -5))
			env.los = false
			T.expect(not service:strike(death), "derrière un mur : raté")
			env.los = true
			env.states[2] = "Agony"
			T.expect(not service:strike(death), "agonisant : pas frappé (il se fauche)")
			T.expect(not service:isMarked(victim), "jamais marqué")
		end)

		T.it("touche le plus proche, pas celui caché derrière un mur", function()
			local service, env = setup()
			local death = env.join(1, "Mort", "Death", Vector3.new(0, 3.65, 0))
			local near = env.join(2, "Proche", "Mortal", Vector3.new(0, 3, -3))
			local far = env.join(3, "Loin", "Mortal", Vector3.new(0, 3, -6))
			T.expect(service:strike(death))
			T.expect(service:isMarked(near) and not service:isMarked(far), "le plus proche")
		end)

		T.it("2e coup sur un marqué : agonie (accident), présentée comme une chute", function()
			local service, env = setup()
			local death = env.join(1, "Mort", "Death", Vector3.new(0, 3.65, 0))
			local victim = env.join(2, "Victime", "Mortal", Vector3.new(0, 3, -4))
			service:strike(death)
			env.now += 3
			T.expect(service:strike(death), "2e coup touché")
			T.expectEqual(env.accidents[1], "Victime")
			T.expectEqual(env.states[2], "Agony")
			T.expectEqual(victim:GetAttribute(SA.Hit), Scythe.Outcome.Down)
			T.expectEqual(victim:GetAttribute(SA.HitAt), 1003)
			T.expectEqual(helpPrompt(victim):GetAttribute(LA.PromptAvailable), true, "pas encore relu")
			env.run(0.05)
			T.expectEqual(helpPrompt(victim):GetAttribute(LA.PromptAvailable), false, "pas de relève à terre")
		end)

		T.it("mort par Roblox (#48) : compte comme un coup, sans trébucher", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal")
			T.expectEqual(service:hit(victim, true), Scythe.Outcome.Mark)
			T.expect(service:isMarked(victim), "marqué")
			T.expectEqual(victim:GetAttribute(SA.Hit), nil, "pas de geste")
			T.expectEqual(victim:speed(), 16, "pas de poussée")
			T.expectEqual(service:hit(victim, true), Scythe.Outcome.Down)
			T.expectEqual(env.states[2], "Agony")
		end)
	end)

	T.describe("ScytheService : ranimé et fin", function()
		T.it("sauvé pendant la poussée : sa vitesse de mortel lui est rendue", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal")
			service:mark(victim)
			T.expectEqual(victim:speed(), Scythe.BOOST_SPEED)
			env.set(victim, "Saved")
			T.expectEqual(victim:speed(), 16, "poussée retirée")
			env.run(3)
			T.expectEqual(victim:speed(), 16)
		end)

		T.it("un ranimé reste marqué ; mort ou sauvé, il ne l'est plus", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal")
			env.set(victim, "Agony")
			env.set(victim, "Alive")
			T.expect(service:isMarked(victim), "ranimé : marqué")
			T.expectEqual(victim:GetAttribute(SA.Hit), nil, "sans geste")
			T.expect(helpPrompt(victim) ~= nil, "relevable")
			env.set(victim, "Dead")
			T.expect(not service:isMarked(victim), "mort : plus marqué")
			T.expectEqual(victim:GetAttribute(SA.Marked), nil)
			T.expectEqual(helpPrompt(victim), nil, "invite retirée")
		end)

		T.it("fin de manche : tout est effacé", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal")
			service:mark(victim)
			env.match.PhaseChanged:Fire("Ended")
			T.expect(not service:isMarked(victim))
			T.expectEqual(victim:speed(), 16, "poussée retirée")
		end)

		T.it("DebugMark : true marque, false relève", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal")
			victim:SetAttribute(SA.DebugMark, true)
			env.run(0.05)
			T.expect(service:isMarked(victim), "marqué")
			T.expectEqual(victim:GetAttribute(SA.DebugMark), nil, "commande lue")
			victim:SetAttribute(SA.DebugMark, false)
			env.run(0.05)
			T.expect(not service:isMarked(victim), "relevé")
		end)
	end)

	T.describe("ScytheService : relever", function()
		T.it("un autre mortel à côté tient 8 s : relevé ; seul, on reste marqué", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal", Vector3.new(0, 3, 0))
			local friend = env.join(3, "Ami", "Mortal", Vector3.new(3, 3, 0))
			service:mark(victim)
			env.run(2.1)
			local prompt = helpPrompt(victim)
			T.expectEqual(prompt.HoldDuration, Scythe.HELP_TIME)
			T.expectEqual(prompt:GetAttribute(LA.PromptRole), "Mortal")
			-- seul : le marqué ne peut pas se relever lui-même
			env[prompt].began(victim)
			env.now += 8
			env[prompt].fn(victim)
			T.expect(service:isMarked(victim), "seul : marqué")
			env[prompt].began(friend)
			env.run(7.9, 0.1)
			T.expect(service.helps[prompt] and service.helps[prompt][friend] ~= nil, "relève en cours")
			env.run(0.1, 0.1)
			-- Roblox envoie la fin du maintien avant le déclenchement (constaté dans Studio)
			env[prompt].ended(friend)
			env.run(0.05)
			env[prompt].fn(friend)
			T.expect(not service:isMarked(victim), "relevé en 8 s")
			T.expectEqual(victim:GetAttribute(SA.Marked), nil)
		end)

		T.it("deux mortels relèvent le même marqué : le premier qui finit le relève", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal", Vector3.new(0, 3, 0))
			local a = env.join(3, "A", "Mortal", Vector3.new(3, 3, 0))
			local b = env.join(4, "B", "Mortal", Vector3.new(-3, 3, 0))
			service:mark(victim)
			local prompt = helpPrompt(victim)
			env[prompt].began(a)
			env.run(1, 0.1)
			env[prompt].began(b)
			env.run(7, 0.1)
			env[prompt].ended(a)
			env[prompt].fn(a)
			T.expect(not service:isMarked(victim), "relevé par A malgré le maintien de B")
		end)

		T.it("celui qui relève bouge : son maintien seul est perdu", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal", Vector3.new(0, 3, 0))
			local a = env.join(3, "A", "Mortal", Vector3.new(3, 3, 0))
			local b = env.join(4, "B", "Mortal", Vector3.new(-3, 3, 0))
			service:mark(victim)
			local prompt = helpPrompt(victim)
			env[prompt].began(a)
			env[prompt].began(b)
			env.run(2, 0.1)
			a:moveTo(Vector3.new(3, 3, 3))
			env.run(0.1, 0.1)
			T.expectEqual(service.helps[prompt][a], nil, "A lâché")
			T.expect(service.helps[prompt][b] ~= nil, "B tient toujours")
			T.expectEqual(prompt:GetAttribute(LA.PromptAvailable), true, "l'invite reste offerte")
			env.run(6, 0.1)
			env[prompt].fn(b)
			T.expect(not service:isMarked(victim), "relevé par B")
		end)

		T.it("interrompue si l'un bouge ; refusée trop tôt", function()
			local service, env = setup()
			local victim = env.join(2, "Victime", "Mortal", Vector3.new(0, 3, 0))
			local friend = env.join(3, "Ami", "Mortal", Vector3.new(3, 3, 0))
			service:mark(victim)
			local prompt = helpPrompt(victim)
			env[prompt].began(friend)
			env.run(3, 0.1)
			victim:moveTo(Vector3.new(0, 3, 2))
			env.run(0.1, 0.1)
			T.expectEqual(service.helps[prompt], nil, "relève lâchée")
			T.expectEqual(prompt:GetAttribute(LA.PromptAvailable), false, "invite cachée un instant")
			T.expect(string.find(env.notices[1] or "", "interrompue", 1, true) ~= nil, "annoncé")
			env.run(1, 0.1)
			T.expectEqual(prompt:GetAttribute(LA.PromptAvailable), true, "de nouveau relevable")
			env[prompt].fn(friend)
			T.expect(service:isMarked(victim), "pas relevé")
			env[prompt].began(friend)
			env.run(5, 0.1)
			env[prompt].fn(friend)
			T.expect(service:isMarked(victim), "5 s : trop tôt")
			-- lâché sans déclenchement : oublié peu après, un déclenchement tardif est refusé
			env[prompt].began(friend)
			env.run(8, 0.1)
			env[prompt].ended(friend)
			env.run(1, 0.1)
			T.expectEqual(service.helps[prompt], nil, "maintien lâché oublié")
			env[prompt].fn(friend)
			T.expect(service:isMarked(victim), "déclenchement tardif refusé")
		end)
	end)
end
