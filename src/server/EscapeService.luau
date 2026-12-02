-- Objectif de fuite (#7), abonné aux événements de Server.MatchService (son API n'est pas modifiée) :
-- - MatchStarted : clés posées au hasard sur les ancrages KeySpot (Shared.Escape.drawObjectiveSpots : 150 studs entre
--   deux clés, loin du bord et du véhicule, #159), une ProximityPrompt par clé ;
-- - toutes les clés trouvées : la voiture du garage propose « Démarrer » (action maintenue) ;
-- - voiture démarrée : la porte du garage s'ouvre, une balise marque la sortie, et un mortel vivant qui l'atteint est
--   sauvé (MatchService:save) ;
-- - fin de manche : actions coupées, état figé pendant l'affichage du résultat ;
-- - retour à l'attente (fin ou annulation) : clés retirées, voiture et porte remises en place, après le renvoi des
--   joueurs dans la zone d'attente (Server.MatchSpawner est abonné avant).
-- État répliqué pour le HUD (#9) sur ReplicatedStorage : MatchAttributes.KeysFound, KeysNeeded, CarStarted.
-- Participants : `MatchService:roster()` (joueurs et faux joueurs de debug, #63), si bien qu'un bot mortel est sauvé
-- à la sortie et que DebugEscape se pose aussi sur un mannequin. `start` renvoie une API de lecture et d'action pour
-- les bots qui jouent (Server.BotDriver, #66), soumise aux mêmes règles que les actions en jeu.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Escape = require(Shared.Escape)
local GameConfig = require(Shared.GameConfig)
local LightAttributes = require(Shared.LightAttributes)
local MapTags = require(Shared.MapTags)
local Match = require(Shared.Match)
local MatchAttributes = require(Shared.MatchAttributes)

local A = MatchAttributes
local LA = LightAttributes
local EscapeService = {}

-- Intervalle de surveillance de la sortie, en secondes (inutile de tester à chaque frame)
local EXIT_CHECK_INTERVAL = 0.1
-- Hauteur de la zone de sortie au-dessus du sol : la racine d'un personnage debout est à ≈ 3 studs
local EXIT_HEIGHT = 6
local KEY_COLOR = Color3.fromRGB(200, 170, 60)
local EXIT_COLOR = Color3.fromRGB(90, 200, 110)

-- Cette méthode permet de trouver la première pièce taguée sous la maison lorsque le service démarre (sortie,
-- voiture, porte du garage).
local function findTagged(house: Instance, tag: string): Instance?
	for _, d in house:GetDescendants() do
		if d:HasTag(tag) then
			return d
		end
	end
	return nil
end

-- Cette méthode permet de créer une action maintenue (ProximityPrompt) lorsque l'on propose de ramasser une clé ou
-- de démarrer la voiture ; `lineOfSight` : l'action n'est pas proposée à travers un mur (clés près d'une cloison).
local function makePrompt(
	parent: Instance,
	objectText: string,
	actionText: string,
	hold: number,
	lineOfSight: boolean
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	-- Enabled reste à false : le client décide (Shared.PromptVisibility), le serveur n'y touche plus (#18, #19)
	prompt.Enabled = false
	prompt:SetAttribute(LA.PromptRole, Match.Role.Mortal)
	prompt:SetAttribute(LA.PromptState, Match.MortalState.Alive)
	prompt:SetAttribute(LA.PromptAvailable, true)
	prompt:AddTag(LA.PromptTag)
	prompt.ObjectText = objectText
	prompt.ActionText = actionText
	prompt.HoldDuration = hold
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = lineOfSight
	prompt.Parent = parent
	return prompt
end

-- Cette méthode permet de lire la limite du terrain (faces intérieures des murs invisibles du dossier « Bounds » de la
-- carte construite) lorsque l'on écarte les emplacements trop près du bord ; nil sans limite.
local function boundsOf(house: Instance): { x0: number, x1: number, z0: number, z1: number }?
	local folder = house:FindFirstChild("Bounds")
	if not folder then
		return nil
	end
	local b = { x0 = -math.huge, x1 = math.huge, z0 = -math.huge, z1 = math.huge }
	for _, name in { "West", "East", "South", "North" } do
		local part = folder:FindFirstChild("Boundary" .. name) :: BasePart?
		if not part then
			return nil
		end
		local half = part.Size / 2
		if name == "West" then
			b.x0 = part.Position.X + half.X
		elseif name == "East" then
			b.x1 = part.Position.X - half.X
		elseif name == "South" then
			b.z0 = part.Position.Z + half.Z
		else
			b.z1 = part.Position.Z - half.Z
		end
	end
	return b
end

-- Cette méthode permet de brancher l'objectif de fuite sur le service de manche lorsque le serveur démarre ; `house`
-- est le modèle construit par Server.HouseBuilder (KeySpot, EscapeCar, Exit, GarageDoor) ; renvoie l'API des bots.
function EscapeService.start(matchService, house: Instance)
	local roster = matchService:roster()
	local exit = findTagged(house, MapTags.Exit) :: BasePart
	local car = findTagged(house, MapTags.EscapeCar) :: Model
	local garageDoor = findTagged(house, MapTags.GarageDoor) :: BasePart?
	assert(exit and car and car.PrimaryPart, "carte sans sortie ou sans véhicule tagué")
	local spots: { [string]: BasePart } = {}
	local spotList: { Escape.PlacedSpot } = {}
	for _, d in house:GetDescendants() do
		if d:IsA("BasePart") and d:HasTag(MapTags.KeySpot) then
			local id = d:GetAttribute(MapTags.Attributes.AnchorId)
			spots[id] = d
			table.insert(
				spotList,
				{ id = id, room = d:GetAttribute(MapTags.Attributes.RoomId), x = d.Position.X, z = d.Position.Z }
			)
		end
	end
	local drawRules: Escape.DrawRules = {
		spacing = GameConfig.OBJECTIVE_SPACING,
		edge = GameConfig.OBJECTIVE_EDGE,
		bounds = boundsOf(house),
		car = { x = car.PrimaryPart.Position.X, z = car.PrimaryPart.Position.Z },
		carDistance = GameConfig.OBJECTIVE_CAR_DISTANCE,
	}
	local doorState = garageDoor and { transparency = garageDoor.Transparency, canCollide = garageDoor.CanCollide }

	local rng = Random.new()
	local objective = nil -- Escape de la manche en cours
	local keyParts: { [string]: BasePart } = {}
	-- Le véhicule est large (12 à 14 studs) : son action se voit de tout le tour, sans ligne de vue vers le centre
	-- Camionnette de la ferme (caisse « Cargo »), voiture de la maison v1
	local carName = if car:FindFirstChild("Cargo") then "Camionnette" else "Voiture"
	local carPrompt = makePrompt(car.PrimaryPart, carName, "Démarrer", GameConfig.CAR_START_DURATION, false)
	carPrompt:SetAttribute(LA.PromptAvailable, false)
	local beacon: BasePart? = nil
	local exitClock = 0

	-- Cette méthode permet de savoir si l'objectif accepte des actions lorsqu'un joueur agit ou que la sortie est
	-- surveillée : manche en cours seulement (pendant le résultat, l'état est figé).
	local function active(): boolean
		return objective ~= nil and matchService:getPhase() == Match.Phase.Running
	end

	-- Cette méthode permet de répliquer l'état de l'objectif lorsqu'il change (nil en attente).
	local function publish()
		ReplicatedStorage:SetAttribute(A.KeysFound, objective and objective.keysFound)
		ReplicatedStorage:SetAttribute(A.KeysNeeded, objective and objective.keysNeeded)
		ReplicatedStorage:SetAttribute(A.CarStarted, objective and objective.carStarted)
	end

	-- Cette méthode permet de savoir si un joueur peut agir sur l'objectif lorsqu'il déclenche une action.
	local function canAct(player): boolean
		return Escape.canAct(matchService:getRole(player), matchService:getMortalState(player))
	end

	-- Cette méthode permet d'ouvrir la sortie lorsque la voiture démarre : porte du garage ouverte, balise verte au
	-- sol sur la sortie.
	local function openExit()
		if garageDoor then
			garageDoor.Transparency = 1
			garageDoor.CanCollide = false
		end
		local marker = Instance.new("Part")
		marker.Name = "ExitBeacon"
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanTouch = false
		marker.CanQuery = false
		marker.CastShadow = false
		marker.Material = Enum.Material.Neon
		marker.Color = EXIT_COLOR
		marker.Transparency = 0.4
		marker.Size = Vector3.new(GameConfig.EXIT_RADIUS * 2, 0.1, GameConfig.EXIT_RADIUS * 2)
		marker.CFrame = CFrame.new(exit.Position.X, exit.Position.Y - exit.Size.Y / 2 + 0.05, exit.Position.Z)
		marker.Parent = exit.Parent
		beacon = marker
	end

	-- Cette méthode permet de ramasser une clé pour le groupe lorsqu'un mortel vivant termine l'action ; la dernière
	-- clé rend la voiture démarrable. Renvoie (true) ou (false, raison).
	local function collect(player, spotId: string): (boolean, string?)
		if not active() then
			return false, "aucune manche en cours"
		end
		if not canAct(player) then
			return false, "seul un mortel vivant peut ramasser une clé"
		end
		local ok, err = objective:collectKey(spotId)
		if not ok then
			return false, err
		end
		local part = keyParts[spotId]
		keyParts[spotId] = nil
		if part then
			part:Destroy()
		end
		carPrompt:SetAttribute(LA.PromptAvailable, objective:canStartCar())
		publish()
		print(
			string.format(
				"[Fuite] %s a trouvé une clé (%d/%d)",
				player.Name,
				objective.keysFound,
				objective.keysNeeded
			)
		)
		return true
	end

	-- Cette méthode permet de démarrer la voiture lorsqu'un mortel vivant termine l'action, toutes clés trouvées ;
	-- renvoie (true) ou (false, raison).
	local function startCar(player): (boolean, string?)
		if not active() then
			return false, "aucune manche en cours"
		end
		if not canAct(player) then
			return false, "seul un mortel vivant peut démarrer : " .. string.lower(carName)
		end
		local ok, err = objective:startCar()
		if not ok then
			return false, err
		end
		carPrompt:SetAttribute(LA.PromptAvailable, false)
		openExit()
		publish()
		print(string.format("[Fuite] %s a démarré : %s, sortie ouverte", player.Name, string.lower(carName)))
		return true
	end

	-- Cette méthode permet de retirer l'objectif lorsque la manche revient à l'attente (fin ou annulation) ou qu'une
	-- nouvelle commence (idempotent) : clés, balise, porte et action de la voiture remises à l'état de départ.
	local function reset()
		objective = nil
		for _, part in keyParts do
			part:Destroy()
		end
		keyParts = {}
		carPrompt:SetAttribute(LA.PromptAvailable, false)
		if beacon then
			beacon:Destroy()
			beacon = nil
		end
		if garageDoor and doorState then
			garageDoor.Transparency = doorState.transparency
			garageDoor.CanCollide = doorState.canCollide
		end
		publish()
	end

	-- Cette méthode permet de couper les actions lorsque la manche se termine : clés et voiture restent visibles
	-- pendant le résultat, mais plus rien ne se déclenche.
	local function freeze()
		carPrompt:SetAttribute(LA.PromptAvailable, false)
		for _, part in keyParts do
			local prompt = part:FindFirstChildOfClass("ProximityPrompt")
			if prompt then
				prompt:SetAttribute(LA.PromptAvailable, false)
			end
		end
	end

	-- Cette méthode permet de poser une clé sur un emplacement lorsque la manche démarre : petit bloc doré, action
	-- « Ramasser » maintenue, proposée seulement en vue de la clé.
	local function placeKey(spotId: string)
		local spot = spots[spotId]
		local key = Instance.new("Part")
		key.Name = "Keys"
		key.Anchored = true
		key.CanCollide = false
		key.Material = Enum.Material.Metal
		key.Color = KEY_COLOR
		key.Size = Vector3.new(0.8, 0.3, 0.5)
		-- Posée sur l'ancrage (et non dedans) : l'ancrage, détectable par les rayons, masquerait la clé à la ligne de vue
		key.CFrame = CFrame.new(spot.Position.X, spot.Position.Y + spot.Size.Y / 2 + 0.15, spot.Position.Z)
		key:SetAttribute(MapTags.Attributes.AnchorId, spotId)
		local prompt = makePrompt(key, "Clés", "Ramasser", GameConfig.KEY_PICKUP_DURATION, true)
		prompt.Triggered:Connect(function(player)
			local ok, err = collect(player, spotId)
			if not ok then
				warn("[Fuite] clé refusée pour " .. player.Name .. " : " .. tostring(err))
			end
		end)
		key.Parent = spot.Parent
		keyParts[spotId] = key
	end

	carPrompt.Triggered:Connect(function(player)
		local ok, err = startCar(player)
		if not ok then
			warn("[Fuite] démarrage refusé pour " .. player.Name .. " : " .. tostring(err))
		end
	end)

	matchService.MatchStarted:Connect(function()
		reset()
		-- Un abonné précédent (MatchSpawner) a pu annuler la manche : rien à poser
		if matchService:getPhase() ~= Match.Phase.Running then
			return
		end
		local chosen = Escape.drawObjectiveSpots(spotList, GameConfig.ESCAPE_KEY_COUNT, function(n)
			return rng:NextInteger(1, n)
		end, drawRules)
		if #chosen < GameConfig.ESCAPE_KEY_COUNT then
			warn(
				string.format("[Fuite] %d emplacement(s) de clés pour %d clés", #chosen, GameConfig.ESCAPE_KEY_COUNT)
			)
		end
		objective = Escape.new(chosen)
		for _, spotId in chosen do
			placeKey(spotId)
		end
		-- Sans clé à trouver (carte sans emplacement), la voiture est démarrable tout de suite
		carPrompt:SetAttribute(LA.PromptAvailable, objective:canStartCar())
		publish()
		print("[Fuite] clés posées : " .. table.concat(chosen, ", "))
	end)
	-- Une annulation passe aussi par PhaseChanged(Waiting) (MatchService:stopMatch)
	matchService.PhaseChanged:Connect(function(phase)
		if phase == Match.Phase.Waiting then
			reset()
		elseif phase == Match.Phase.Ended then
			freeze()
		end
	end)

	-- Surveillance de la sortie : un mortel vivant debout dessus, objectif rempli, est sauvé
	RunService.Heartbeat:Connect(function(dt)
		exitClock += dt
		if exitClock < EXIT_CHECK_INTERVAL then
			return
		end
		exitClock = 0
		if not (active() and objective:isComplete()) then
			return
		end
		local floor = exit.Position - Vector3.new(0, exit.Size.Y / 2, 0)
		for _, player in roster:GetPlayers() do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if
				root
				and root:IsA("BasePart")
				and objective:canEscape(matchService:getRole(player), matchService:getMortalState(player))
				and Escape.isAtExit(root.Position, floor, GameConfig.EXIT_RADIUS, EXIT_HEIGHT)
			then
				local ok, err = matchService:save(player)
				if ok then
					print("[Fuite] " .. player.Name .. " est sauvé")
				else
					warn("[Fuite] sauvetage refusé pour " .. player.Name .. " : " .. tostring(err))
				end
				-- La sauvegarde peut terminer la manche : plus personne n'est sauvé pendant le résultat
				if not active() then
					return
				end
			end
		end
	end)

	-- Debug (Studio) : DebugEscape = "Key" ou "Car" sur un joueur agit comme si ce joueur avait terminé l'action
	if RunService:IsStudio() then
		-- Cette méthode permet d'exécuter une commande DebugEscape lorsqu'elle est posée sur un joueur.
		local function onDebug(player)
			local value = player:GetAttribute(A.DebugEscape)
			if value == nil then
				return
			end
			player:SetAttribute(A.DebugEscape, nil)
			local ok, err
			if value == "Key" then
				local remaining = next(keyParts)
				if remaining then
					ok, err = collect(player, remaining)
				else
					ok, err = false, "aucune clé restante"
				end
			elseif value == "Car" then
				ok, err = startCar(player)
			else
				ok, err = false, "commande inconnue " .. tostring(value)
			end
			if not ok then
				warn("[Fuite] DebugEscape " .. tostring(value) .. " refusé : " .. tostring(err))
			end
		end
		-- Cette méthode permet d'écouter DebugEscape sur un participant lorsqu'il rejoint le serveur ; AttributeChanged
		-- filtré par nom, qu'un bot a aussi (pas GetAttributeChangedSignal).
		local function watch(player)
			player.AttributeChanged:Connect(function(name)
				if name == A.DebugEscape then
					onDebug(player)
				end
			end)
		end
		for _, player in roster:GetPlayers() do
			watch(player)
		end
		roster.PlayerAdded:Connect(watch)
	end

	publish()

	-- API des bots qui jouent (#66) : ce qu'un mortel verrait (clés posées, voiture, sortie) et les actions en jeu
	local api = {}

	-- Cette méthode permet de lister les clés encore posées (emplacement, position) lorsqu'un bot mortel choisit son
	-- objectif ; vide hors manche.
	function api.keys(): { { id: string, position: Vector3, part: BasePart } }
		local list = {}
		if active() then
			for spotId, part in keyParts do
				table.insert(list, { id = spotId, position = part.Position, part = part })
			end
		end
		return list
	end

	-- Cette méthode permet de dire où est la voiture et si elle peut démarrer lorsqu'un bot mortel choisit son objectif.
	function api.car(): { position: Vector3, available: boolean }
		return {
			position = car.PrimaryPart.Position,
			available = active() and objective:canStartCar(),
		}
	end

	-- Cette méthode permet de dire où est la sortie (au sol) et si elle est ouverte lorsqu'un bot mortel choisit son
	-- objectif.
	function api.exit(): { position: Vector3, open: boolean }
		return {
			position = exit.Position - Vector3.new(0, exit.Size.Y / 2, 0),
			open = active() and objective:isComplete(),
		}
	end

	api.collect = collect
	api.startCar = startCar
	return api
end

return EscapeService
