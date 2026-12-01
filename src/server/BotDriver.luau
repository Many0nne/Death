-- Bots qui jouent (#66), Studio seulement : fait jouer les faux joueurs de debug (Server.DebugBots) d'une manche, de
-- quoi tester seul. Les choix viennent des règles pures de Shared.BotBrain ; ce module fournit leurs vues (clés,
-- voiture, sortie, pièges, agonisants) et applique les actions par les API des services, qui gardent leurs règles :
-- - déplacement par PathfindingService : la Mort bot (vrai modèle, non ancré) marche avec Humanoid:MoveTo à la vitesse
--   que lui donne Server.DeathController (lente à la lumière) ; un mortel bot (mannequin ancré) glisse de point en point
--   à la WalkSpeed de son Humanoid (reptation en agonie, immobile pendant un massage : Server.AgonyService) ;
-- - mortel : lampe (Server.FlashlightService), clés et voiture (API de Server.EscapeService), sortie (sauvé par la
--   surveillance de la sortie, comme un joueur) ;
-- - Mort : préparation des pièges avec leur bruit et souffle (Server.TrapService), fauchage (Server.AgonyService).
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AgonyAttributes = require(Shared.AgonyAttributes)
local BotBrain = require(Shared.BotBrain)
local MapTags = require(Shared.MapTags)
local Match = require(Shared.Match)

local Goal = BotBrain.Goal
local Role = Match.Role

local BotDriver = {}

-- Intervalle de réflexion d'un bot (s) : le déplacement, lui, avance à chaque frame
local THINK_PERIOD = 0.25
-- Chemin recalculé au plus tard après ce délai (porte du garage ouverte, cible qui a bougé)
local REPATH_PERIOD = 4
-- Distance horizontale à laquelle un point du chemin est atteint (studs)
local WAYPOINT_REACH = 2
-- Cible déplacée de plus de cette distance : chemin recalculé
local TARGET_MOVED = 3
-- Hauteur de la racine d'un mannequin au-dessus du sol (Server.DebugBots : racine de 5 studs posée sur ses pieds)
local MANNEQUIN_ROOT_HEIGHT = 2.5
-- Gabarit de l'agent pour PathfindingService : passe les portes de la maison, ne saute pas
local AGENT = { AgentRadius = 1.5, AgentHeight = 5, AgentCanJump = false, WaypointSpacing = 4 }

-- Cette méthode permet de lire la racine et l'Humanoid d'un bot lorsqu'il réfléchit ou avance (nil sans mannequin).
local function bodyOf(bot): (BasePart?, Humanoid?)
	local character = bot.Character
	if not character or not character.Parent then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid then
		return nil, nil
	end
	return root, humanoid
end

-- Cette méthode permet de lister les points d'errance (centre au sol de chaque pièce intérieure) lorsque le pilote
-- démarre.
local function wanderSpots(house: Instance): { Vector3 }
	local spots = {}
	for _, d in house:GetDescendants() do
		if d:IsA("BasePart") and d:HasTag(MapTags.Room) and d:GetAttribute(MapTags.Attributes.Outdoor) ~= true then
			table.insert(spots, d.Position - Vector3.new(0, d.Size.Y / 2, 0))
		end
	end
	return spots
end

-- Cette méthode permet de faire jouer les bots des manches de test lorsque le serveur démarre (Studio seulement) ;
-- `services` : { match, traps, agony, flashlight, lights, escape (API de Server.EscapeService), house }.
function BotDriver.start(services)
	if not RunService:IsStudio() then
		return
	end
	local match = services.match
	local rng = Random.new()
	local spots = wanderSpots(services.house)
	local brains: { [any]: any } = {} -- bot -> état du pilote (mémoire de BotBrain, chemin, errance, bruit)
	local thinkClock = 0

	-- Cette méthode permet de tirer un index de 1 à n lorsque le bot choisit où errer.
	local function pick(n: number): number
		return rng:NextInteger(1, n)
	end

	-- Cette méthode permet de lire (ou créer) l'état d'un bot lorsqu'il entre en jeu.
	local function stateOf(bot)
		local st = brains[bot]
		if not st then
			st = {
				memory = BotBrain.newMemory(),
				path = nil,
				computing = false,
				wander = BotBrain.pickWander(spots, nil, pick),
				noise = nil :: string?,
				action = "idle",
				owned = false,
			}
			brains[bot] = st
		end
		return st
	end

	-- Cette méthode permet de couper le bruit de préparation d'un bot lorsqu'il lâche le piège (ou la manche finit).
	local function setNoise(st, id: string?)
		if st.noise == id then
			return
		end
		if st.noise then
			services.traps:botNoise(st.noise, false)
		end
		if id then
			services.traps:botNoise(id, true)
		end
		st.noise = id
	end

	-- Cette méthode permet d'arrêter un bot sur place lorsqu'il n'a plus à marcher (maintien, fin de manche).
	local function halt(st, root: BasePart, humanoid: Humanoid)
		st.path = nil
		if not root.Anchored then
			humanoid:MoveTo(root.Position)
		end
	end

	-- Cette méthode permet de lister les agonisants qu'une Mort bot peut faucher lorsqu'elle réfléchit (pas ceux dont
	-- l'âme est déjà disputée : la lutte suit son cours).
	local function agonizing(): { { id: number, position: Vector3 } }
		local list = {}
		for _, other in match:roster():GetPlayers() do
			if
				match:getRole(other) == Role.Mortal
				and match:getMortalState(other) == Match.MortalState.Agony
				and other:GetAttribute(AgonyAttributes.SoulPull) == nil
			then
				local root = bodyOf(other)
				if root then
					table.insert(list, { id = other.UserId, position = root.Position })
				end
			end
		end
		return list
	end

	-- Cette méthode permet de calculer en tâche de fond le chemin d'un bot vers son objectif lorsqu'il doit marcher ;
	-- sans chemin (cible dans un meuble, hors du maillage), ligne droite vers la cible.
	local function requestPath(bot, st, goal, from: Vector3)
		if st.computing then
			return
		end
		st.computing = true
		local key = st.memory.key
		local target = goal.position
		task.spawn(function()
			local path = PathfindingService:CreatePath(AGENT)
			local ok = pcall(function()
				path:ComputeAsync(from, target)
			end)
			st.computing = false
			if brains[bot] ~= st or st.memory.key ~= key then
				return
			end
			local points = {}
			if ok then
				for _, waypoint in path:GetWaypoints() do
					table.insert(points, waypoint.Position)
				end
			end
			local direct = #points == 0
			if direct then
				points = { target }
			end
			-- Le premier point est le départ : on vise directement le suivant
			st.path = { key = key, target = target, points = points, index = math.min(2, #points), at = os.clock() }
			if direct then
				st.path.index = 1
			end
		end)
	end

	-- Cette méthode permet d'exécuter l'action d'un objectif lorsque le maintien est fini : mêmes API (et règles) que
	-- les actions d'un joueur.
	local function perform(bot, st, goal)
		local ok, err = true, nil
		if goal.kind == Goal.Key then
			ok, err = services.escape.collect(bot, goal.id)
		elseif goal.kind == Goal.Car then
			ok, err = services.escape.startCar(bot)
		elseif goal.kind == Goal.Prepare then
			ok, err = services.traps:prepare(goal.id)
		elseif goal.kind == Goal.Blow then
			ok, err = services.traps:blow(goal.id)
		elseif goal.kind == Goal.Reap then
			local outcome
			outcome, err = services.agony:reap(goal.id, bot)
			ok = outcome ~= nil
		elseif goal.kind == Goal.Wander then
			st.wander = BotBrain.pickWander(spots, st.wander, pick)
			return
		else
			return -- sortie : être dessus suffit
		end
		if ok then
			print(string.format("[Bots] %s : %s %s", bot.Name, goal.kind, tostring(goal.id or "")))
		else
			warn(string.format("[Bots] %s : %s %s refusé (%s)", bot.Name, goal.kind, tostring(goal.id), tostring(err)))
		end
	end

	-- Cette méthode permet de faire réfléchir un bot de la manche lorsque son tour vient : lampe, objectif (Shared.BotBrain),
	-- puis marcher, tenir ou agir.
	local function think(bot, now: number)
		local root, humanoid = bodyOf(bot)
		if not root or not humanoid then
			return
		end
		local st = stateOf(bot)
		if not root.Anchored and not st.owned then
			-- Sans propriétaire réseau imposé, Roblox confie la physique de la Mort bot au client le plus proche, qui
			-- n'exécute pas les MoveTo du serveur
			st.owned = pcall(function()
				root:SetNetworkOwner(nil)
			end)
		end
		local position = root.Position
		local role = match:getRole(bot)
		local goal = nil
		if role == Role.Mortal then
			local state = match:getMortalState(bot)
			if state == Match.MortalState.Alive then
				local flashlight = services.flashlight
				local view = {
					alive = true,
					lit = services.lights:isLit(position),
					on = flashlight:isOn(bot),
					battery = flashlight:batteryOf(bot),
				}
				if BotBrain.shouldToggleLight(st.memory, view, now) then
					flashlight:toggle(bot)
				end
			end
			local escape = services.escape
			goal = BotBrain.mortalGoal({
				state = state,
				position = position,
				keys = escape.keys(),
				car = escape.car(),
				exit = escape.exit(),
				wander = st.wander,
			})
		elseif role == Role.Death then
			goal = BotBrain.deathGoal({
				position = position,
				blowable = services.traps:botBlowable(),
				agonizing = agonizing(),
				traps = services.traps:botTraps(bot),
				wander = st.wander,
			})
		end
		local action = BotBrain.advance(st.memory, goal, position, now)
		setNoise(st, if action == "hold" and goal and goal.kind == Goal.Prepare then goal.id else nil)
		st.action = action
		if action == "move" and goal and goal.position then
			local path = st.path
			if
				not path
				or path.key ~= st.memory.key
				or now - path.at > REPATH_PERIOD
				or (path.target - goal.position).Magnitude > TARGET_MOVED
				or path.index > #path.points
			then
				requestPath(bot, st, goal, position)
			end
			if st.path and not root.Anchored then
				local point = st.path.points[st.path.index]
				if point then
					humanoid:MoveTo(point)
				end
			end
		else
			halt(st, root, humanoid)
			if action == "act" then
				perform(bot, st, goal)
			end
		end
	end

	-- Cette méthode permet d'avancer un bot sur son chemin à chaque frame lorsqu'il marche : point suivant atteint, puis
	-- glissement du mannequin ancré (la Mort bot, non ancrée, suit son Humanoid:MoveTo).
	local function move(bot, dt: number)
		local st = brains[bot]
		local path = st and st.path
		if not path or st.action ~= "move" then
			return
		end
		local root, humanoid = bodyOf(bot)
		if not root or not humanoid then
			return
		end
		local point = path.points[path.index]
		if point and BotBrain.flatDistance(root.Position, point) < WAYPOINT_REACH then
			path.index += 1
			point = path.points[path.index]
			if point and not root.Anchored then
				humanoid:MoveTo(point)
			end
		end
		if not point or not root.Anchored then
			return
		end
		local speed = humanoid.WalkSpeed
		local target = point + Vector3.new(0, MANNEQUIN_ROOT_HEIGHT, 0)
		local delta = target - root.Position
		local distance = delta.Magnitude
		if speed <= 0 or distance < 1e-3 then
			return
		end
		local nextPosition = root.Position + delta.Unit * math.min(speed * dt, distance)
		local flat = Vector3.new(delta.X, 0, delta.Z)
		local look = if flat.Magnitude > 0.05 then flat.Unit else root.CFrame.LookVector
		bot.Character:PivotTo(CFrame.lookAt(nextPosition, nextPosition + look))
	end

	-- Cette méthode permet d'oublier un bot lorsqu'il quitte la manche ou que la manche s'arrête : bruit coupé, arrêt.
	local function forget(bot)
		local st = brains[bot]
		if not st then
			return
		end
		brains[bot] = nil
		setNoise(st, nil)
		local root, humanoid = bodyOf(bot)
		if root and humanoid then
			halt(st, root, humanoid)
		end
	end

	RunService.Heartbeat:Connect(function(dt)
		if match:getPhase() ~= Match.Phase.Running then
			for bot in brains do
				forget(bot)
			end
			return
		end
		local bots = match:listBots()
		local present = {}
		for _, bot in bots do
			present[bot] = true
		end
		for bot in brains do
			if not present[bot] then
				forget(bot)
			end
		end
		thinkClock += dt
		if thinkClock >= THINK_PERIOD then
			thinkClock = 0
			local now = os.clock()
			for _, bot in bots do
				if match:getRole(bot) then
					think(bot, now)
				end
			end
		end
		for _, bot in bots do
			move(bot, dt)
		end
	end)
end

return BotDriver
